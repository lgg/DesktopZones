import AppKit
import ApplicationServices

@MainActor
private final class OrganizationReportWindow: NSWindow {
    var onClose: (() -> Void)?

    override func close() {
        let callback = onClose
        onClose = nil
        super.close()
        callback?()
    }
}

@MainActor
final class FileOrganizationController {
    private let settings: FileOrganizationSettings
    private let membershipService = FinderMembershipService()
    private let executor = FileArrangementExecutor()
    private let persistentGroups = PersistentMembershipStore()
    private var reportWindows: [String: NSWindow] = [:]
    private var resizeReflowSession: ResizeReflowSession?
    private var performingOperation = false
    private var capturingNativeDrag = false
    private var performingAutomaticOrganization = false

    // An explicit strip drop may supersede only a native drag's read-only
    // baseline. Never admit it during a coordinate transaction, a group
    // publication, a resize session or an automatic arrangement.
    var canQueueExplicitDrop: Bool {
        resizeReflowSession == nil && (!performingOperation || capturingNativeDrag)
    }

    var currentZones: (() -> [Zone]?)?
    var canRecover: (() -> Bool)?
    var currentTopology: (() -> LayoutTopology?)? {
        didSet { executor.topologyProvider = currentTopology }
    }
    private var operationTopology: LayoutTopology?
    private var contextGeneration: UInt64 = 0
    private var operationGeneration: UInt64?

    func invalidateOperationContext() {
        contextGeneration &+= 1
        FinderWorker.cancelActiveWrite()
    }

    func cancelAutomaticOrganization() {
        guard performingAutomaticOrganization else { return }
        invalidateOperationContext()
    }

    private func checkOperationContext() throws {
        try Task.checkCancellation()
        guard let operationGeneration, operationGeneration == contextGeneration else { throw CancellationError() }
    }
    private var reflowTopology: LayoutTopology?
    private var reflowIdentities: [String: DesktopFileIdentity] = [:]

    var onStateChanged: (() -> Void)?
    /// Background activity changes presentation only; unlike an explicit
    /// command, starting a native drag scan must not cancel its own task.
    var onBackgroundActivityChanged: (() -> Void)?
    var onBeginResizeReflow: (() -> Void)?

    init(settings: FileOrganizationSettings) {
        self.settings = settings
    }

    var isEnabled: Bool { settings.isEnabled }
    var groupsByType: Bool { settings.groupByType }
    var hasSavedGroups: Bool { persistentGroups.hasSavedGroups }
    var hasPendingRecovery: Bool { executor.hasPendingRecovery }
    var canUndo: Bool { settings.isEnabled && executor.canUndo }
    var isBusy: Bool { performingOperation || resizeReflowSession != nil }
    var isPerformingOperation: Bool { performingOperation }
    var isCancellationPending: Bool {
        performingOperation && operationGeneration != nil && operationGeneration != contextGeneration
    }
    var hasPendingResizeReflow: Bool { resizeReflowSession != nil }

    func cancelCurrentOperation() {
        guard performingOperation, operationGeneration != nil, !isCancellationPending else { return }
        invalidateOperationContext()
        onStateChanged?()
    }

