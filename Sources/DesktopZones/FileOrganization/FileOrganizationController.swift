import AppKit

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
    var currentZones: (() -> [Zone]?)?
    var canRecover: (() -> Bool)?
    var currentTopology: (() -> LayoutTopology?)? {
        didSet { executor.topologyProvider = currentTopology }
    }
    private var operationTopology: LayoutTopology?
    private var reflowTopology: LayoutTopology?
    private var reflowIdentities: [String: DesktopFileIdentity] = [:]

    var onStateChanged: (() -> Void)?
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
    var hasPendingResizeReflow: Bool { resizeReflowSession != nil }

    func toggleEnabled() {
        guard !performingOperation else { return }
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
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        settings.isEnabled = true
        onStateChanged?()
    }

    func showMembership(zones: [Zone]) {
        perform(allowDuringReflow: true, allowPendingRecovery: true) {
            let snapshot = try requireEnabledScan(zones: zones)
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

    private func identities(for preview: FileArrangementPreview) throws -> [String: DesktopFileIdentity] {
        try PersistentMembershipStore.identities(names: preview.moves.map(\.name), identify: persistentGroups.identity(for:))
    }

    func arrange(zones: [Zone]) {
        perform {
            let snapshot = try requireEnabledScan(zones: zones)
            let preview = FileArrangementPlanner.plan(
                snapshot,
                groupByType: settings.groupByType
            )
            guard preview.warnings.isEmpty else {
                throw FileOrganizationError.unsafePreview(preview.warnings)
            }
            let expected = try identities(for: preview)
            let alert = NSAlert()
            alert.messageText = "Arrange \(preview.moves.count) Finder icons in Zones?"
            alert.informativeText = L10n.text("A complete Undo snapshot will be saved first. Finder icon coordinates will change, but files will not be moved or renamed.\n\n") + String(preview.report.prefix(2800))
            alert.addButton(withTitle: L10n.text("Arrange Icons"))
            alert.addButton(withTitle: L10n.text("Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            try ensureCurrent(zones)
            let latest = try requireEnabledScan(zones: zones)
            let refreshed = FileArrangementPlanner.plan(latest, groupByType: settings.groupByType)
            guard refreshed == preview else {
                throw PersistentMembershipError.conflict(["Desktop contents changed after preview."])
            }
            let result = try executor.apply(refreshed, expectedIdentities: expected) { try self.ensureCurrent(zones) }
            showReport(title: L10n.text("Zone Arrangement Result"), text: result.report)
            onStateChanged?()
        }
    }

    func beginNativeDrag(zones: [Zone]) throws -> NativeDragBaseline? {
        guard settings.isEnabled, !isBusy, !executor.hasPendingRecovery,
              let topology = currentTopology?() else { return nil }
        performingOperation = true
        operationTopology = topology
        defer { performingOperation = false; operationTopology = nil }
        let state = try persistentGroups.captureBaseline()
        let snapshot = try requireEnabledScan(zones: zones, includeSelection: true)
        guard snapshot.isComplete else { throw PersistentMembershipError.invalidDocument }
        guard let selected = snapshot.selectedNames, !selected.isEmpty else { return nil }
        var identities: [String: DesktopFileIdentity] = [:]
        for item in snapshot.allItems where item.isDirectDesktopItem {
            if let identity = try? persistentGroups.identity(for: item.name) { identities[item.name] = identity }
        }
        guard Set(identities.values).count == identities.count else {
            throw PersistentMembershipError.invalidDocument
        }
        try ensureCurrent(zones)
        guard selected.isSubset(of: Set(identities.keys)) else { return nil }
        return NativeDragBaseline(zones: zones, topology: topology, snapshot: snapshot,
            identities: identities, selectedNames: selected, state: state)
    }

    func synchronizeDraggedGroups(_ baseline: NativeDragBaseline, evidence: NativeDragEvidence, zones: [Zone]) throws {
        guard settings.isEnabled, !isBusy, !executor.hasPendingRecovery,
              zones == baseline.zones, currentTopology?() == baseline.topology else { return }
        performingOperation = true
        operationTopology = baseline.topology
        defer { performingOperation = false; operationTopology = nil; onStateChanged?() }
        let snapshot = try requireEnabledScan(zones: zones)
        try ensureCurrent(zones)
        guard NSEvent.pressedMouseButtons == 0,
              NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder" else { return }
        try persistentGroups.synchronizeDrag(baseline, evidence: evidence, after: snapshot)
    }

    func capturePersistentGroups(zones: [Zone]) {
        perform {
            let baseline = try persistentGroups.captureBaseline()
            let snapshot = try requireEnabledScan(zones: zones)
            let expected = try persistentGroups.captureIdentities(snapshot)
            let count = snapshot.memberships.reduce(0) { $0 + $1.items.count }
            let alert = NSAlert()
            alert.messageText = "Save \(count) current group memberships?"
            alert.informativeText = L10n.text("Update visible group assignments while retaining unavailable members and disconnected zones. Files and icon coordinates are unchanged.")
            alert.addButton(withTitle: L10n.text("Save Groups"))
            alert.addButton(withTitle: L10n.text("Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            try ensureCurrent(zones)
            let latest = try requireEnabledScan(zones: zones)
            guard latest == snapshot else { throw PersistentMembershipError.conflict(["Desktop contents changed after preview."]) }
            try PersistentMembershipStore.verify(expected, identify: persistentGroups.identity(for:))
            try ensureCurrent(zones)
            let saved = try persistentGroups.capture(latest, expectedBaseline: baseline, expectedIdentities: expected)
            showReport(title: L10n.text("Saved Groups"), text: "Saved \(saved) file identities. No files or icons moved.")
            onStateChanged?()
        }
    }

    func arrangePersistentGroups(zones: [Zone]) {
        perform {
            let observed = try requireEnabledScan(zones: [])
            let groupBaseline = try persistentGroups.captureBaseline()
            guard let groupBaseline else { throw PersistentMembershipError.invalidDocument }
            let document = try PersistentMembershipStore.decodeDocument(groupBaseline)
            let snapshot = try PersistentMembershipStore.retarget(document: document, observed: observed,
                zones: zones, identify: persistentGroups.identity(for:))
            let preview = FileArrangementPlanner.plan(snapshot, groupByType: settings.groupByType)
            guard preview.warnings.isEmpty else { throw FileOrganizationError.unsafePreview(preview.warnings) }
            let expected = try identities(for: preview)
            let alert = NSAlert()
            alert.messageText = "Restore \(preview.moves.count) saved group members?"
            alert.informativeText = L10n.text("Only currently available, positively identified members will be arranged. Missing files stay recorded. Files are not moved or renamed.\n\n") + String(preview.report.prefix(2800))
            alert.addButton(withTitle: L10n.text("Restore Groups"))
            alert.addButton(withTitle: L10n.text("Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            // Revalidate identities and geometry-derived plan after the modal
            // confirmation. A same-name replacement must not receive the old assignment.
            let latest = try requireEnabledScan(zones: [])
            try persistentGroups.requireBaseline(groupBaseline)
            let refreshed = try PersistentMembershipStore.retarget(document: document, observed: latest,
                zones: zones, identify: persistentGroups.identity(for:))
            let refreshedPreview = FileArrangementPlanner.plan(refreshed, groupByType: settings.groupByType)
            guard refreshedPreview == preview else {
                throw PersistentMembershipError.conflict(["Desktop contents changed after preview; try again."])
            }
            try ensureCurrent(zones)
            let result = try executor.apply(refreshedPreview, expectedIdentities: expected) {
                try self.ensureCurrent(zones)
                try self.persistentGroups.requireBaseline(groupBaseline)
            }
            showReport(title: L10n.text("Restored Groups"), text: result.report)
            onStateChanged?()
        }
    }

    private func rulePlan(zones: [Zone], baseline: Data?) throws -> (FileArrangementPreview, [String: DesktopFileIdentity]) {
        try persistentGroups.requireBaseline(baseline)
        let document = try baseline.map(PersistentMembershipStore.decodeDocument) ?? PersistentZoneDocument(version: 1, members: [])
        let snapshot = try requireEnabledScan(zones: zones)
        guard snapshot.isComplete else { throw PersistentMembershipError.invalidDocument }
        var identities: [String: DesktopFileIdentity] = [:]
        for item in snapshot.allItems where item.isDirectDesktopItem {
            if let identity = try? persistentGroups.identity(for: item.name) { identities[item.name] = identity }
        }
        let assignments = try PersistentMembershipStore.savedAssignments(document: document, identities: identities)
        let preview = try OrganizationRules.preview(snapshot: snapshot, zones: zones,
            eligible: { identities[$0.name] != nil }, groupByType: settings.groupByType, savedAssignments: assignments)
        try persistentGroups.requireBaseline(baseline)
        let affected = Set(preview.moves.map(\.name))
        return (preview, identities.filter { affected.contains($0.key) })
    }

    func applyOrganizationRules(zones: [Zone]) {
        perform {
            let groupBaseline = try persistentGroups.captureBaseline()
            let (preview, expected) = try rulePlan(zones: zones, baseline: groupBaseline)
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
            let (refreshed, latestIdentities) = try rulePlan(zones: zones, baseline: groupBaseline)
            guard refreshed == preview, latestIdentities == expected else {
                throw PersistentMembershipError.conflict(["Desktop contents changed after preview; try again."])
            }
            try ensureCurrent(zones)
            let result = try executor.apply(refreshed, expectedIdentities: expected) {
                try self.ensureCurrent(zones)
                try self.persistentGroups.requireBaseline(groupBaseline)
            }
            showReport(title: L10n.text("Organization Rules"), text: result.report)
            onStateChanged?()
        }
    }

    func assignDroppedItems(urls: [URL], targetID: String, zones: [Zone], expectedDrop: [String: DesktopFileIdentity]) {
        perform {
            let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            guard let desktop else { throw PersistentMembershipError.invalidDocument }
            let root = desktop.resolvingSymlinksInPath().standardizedFileURL.path
            guard !urls.isEmpty, urls.allSatisfy({
                $0.isFileURL && $0.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL.path == root
            }) else {
                throw PersistentMembershipError.conflict(["Drag items that already exist directly on the Desktop. External files are never copied."])
            }
            let names = Set(urls.map(\.lastPathComponent))
            guard names.count == urls.count else { throw PersistentMembershipError.invalidDocument }
            guard Set(expectedDrop.keys) == names else { throw PersistentMembershipError.invalidDocument }
            try PersistentMembershipStore.verify(expectedDrop, identify: persistentGroups.identity(for:))
            let identities = expectedDrop
            let groupBaseline = try persistentGroups.captureBaseline()
            func plan() throws -> FileArrangementPreview {
                for (name, identity) in identities {
                    guard try persistentGroups.identity(for: name) == identity else {
                        throw PersistentMembershipError.conflict(["Dragged item changed: \(name)"])
                    }
                }
                let snapshot = try requireEnabledScan(zones: zones)
                return try OrganizationRules.dropPreview(snapshot: snapshot, zones: zones,
                    names: names, targetID: targetID,
                    eligible: { $0.isDirectDesktopItem && (try? persistentGroups.identity(for: $0.name)) != nil },
                    groupByType: settings.groupByType)
            }
            let preview = try plan()
            guard preview.warnings.isEmpty else { throw FileOrganizationError.unsafePreview(preview.warnings) }
            let expected = try self.identities(for: preview)
            let alert = NSAlert()
            alert.messageText = "Assign \(names.count) Desktop items to this zone?"
            alert.informativeText = L10n.text("Finder icon coordinates change and selected items are saved in the receiving group. Existing target members may be reflowed. Undo also restores the recorded group state if it has not changed independently.\n\n") + String(preview.report.prefix(2800))
            alert.addButton(withTitle: L10n.text("Assign"))
            alert.addButton(withTitle: L10n.text("Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            try ensureCurrent(zones)
            let refreshed = try plan()
            guard refreshed == preview else { throw PersistentMembershipError.conflict(["Desktop contents changed after preview."]) }
            guard let target = zones.first(where: { $0.id == targetID && $0.collapsed != true }) else {
                throw PersistentMembershipError.invalidDocument
            }
            let rect = FileZoneGeometry(zone: target).rect
            let selected = refreshed.moves.filter { names.contains($0.name) }
            guard Set(selected.map(\.name)) == names, selected.allSatisfy({
                $0.targetPosition.count == 2 && rect.contains(CGPoint(x: $0.targetPosition[0], y: $0.targetPosition[1]))
            }) else { throw PersistentMembershipError.invalidDocument }
            let groupChange = try persistentGroups.prepareExplicit(identities, targetID: targetID, expectedBaseline: groupBaseline)
            _ = try executor.apply(refreshed, expectedIdentities: expected, groupChange: groupChange) {
                try self.ensureCurrent(zones)
                try self.persistentGroups.requireBaseline(groupBaseline)
            }
            onStateChanged?()
        }
    }

    /// Called only by the explicitly enabled event watcher. It never prompts,
    /// never retries failures, and moves only icon coordinates.
    func autoOrganize(zones: [Zone]) throws {
        guard settings.isEnabled, !isBusy, !executor.hasPendingRecovery else { return }
        performingOperation = true
        operationTopology = currentTopology?()
        defer { performingOperation = false; operationTopology = nil; onStateChanged?() }
        let groupBaseline = try persistentGroups.captureBaseline()
        let (preview, expected) = try rulePlan(zones: zones, baseline: groupBaseline)
        guard preview.warnings.isEmpty else { throw FileOrganizationError.unsafePreview(preview.warnings) }
        guard preview.moves.contains(where: { $0.originalPosition != $0.targetPosition }) else { return }
        try ensureCurrent(zones)
        _ = try executor.apply(preview, expectedIdentities: expected) {
            try self.ensureCurrent(zones)
            try self.persistentGroups.requireBaseline(groupBaseline)
        }
    }

    private func ensureCurrent(_ zones: [Zone]) throws {
        guard settings.isEnabled, let baseline = operationTopology,
              currentTopology?() == baseline, let actual = currentZones?(), actual == zones else {
            throw PersistentMembershipError.conflict(["Display configuration or zone layout changed."])
        }
    }

    func cancelResizeReflow() {
        guard resizeReflowSession != nil, !performingOperation else { return }
        performingOperation = true
        defer { performingOperation = false; onStateChanged?() }
        let alert = NSAlert()
        alert.messageText = L10n.text("Cancel pending Resize Reflow?")
        alert.informativeText = L10n.text("The temporary member snapshot will be discarded. Finder icon coordinates and Zone geometry will not be changed.")
        alert.addButton(withTitle: L10n.text("Cancel Reflow"))
        alert.addButton(withTitle: L10n.text("Keep Session"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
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

        perform {
            let snapshot = try requireEnabledScan(zones: zones)
            let session = try ResizeReflowSession(snapshot: snapshot)
            let expected = try PersistentMembershipStore.identities(names: session.memberships.flatMap(\.items).map(\.name), identify: persistentGroups.identity(for:))
            let populatedZones = session.memberships.filter { !$0.items.isEmpty }.count
            let alert = NSAlert()
            alert.messageText = "Resize Zones and reflow \(session.memberCount) icons?"
            alert.informativeText = "Desktop Zones will temporarily preserve the current members of \(populatedZones) populated Zone(s), then enter Edit Layout. Resize or move the Zones and choose Lock Layout. A complete reflow preview will appear before any Finder coordinates change. New items that enter a Zone during editing will not be added."
            alert.addButton(withTitle: L10n.text("Capture Members & Edit"))
            alert.addButton(withTitle: L10n.text("Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            try ensureCurrent(zones)
            try PersistentMembershipStore.verify(expected, identify: persistentGroups.identity(for:))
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
        defer { performingOperation = false; operationTopology = nil; onStateChanged?() }
        do {
            guard settings.isEnabled else { throw FileOrganizationError.disabled }
            guard !executor.hasPendingRecovery else { throw FileOrganizationError.recoveryRequired("Recover or archive the previous operation first.") }
            try ensureCurrent(zones)
            try PersistentMembershipStore.verify(reflowIdentities, identify: persistentGroups.identity(for:))
            let observed = try requireEnabledScan(zones: [])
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
            alert.messageText = "Reflow \(preview.moves.count) captured icons into the resized Zones?"
            alert.informativeText = L10n.text("The captured member count is unchanged. A complete Undo snapshot will be saved first. Files will not be moved or renamed.\n\n") + String(preview.report.prefix(2800))
            alert.addButton(withTitle: L10n.text("Reflow Icons"))
            alert.addButton(withTitle: L10n.text("Continue Editing"))
            guard alert.runModal() == .alertFirstButtonReturn else {
                onBeginResizeReflow?()
                return
            }
            try ensureCurrent(zones)
            let latest = try requireEnabledScan(zones: [])
            let refreshed = try session.retarget(zones: zones, observedItems: latest.outsideItems,
                finderItemCount: latest.finderItemCount, failures: latest.failures, iconMetrics: latest.iconMetrics)
            let refreshedPreview = FileArrangementPlanner.plan(refreshed, groupByType: settings.groupByType)
            guard refreshedPreview == preview else { throw PersistentMembershipError.conflict(["Desktop contents changed after preview."]) }
            let result = try executor.apply(refreshedPreview, expectedIdentities: reflowIdentities) { try self.ensureCurrent(zones) }
            resizeReflowSession = nil
            reflowTopology = nil
            reflowIdentities.removeAll()
            showReport(title: L10n.text("Resize Reflow Result"), text: result.report)
        } catch {
            NSAlert(error: error).runModal()
            onBeginResizeReflow?()
        }
    }

    func archiveInterruptedOperation() {
        perform(allowDuringReflow: true, allowPendingRecovery: true) {
            let expected = try executor.pendingBaseline()
            let expectedUndo = try executor.undoStateForArchive()
            let alert = NSAlert()
            alert.messageText = L10n.text("Archive unresolved operation?")
            alert.informativeText = L10n.text("No icon positions will be changed. The pending journal and active Undo will be archived, not deleted. Use only if recovery is impossible or you have manually restored your layout.")
            alert.addButton(withTitle: L10n.text("Archive"))
            alert.addButton(withTitle: L10n.text("Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            try executor.archiveUnrecoverablePending(expected: expected, expectedUndo: expectedUndo)
        }
        onStateChanged?()
    }

    func recoverInterruptedOperation() {
        perform(allowDuringReflow: true, allowPendingRecovery: true) {
            guard settings.isEnabled else { throw FileOrganizationError.disabled }
            let expected = try executor.pendingBaseline()
            let expectedUndo = try executor.undoStateForArchive()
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
            let result = try executor.recoverPending(expected: expected, expectedUndo: expectedUndo) {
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
        defer { onStateChanged?() }
        perform {
            guard settings.isEnabled else { throw FileOrganizationError.disabled }
            let expected = try executor.undoBaseline()
            let alert = NSAlert()
            alert.messageText = L10n.text("Undo the last Zone arrangement?")
            alert.informativeText = L10n.text("Finder icon coordinates will be restored from the last verified snapshot, along with any recorded group change. Independently changed groups block combined Undo. Files will not be moved or renamed.")
            alert.addButton(withTitle: L10n.text("Restore Positions"))
            alert.addButton(withTitle: L10n.text("Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            guard settings.isEnabled, let baseline = operationTopology, currentTopology?() == baseline, currentZones?() != nil else {
                throw PersistentMembershipError.conflict(["Display configuration changed."])
            }
            let result = try executor.undo(expected: expected) {
                guard self.settings.isEnabled, self.currentTopology?() == baseline,
                      self.currentZones?() != nil else {
                    throw PersistentMembershipError.conflict(["Session or display configuration changed."])
                }
            }
            showReport(title: L10n.text("Zone Arrangement Undo"), text: result.report)
        }
    }

    private func requireEnabledScan(zones: [Zone], includeSelection: Bool = false) throws -> FileMembershipSnapshot {
        guard settings.isEnabled else { throw FileOrganizationError.disabled }
        let snapshot = try membershipService.scan(zones: zones, includeSelection: includeSelection)
        if let topology = currentTopology?(), topology.screens.count > 1 {
            let items = snapshot.memberships.flatMap(\.items) + snapshot.outsideItems
            guard items.allSatisfy({ FinderCoordinateMapper.accepts(position: $0.position, topology: topology) }) else {
                throw PersistentMembershipError.conflict(["Finder returned positions outside the connected display geometry."])
            }
        }
        return snapshot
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
        defer { performingOperation = false; operationTopology = nil; onStateChanged?() }
        do {
            try operation()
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