    func toggleEnabled(canConfirm: () -> Bool) {
        guard !performingOperation, canConfirm() else { return }
        if settings.isEnabled {
            settings.isEnabled = false
            resizeReflowSession = nil
            reflowTopology = nil
            reflowIdentities.removeAll()
            onStateChanged?()
            return
        }
        let alert = NSAlert()
        alert.messageText = L10n.text("Enable experimental Finder integration?")
        alert.informativeText = L10n.text("When you explicitly choose Preview or Arrange, Desktop Zones will ask Finder for Desktop item names and positions. Arrange changes Finder icon coordinates only; it never moves, renames, or deletes files. Stacks must be off and Sort By must be None.")
        alert.addButton(withTitle: L10n.text("Enable"))
        alert.addButton(withTitle: L10n.text("Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn, !performingOperation,
              !settings.isEnabled, canConfirm() else { return }
        settings.isEnabled = true
        onStateChanged?()
    }

    func showMembership(zones: [Zone]) {
        performAsync(allowDuringReflow: true, allowPendingRecovery: true) { [self] in
            let snapshot = try await requireEnabledScanAsync(zones: zones)
            showReport(title: L10n.text("Zone Membership — Read Only"), text: snapshot.report)
        }
    }

    func toggleTypeGrouping() {
        guard !isBusy else { return }
        guard settings.isEnabled else {
            NSAlert(error: FileOrganizationError.disabled).runModal()
            return
        }
        settings.groupByType.toggle()
        onStateChanged?()
    }

    private func identities(for preview: FileArrangementPreview) async throws -> [String: DesktopFileIdentity] {
        let result = try await PersistentMembershipStore.readLiveIdentities(names: preview.moves.map(\.name))
        try checkOperationContext()
        return result
    }

    func arrange(zones: [Zone]) {
        performAsync { [self] in
            let snapshot = try await requireEnabledScanAsync(zones: zones)
            let preview = FileArrangementPlanner.plan(
                snapshot,
                groupByType: settings.groupByType
            )
            guard preview.warnings.isEmpty else {
                throw FileOrganizationError.unsafePreview(preview.warnings)
            }
            guard !preview.moves.isEmpty else {
                showReport(title: L10n.text("Zone Arrangement Result"), text: L10n.text("No icons to arrange. Undo is unchanged."))
                return
            }
            let expected = try await identities(for: preview)
            let alert = NSAlert()
            alert.messageText = L10n.count("Arrange %ld Finder icons in Zones?", preview.moves.count)
            alert.informativeText = L10n.text("A complete Undo snapshot will be saved first. Finder icon coordinates will change, but files will not be moved or renamed.\n\n") + String(preview.report.prefix(2800))
            alert.addButton(withTitle: L10n.text("Arrange Icons"))
            alert.addButton(withTitle: L10n.text("Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            try ensureCurrent(zones)
            let latest = try await requireEnabledScanAsync(zones: zones)
            let refreshed = FileArrangementPlanner.plan(latest, groupByType: settings.groupByType)
            guard refreshed == preview else {
                throw PersistentMembershipError.conflict(["Desktop contents changed after preview."])
            }
            let result = try await executor.apply(refreshed, expectedIdentities: expected) { try self.ensureCurrent(zones) }
            showReport(title: L10n.text("Zone Arrangement Result"), text: result.report)
            onStateChanged?()
        }
    }

    func beginNativeDrag(zones: [Zone]) async throws -> NativeDragBaseline? {
        guard settings.isEnabled, !isBusy, !executor.hasPendingRecovery,
              let topology = currentTopology?() else { return nil }
        performingOperation = true
        capturingNativeDrag = true
        operationTopology = topology
        operationGeneration = contextGeneration
        defer {
            capturingNativeDrag = false
            performingOperation = false
            operationTopology = nil
            operationGeneration = nil
            onBackgroundActivityChanged?()
        }
        onBackgroundActivityChanged?()
        let finderPID = try FinderMembershipService.runningFinderPID()
        let state = try await persistentGroups.captureBaselineAsync()
        try ensureCurrent(zones)
        let snapshot = try await requireEnabledScanAsync(zones: zones, includeSelection: true)
        guard try FinderMembershipService.runningFinderPID() == finderPID else { return nil }
        guard snapshot.isComplete else { throw PersistentMembershipError.invalidDocument }
        guard snapshot.supportsGeometryCapture,
              let selected = snapshot.selectedNames, !selected.isEmpty else { return nil }
        let identities = try await PersistentMembershipStore.readLiveIdentities(
            names: snapshot.allItems.filter(\.isDirectDesktopItem).map(\.name), strict: false)
        try ensureCurrent(zones)
        guard Set(identities.values).count == identities.count else {
            throw PersistentMembershipError.invalidDocument
        }
        try ensureCurrent(zones)
        try persistentGroups.requireBaseline(state)
        guard selected.isSubset(of: Set(identities.keys)) else { return nil }
        return NativeDragBaseline(finderPID: finderPID, zones: zones, topology: topology, snapshot: snapshot,
            identities: identities, selectedNames: selected, state: state)
    }

    func synchronizeDraggedGroups(_ baseline: NativeDragBaseline, evidence: NativeDragEvidence, zones: [Zone]) async throws {
        guard settings.isEnabled, !isBusy, !executor.hasPendingRecovery,
              zones == baseline.zones, currentTopology?() == baseline.topology else { return }
        performingOperation = true
        operationTopology = baseline.topology
        operationGeneration = contextGeneration
        defer {
            performingOperation = false
            operationTopology = nil
            operationGeneration = nil
            onBackgroundActivityChanged?()
        }
        onBackgroundActivityChanged?()
        guard try FinderMembershipService.runningFinderPID() == baseline.finderPID else { return }
        let snapshot = try await requireEnabledScanAsync(zones: zones, nativeDragCompletion: true)
        try ensureCurrent(zones)
        guard try FinderMembershipService.runningFinderPID() == baseline.finderPID,
              AXIsProcessTrusted(), NSEvent.pressedMouseButtons == 0,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == baseline.finderPID else { return }
        try await persistentGroups.synchronizeDrag(baseline, evidence: evidence, after: snapshot,
            readCurrent: { try await self.requireEnabledScanAsync(zones: zones, nativeDragCompletion: true) }) {
            try self.ensureCurrent(zones)
            guard try FinderMembershipService.runningFinderPID() == baseline.finderPID,
                  AXIsProcessTrusted(), NSEvent.pressedMouseButtons == 0,
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == baseline.finderPID,
                  FinderDesktopPreferenceEvidence.read() == .compatible else { throw CancellationError() }
        }
    }

    func capturePersistentGroups(zones: [Zone]) {
        performAsync { [self] in
            let baseline = try await persistentGroups.captureBaselineAsync()
            try ensureCurrent(zones)
            let snapshot = try await requireEnabledScanAsync(zones: zones)
            guard snapshot.supportsGeometryCapture else {
                throw PersistentMembershipError.conflict([L10n.text("Cannot capture groups from unverified Finder geometry. Confirm Sort By None and Stacks off.")])
            }
            let expected = try await persistentGroups.captureIdentities(snapshot)
            try ensureCurrent(zones)
            let count = snapshot.memberships.filter { !$0.zone.isCollapsed }.reduce(0) { $0 + $1.items.count }
            let alert = NSAlert()
            alert.messageText = L10n.count("Save %ld current group memberships?", count)
            alert.informativeText = L10n.text("Update expanded group assignments while retaining unavailable members and collapsed or disconnected zones. Files and icon coordinates are unchanged.")
            alert.addButton(withTitle: L10n.text("Save Groups"))
            alert.addButton(withTitle: L10n.text("Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            try ensureCurrent(zones)
            let latest = try await requireEnabledScanAsync(zones: zones)
            guard latest == snapshot, latest.supportsGeometryCapture else {
                throw PersistentMembershipError.conflict(["Desktop contents or Finder geometry changed after preview."])
            }
            let verifiedIdentities = try await PersistentMembershipStore.readLiveIdentities(names: Array(expected.keys))
            guard verifiedIdentities == expected else { throw PersistentMembershipError.invalidDocument }
            try ensureCurrent(zones)
            guard FinderDesktopPreferenceEvidence.read() == .compatible else {
                throw PersistentMembershipError.conflict([L10n.text("Cannot capture groups from unverified Finder geometry. Confirm Sort By None and Stacks off.")])
            }
            let saved = try await persistentGroups.capture(latest, expectedBaseline: baseline, expectedIdentities: expected,
                readCurrent: { try await self.requireEnabledScanAsync(zones: zones) }) {
                try self.ensureCurrent(zones)
                guard FinderDesktopPreferenceEvidence.read() == .compatible else { throw CancellationError() }
            }
            showReport(title: L10n.text("Saved Groups"), text: "Saved \(saved) file identities. No files or icons moved.")
            onStateChanged?()
        }
    }

    func arrangePersistentGroups(zones: [Zone]) {
        performAsync { [self] in
            let observed = try await requireEnabledScanAsync(zones: [])
            let groupBaseline = try await persistentGroups.captureBaselineAsync()
            try ensureCurrent(zones)
            guard let groupBytes = groupBaseline.bytes else { throw PersistentMembershipError.invalidDocument }
            let document = try PersistentMembershipStore.decodeDocument(groupBytes)
            let observedIdentities = try await PersistentMembershipStore.readLiveIdentities(
                names: observed.allItems.filter(\.isDirectDesktopItem).map(\.name), strict: false)
            try ensureCurrent(zones)
            let snapshot = try PersistentMembershipStore.retarget(document: document, observed: observed,
                zones: zones) { name in
                    guard let identity = observedIdentities[name] else { throw PersistentMembershipError.unavailable(name) }
                    return identity
                }
            let preview = FileArrangementPlanner.plan(snapshot, groupByType: settings.groupByType)
            guard preview.warnings.isEmpty else { throw FileOrganizationError.unsafePreview(preview.warnings) }
            let unavailableCount = document.members.count - preview.moves.count
            let skipped = L10n.text("Saved members not included in this restore: ") + String(unavailableCount)
            guard !preview.moves.isEmpty else {
                showReport(title: L10n.text("Restored Groups"),
                    text: L10n.text("No available saved members in expanded connected zones. Undo and saved groups are unchanged.") + "\n" + skipped)
                return
            }
            let expected = try await identities(for: preview)
            let alert = NSAlert()
            alert.messageText = L10n.count("Restore %ld saved group members?", preview.moves.count)
            alert.informativeText = L10n.text("Only available, positively identified members of expanded connected zones will be arranged. Missing files and collapsed or disconnected groups stay recorded. Files are not moved or renamed.\n\n") + skipped + "\n\n" + String(preview.report.prefix(2800))
            alert.addButton(withTitle: L10n.text("Restore Groups"))
            alert.addButton(withTitle: L10n.text("Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            // Revalidate identities and geometry-derived plan after the modal
            // confirmation. A same-name replacement must not receive the old assignment.
            let latest = try await requireEnabledScanAsync(zones: [])
            try persistentGroups.requireBaseline(groupBaseline)
            let latestIdentities = try await PersistentMembershipStore.readLiveIdentities(
                names: latest.allItems.filter(\.isDirectDesktopItem).map(\.name), strict: false)
            try ensureCurrent(zones)
            let refreshed = try PersistentMembershipStore.retarget(document: document, observed: latest,
                zones: zones) { name in
                    guard let identity = latestIdentities[name] else { throw PersistentMembershipError.unavailable(name) }
                    return identity
                }
            let refreshedPreview = FileArrangementPlanner.plan(refreshed, groupByType: settings.groupByType)
            guard refreshedPreview == preview else {
                throw PersistentMembershipError.conflict(["Desktop contents changed after preview; try again."])
            }
            try ensureCurrent(zones)
            let result = try await executor.apply(refreshedPreview, expectedIdentities: expected) {
                try self.ensureCurrent(zones)
                try self.persistentGroups.requireBaseline(groupBaseline)
            }
            showReport(title: L10n.text("Restored Groups"), text: result.report + "\n\n" + skipped)
            onStateChanged?()
        }
    }

    private func rulePlan(zones: [Zone], baseline: PersistentMembershipStore.Baseline) async throws -> (FileArrangementPreview, [String: DesktopFileIdentity]) {
        try persistentGroups.requireBaseline(baseline)
        let document = try baseline.bytes.map(PersistentMembershipStore.decodeDocument) ?? PersistentZoneDocument(version: 1, members: [])
        let snapshot = try await requireEnabledScanAsync(zones: zones)
        guard snapshot.isComplete else { throw PersistentMembershipError.invalidDocument }
        let identities = try await PersistentMembershipStore.readLiveIdentities(
            names: snapshot.allItems.filter(\.isDirectDesktopItem).map(\.name), strict: false)
        try ensureCurrent(zones)
        let assignments = try PersistentMembershipStore.savedAssignments(document: document, identities: identities)
        let preview = try OrganizationRules.preview(snapshot: snapshot, zones: zones,
            eligible: { identities[$0.name] != nil }, groupByType: settings.groupByType, savedAssignments: assignments)
        try persistentGroups.requireBaseline(baseline)
        let affected = Set(preview.moves.map(\.name))
        return (preview, identities.filter { affected.contains($0.key) })
    }

    func applyOrganizationRules(zones: [Zone]) {
        performAsync { [self] in
            let groupBaseline = try await persistentGroups.captureBaselineAsync()
            try ensureCurrent(zones)
            let (preview, expected) = try await rulePlan(zones: zones, baseline: groupBaseline)
            guard preview.warnings.isEmpty else { throw FileOrganizationError.unsafePreview(preview.warnings) }
            guard !preview.moves.isEmpty else {
                showReport(title: L10n.text("Organization Rules"), text: L10n.text("No eligible outside icons matched a configured zone."))
                return
            }
            let alert = NSAlert()
            alert.messageText = L10n.text("Apply organization rules?")
            alert.informativeText = L10n.text("Only matching outside icons and existing members of their target zones will be arranged. No files are moved.\n\n") + String(preview.report.prefix(2800))
            alert.addButton(withTitle: L10n.text("Arrange Icons"))
            alert.addButton(withTitle: L10n.text("Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            let (refreshed, latestIdentities) = try await rulePlan(zones: zones, baseline: groupBaseline)
            guard refreshed == preview, latestIdentities == expected else {
                throw PersistentMembershipError.conflict(["Desktop contents changed after preview; try again."])
            }
            try ensureCurrent(zones)
            let result = try await executor.apply(refreshed, expectedIdentities: expected) {
                try self.ensureCurrent(zones)
                try self.persistentGroups.requireBaseline(groupBaseline)
            }
            showReport(title: L10n.text("Organization Rules"), text: result.report)
            onStateChanged?()
        }
    }

    func assignDroppedItems(urls: [URL], targetID: String, zones: [Zone], expectedDrop: [String: DesktopFileIdentity],
                            origin: DesktopDropOrigin) {
        performAsync { [self] in
            let actualDrop = try await PersistentMembershipStore.readDropIdentities(urls: urls, origin: origin)
            guard !expectedDrop.isEmpty, actualDrop == expectedDrop else {
                throw PersistentMembershipError.conflict(["Desktop items changed after the drop."])
            }
            let names = Set(expectedDrop.keys)
            try ensureCurrent(zones)
            let identities = expectedDrop
            let groupBaseline = try await persistentGroups.captureBaselineAsync()
            try ensureCurrent(zones)
            @MainActor
            func plan() async throws -> FileArrangementPreview {
                let actual = try await PersistentMembershipStore.readLiveIdentities(names: Array(identities.keys))
                guard actual == identities else {
                    throw PersistentMembershipError.conflict(["Dragged item changed."])
                }
                let snapshot = try await self.requireEnabledScanAsync(zones: zones)
                let eligibleIdentities = try await PersistentMembershipStore.readLiveIdentities(
                    names: snapshot.allItems.filter(\.isDirectDesktopItem).map(\.name), strict: false)
                try self.ensureCurrent(zones)
                return try OrganizationRules.dropPreview(snapshot: snapshot, zones: zones,
                    names: names, targetID: targetID,
                    eligible: { $0.isDirectDesktopItem && eligibleIdentities[$0.name] != nil },
                    groupByType: self.settings.groupByType)
            }
            let preview = try await plan()
            guard preview.warnings.isEmpty else { throw FileOrganizationError.unsafePreview(preview.warnings) }
            let expected = try await self.identities(for: preview)
            try PersistentMembershipStore.requireIncludedIdentities(expectedDrop, in: expected)
            let alert = NSAlert()
            alert.messageText = L10n.count("Assign %ld Desktop items to this zone?", names.count)
            alert.informativeText = L10n.text("Finder icon coordinates change and selected items are saved in the receiving group. Existing target members may be reflowed. Undo also restores the recorded group state if it has not changed independently.\n\n") + String(preview.report.prefix(2800))
            alert.addButton(withTitle: L10n.text("Assign"))
            alert.addButton(withTitle: L10n.text("Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            try ensureCurrent(zones)
            let refreshed = try await plan()
            guard refreshed == preview else { throw PersistentMembershipError.conflict(["Desktop contents changed after preview."]) }
            guard let target = zones.first(where: { $0.id == targetID && $0.collapsed != true }) else {
                throw PersistentMembershipError.invalidDocument
            }
            let rect = FileZoneGeometry(zone: target).rect
            let selected = refreshed.moves.filter { names.contains($0.name) }
            guard Set(selected.map(\.name)) == names, selected.allSatisfy({
                $0.targetPosition.count == 2 && rect.contains(CGPoint(x: $0.targetPosition[0], y: $0.targetPosition[1]))
            }) else { throw PersistentMembershipError.invalidDocument }
            let groupChange = try await persistentGroups.prepareExplicit(identities, targetID: targetID, expectedBaseline: groupBaseline)
            try ensureCurrent(zones)
            _ = try await executor.apply(refreshed, expectedIdentities: expected, groupChange: groupChange) {
                try self.ensureCurrent(zones)
                try self.persistentGroups.requireBaseline(groupBaseline)
            }
            onStateChanged?()
        }
    }

    /// Called only by the explicitly enabled event watcher. It never prompts,
    /// never retries failures, and moves only icon coordinates.
    func autoOrganize(zones: [Zone], stillAllowed: @MainActor () -> Bool) async throws {
        guard settings.isEnabled, !isBusy, !executor.hasPendingRecovery else { return }
        performingOperation = true
        performingAutomaticOrganization = true
        operationTopology = currentTopology?()
        operationGeneration = contextGeneration
        defer {
            performingAutomaticOrganization = false
            performingOperation = false
            operationTopology = nil
            operationGeneration = nil
            onBackgroundActivityChanged?()
        }
        onBackgroundActivityChanged?()
        let groupBaseline = try await persistentGroups.captureBaselineAsync()
        try ensureCurrent(zones)
        let (preview, expected) = try await rulePlan(zones: zones, baseline: groupBaseline)
        try checkOperationContext()
        guard stillAllowed() else { throw CancellationError() }
        guard preview.warnings.isEmpty else { throw FileOrganizationError.unsafePreview(preview.warnings) }
        guard preview.moves.contains(where: { $0.originalPosition != $0.targetPosition }) else { return }
        try ensureCurrent(zones)
        _ = try await executor.apply(preview, expectedIdentities: expected) {
            guard stillAllowed() else { throw CancellationError() }
            try self.ensureCurrent(zones)
            try self.persistentGroups.requireBaseline(groupBaseline)
        }
    }

    private func ensureCurrent(_ zones: [Zone]) throws {
        try checkOperationContext()
        guard settings.isEnabled, let baseline = operationTopology,
              currentTopology?() == baseline, let actual = currentZones?(), actual == zones else {
            throw PersistentMembershipError.conflict(["Display configuration or zone layout changed."])
        }
    }

    func cancelResizeReflow() {
        guard resizeReflowSession != nil, !performingOperation else { return }
        performingOperation = true
        operationGeneration = contextGeneration
        defer { performingOperation = false; operationGeneration = nil; onStateChanged?() }
        let alert = NSAlert()
        alert.messageText = L10n.text("Cancel pending Resize Reflow?")
        alert.informativeText = L10n.text("The temporary member snapshot will be discarded. Finder icon coordinates and Zone geometry will not be changed.")
        alert.addButton(withTitle: L10n.text("Cancel Reflow"))
        alert.addButton(withTitle: L10n.text("Keep Session"))
        guard alert.runModal() == .alertFirstButtonReturn,
              operationGeneration == contextGeneration else { return }
        resizeReflowSession = nil
        reflowTopology = nil
        reflowIdentities.removeAll()
        onStateChanged?()
    }

    func toggleResizeReflow(zones: [Zone]) {
        guard settings.isEnabled else {
            NSAlert(error: FileOrganizationError.disabled).runModal()
            return
        }
        if resizeReflowSession != nil { cancelResizeReflow(); return }

        performAsync { [self] in
            let snapshot = try await requireEnabledScanAsync(zones: zones)
            guard snapshot.supportsGeometryCapture else {
                throw PersistentMembershipError.conflict([L10n.text("Cannot capture groups from unverified Finder geometry. Confirm Sort By None and Stacks off.")])
            }
            let session = try ResizeReflowSession(snapshot: snapshot)
            let expected = try await PersistentMembershipStore.readLiveIdentities(names: session.memberships.flatMap(\.items).map(\.name))
            try ensureCurrent(zones)
            let populatedZones = session.memberships.filter { !$0.items.isEmpty }.count
            let alert = NSAlert()
            alert.messageText = L10n.count("Resize Zones and reflow %ld icons?", session.memberCount)
            alert.informativeText = L10n.count("Desktop Zones will temporarily preserve the current members of %ld populated Zone(s), then enter Edit Layout. Resize or move the Zones and choose Lock Layout. A complete reflow preview will appear before any Finder coordinates change. New items that enter a Zone during editing will not be added.", populatedZones)
            alert.addButton(withTitle: L10n.text("Capture Members & Edit"))
            alert.addButton(withTitle: L10n.text("Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            try ensureCurrent(zones)
            let latest = try await requireEnabledScanAsync(zones: zones)
            guard latest == snapshot, latest.supportsGeometryCapture else {
                throw PersistentMembershipError.conflict(["Desktop contents or Finder geometry changed after resize capture preview."])
            }
            let verifiedIdentities = try await PersistentMembershipStore.readLiveIdentities(names: Array(expected.keys))
            guard verifiedIdentities == expected else { throw PersistentMembershipError.invalidDocument }
            try ensureCurrent(zones)
            guard FinderDesktopPreferenceEvidence.read() == .compatible else {
                throw PersistentMembershipError.conflict([L10n.text("Cannot capture groups from unverified Finder geometry. Confirm Sort By None and Stacks off.")])
            }
            resizeReflowSession = session
            reflowIdentities = expected
            reflowTopology = operationTopology
            onStateChanged?()
            onBeginResizeReflow?()
        }
    }

    func completeResizeReflow(zones: [Zone]) {
        guard let session = resizeReflowSession, !performingOperation else { return }
        performingOperation = true
        operationTopology = reflowTopology
        operationGeneration = contextGeneration
        onStateChanged?()
        Task { @MainActor [self] in
            defer { performingOperation = false; operationTopology = nil; operationGeneration = nil; onStateChanged?() }
            do {
                guard settings.isEnabled else { throw FileOrganizationError.disabled }
                guard !executor.hasPendingRecovery else { throw FileOrganizationError.recoveryRequired("Recover or archive the previous operation first.") }
                try ensureCurrent(zones)
                guard try await PersistentMembershipStore.readLiveIdentities(names: Array(reflowIdentities.keys)) == reflowIdentities else {
                    throw PersistentMembershipError.invalidDocument
                }
                try ensureCurrent(zones)
                let observed = try await requireEnabledScanAsync(zones: [])
                let snapshot = try session.retarget(
                    zones: zones,
                    observedItems: observed.outsideItems,
                    finderItemCount: observed.finderItemCount,
                    failures: observed.failures, iconMetrics: observed.iconMetrics
                )
                let preview = FileArrangementPlanner.plan(
                    snapshot,
                    groupByType: settings.groupByType
                )
                guard preview.warnings.isEmpty else {
                    throw FileOrganizationError.unsafePreview(preview.warnings)
                }
                let alert = NSAlert()
                alert.messageText = L10n.count("Reflow %ld captured icons into the resized Zones?", preview.moves.count)
                alert.informativeText = L10n.text("The captured member count is unchanged. A complete Undo snapshot will be saved first. Files will not be moved or renamed.\n\n") + String(preview.report.prefix(2800))
                alert.addButton(withTitle: L10n.text("Reflow Icons"))
                alert.addButton(withTitle: L10n.text("Continue Editing"))
                guard alert.runModal() == .alertFirstButtonReturn else {
                    // A cancelled dialog may have outlived its original
                    // Space, session or display. Do not reactivate editing.
                    try ensureCurrent(zones)
                    onBeginResizeReflow?()
                    return
                }
                try ensureCurrent(zones)
                let latest = try await requireEnabledScanAsync(zones: [])
                let refreshed = try session.retarget(zones: zones, observedItems: latest.outsideItems,
                    finderItemCount: latest.finderItemCount, failures: latest.failures, iconMetrics: latest.iconMetrics)
                let refreshedPreview = FileArrangementPlanner.plan(refreshed, groupByType: settings.groupByType)
                guard refreshedPreview == preview else { throw PersistentMembershipError.conflict(["Desktop contents changed after preview."]) }
                let result = try await executor.apply(refreshedPreview, expectedIdentities: reflowIdentities) { try self.ensureCurrent(zones) }
                resizeReflowSession = nil
                reflowTopology = nil
                reflowIdentities.removeAll()
                showReport(title: L10n.text("Resize Reflow Result"), text: result.report)
            } catch is CancellationError {
                // Keep the captured session; the user may retry or cancel.
            } catch {
                if operationGeneration == contextGeneration {
                    NSAlert(error: error).runModal()
                    if !executor.hasPendingRecovery, (try? ensureCurrent(zones)) != nil {
                        onBeginResizeReflow?()
                    }
                }
            }
        }
    }

    func archiveInterruptedOperation() {
        perform(allowDuringReflow: true, allowPendingRecovery: true) {
            let confirmation = try executor.captureConfirmation(recovery: true, includeGroups: false)
            guard let expected = confirmation.pending.bytes else { throw FileOrganizationError.noUndoSnapshot }
            let expectedUndo = confirmation.undo.bytes
            let alert = NSAlert()
            alert.messageText = L10n.text("Archive unresolved operation?")
            alert.informativeText = L10n.text("No icon positions will be changed. The pending journal and active Undo will be archived, not deleted. Use only if recovery is impossible or you have manually restored your layout.")
            alert.addButton(withTitle: L10n.text("Archive"))
            alert.addButton(withTitle: L10n.text("Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            try checkOperationContext()
            try executor.archiveUnrecoverablePending(expected: expected, expectedUndo: expectedUndo, confirmation: confirmation) {
                try self.checkOperationContext()
            }
        }
        onStateChanged?()
    }

    func recoverInterruptedOperation() {
        performAsync(allowDuringReflow: true, allowPendingRecovery: true) { [self] in
            guard settings.isEnabled else { throw FileOrganizationError.disabled }
            let confirmation = try executor.captureConfirmation(recovery: true)
            guard let expected = confirmation.pending.bytes else { throw FileOrganizationError.noUndoSnapshot }
            let expectedUndo = confirmation.undo.bytes
            let alert = NSAlert()
            alert.messageText = L10n.text("Recover interrupted icon arrangement?")
            alert.informativeText = L10n.text("Restore pre-operation coordinates only for positively identified files still at recorded positions. Missing, moved or obstructed icons block recovery. No files are moved.")
            alert.addButton(withTitle: L10n.text("Recover"))
            alert.addButton(withTitle: L10n.text("Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            guard settings.isEnabled, canRecover?() == true,
                  let baseline = operationTopology, currentTopology?() == baseline else {
                throw PersistentMembershipError.conflict(["Session or display configuration changed."])
            }
            try checkOperationContext()
            let result = try await executor.recoverPending(expected: expected, expectedUndo: expectedUndo, confirmation: confirmation) {
                try self.checkOperationContext()
                guard self.settings.isEnabled, self.canRecover?() == true,
                      self.currentTopology?() == baseline else {
                    throw PersistentMembershipError.conflict(["Session or display configuration changed."])
                }
            }
            showReport(title: L10n.text("Recovery Result"), text: result.report)
        }
        onStateChanged?()
    }

    func undo() {
        performAsync { [self] in
            guard settings.isEnabled else { throw FileOrganizationError.disabled }
            let confirmation = try executor.captureConfirmation(recovery: false)
            guard let expected = confirmation.undo.bytes else { throw FileOrganizationError.noUndoSnapshot }
            let alert = NSAlert()
            alert.messageText = L10n.text("Undo the last Zone arrangement?")
            alert.informativeText = L10n.text("Finder icon coordinates will be restored from the last verified snapshot, along with any recorded group change. Independently changed groups block combined Undo. Files will not be moved or renamed.")
            alert.addButton(withTitle: L10n.text("Restore Positions"))
            alert.addButton(withTitle: L10n.text("Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            guard settings.isEnabled, let baseline = operationTopology, currentTopology?() == baseline, currentZones?() != nil else {
                throw PersistentMembershipError.conflict(["Display configuration changed."])
            }
            try checkOperationContext()
            let result = try await executor.undo(expected: expected, confirmation: confirmation) {
                try self.checkOperationContext()
                guard self.settings.isEnabled, self.currentTopology?() == baseline,
                      self.currentZones?() != nil else {
                    throw PersistentMembershipError.conflict(["Session or display configuration changed."])
                }
            }
            showReport(title: L10n.text("Zone Arrangement Undo"), text: result.report)
        }
    }

    private func requireEnabledScanAsync(zones: [Zone], includeSelection: Bool = false,
                                         nativeDragCompletion: Bool = false) async throws -> FileMembershipSnapshot {
        try checkOperationContext()
        guard settings.isEnabled else { throw FileOrganizationError.disabled }
        guard let topology = operationTopology, currentTopology?() == topology else { throw CancellationError() }
        let snapshot: FileMembershipSnapshot
        do {
            snapshot = try await membershipService.scanAsync(zones: zones, includeSelection: includeSelection,
                nativeDragCompletion: nativeDragCompletion)
        } catch {
            // A stale request may fail while draining; do not report that
            // old failure as an error belonging to the current session.
            try checkOperationContext()
            throw error
        }
        try checkOperationContext()
        guard settings.isEnabled, currentTopology?() == topology else { throw CancellationError() }
        if !zones.isEmpty { try ensureCurrent(zones) }
        return try validateScan(snapshot)
    }

    private func validateScan(_ snapshot: FileMembershipSnapshot) throws -> FileMembershipSnapshot {
        if let topology = currentTopology?(), topology.screens.count > 1 {
            guard let frames = FinderCoordinateMapper.validatedFrames(for: topology),
                  snapshot.allItems.allSatisfy({ frames.accepts(position: $0.position) }) else {
                throw PersistentMembershipError.conflict(["Finder returned positions outside the connected display geometry."])
            }
        }
        return snapshot
    }

    private func performAsync(allowDuringReflow: Bool = false, allowPendingRecovery: Bool = false,
                              _ operation: @escaping @MainActor () async throws -> Void) {
        guard !performingOperation else { return }
        guard allowPendingRecovery || !executor.hasPendingRecovery else {
            NSAlert(error: FileOrganizationError.recoveryRequired("Recover or archive the previous operation first.")).runModal()
            return
        }
        guard allowDuringReflow || resizeReflowSession == nil else {
            NSAlert(error: FileOrganizationError.invalidResizeReflow(["Finish or cancel the pending resize session first."])).runModal()
            return
        }
        performingOperation = true
        operationTopology = currentTopology?()
        operationGeneration = contextGeneration
        onStateChanged?()
        Task { @MainActor [self] in
            defer { performingOperation = false; operationTopology = nil; operationGeneration = nil; onStateChanged?() }
            do {
                try checkOperationContext()
                try await operation()
            } catch is CancellationError {
                // A stale read is discarded. A post-dispatch failure is surfaced
                // by the executor as a recovery-required error, not cancellation.
            } catch {
                // A cancelled read can leave a published journal, especially
                // during postflight. Surface that fact when the session is
                // still visible; otherwise the Recovery menu remains the entry.
                if operationGeneration == contextGeneration ||
                    (executor.hasPendingRecovery && currentTopology?() != nil && NSApp.modalWindow == nil) {
                    NSAlert(error: error).runModal()
                }
            }
        }
    }

    private func perform(allowDuringReflow: Bool = false, allowPendingRecovery: Bool = false, _ operation: () throws -> Void) {
        guard !performingOperation else { return }
        guard allowPendingRecovery || !executor.hasPendingRecovery else {
            NSAlert(error: FileOrganizationError.recoveryRequired("Recover or archive the previous operation first.")).runModal()
            return
        }
        guard allowDuringReflow || resizeReflowSession == nil else {
            NSAlert(error: FileOrganizationError.invalidResizeReflow(["Finish or cancel the pending resize session first."])).runModal()
            return
        }
        performingOperation = true
        operationTopology = currentTopology?()
        operationGeneration = contextGeneration
        defer { performingOperation = false; operationTopology = nil; operationGeneration = nil; onStateChanged?() }
        do {
            try operation()
        } catch is CancellationError {
            // Modal confirmation belonged to an obsolete context.
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    private func showReport(title: String, text: String) {
        // Keep only one report per title, and release closed reports promptly.
        reportWindows = reportWindows.filter { $0.value.isVisible }
        if let previous = reportWindows.removeValue(forKey: title) { previous.close() }
        let window = OrganizationReportWindow(
            contentRect: NSRect(x: 0, y: 0, width: 700, height: 620),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = title
        window.center()
        window.isReleasedWhenClosed = false

        let scrollView = NSScrollView(frame: window.contentView?.bounds ?? .zero)
        scrollView.autoresizingMask = [.width, .height]
        scrollView.hasVerticalScroller = true
        let contentSize = scrollView.contentSize
        let textView = NSTextView(frame: NSRect(origin: .zero, size: contentSize))
        textView.isEditable = false
        textView.isSelectable = true
        textView.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.string = text
        textView.textContainerInset = NSSize(width: 18, height: 18)
        textView.minSize = NSSize(width: 0, height: contentSize.height)
        textView.maxSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude
        )
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.containerSize = NSSize(
            width: contentSize.width,
            height: CGFloat.greatestFiniteMagnitude
        )
        textView.textContainer?.widthTracksTextView = true
        scrollView.documentView = textView
        window.contentView = scrollView
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        reportWindows[title] = window
        window.onClose = { [weak self, weak window] in
            guard let self, let window, self.reportWindows[title] === window else { return }
            self.reportWindows.removeValue(forKey: title)
        }
    }
}
