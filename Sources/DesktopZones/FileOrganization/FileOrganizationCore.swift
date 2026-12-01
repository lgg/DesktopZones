import AppKit
import Foundation
import UniformTypeIdentifiers
import Dispatch
import CoreFoundation

struct FileZoneGeometry: Equatable, Sendable {
    let id: String
    let rect: CGRect
    let isCollapsed: Bool

    init(zone: Zone) {
        id = zone.id
        rect = CGRect(x: zone.x, y: zone.y, width: zone.width, height: zone.height)
        isCollapsed = zone.collapsed == true
    }
}

struct FinderDesktopEntry: Equatable, Sendable {
    let name: String
    let position: [Int]
    let nameExtension: String
    let isFolder: Bool
    // Raw Finder URL is retained for an exact object check inside write scripts.
    let finderURL: String?
    let isDirectDesktopItem: Bool

    init(
        name: String,
        position: [Int],
        nameExtension: String = "",
        isFolder: Bool = false,
        finderURL: String? = nil,
        isDirectDesktopItem: Bool = true
    ) {
        self.name = name
        self.position = position
        self.nameExtension = nameExtension
        self.isFolder = isFolder
        self.finderURL = finderURL
        self.isDirectDesktopItem = isDirectDesktopItem
    }

    var hasValidPosition: Bool {
        position.count == 2 && position.allSatisfy { Int32(exactly: $0) != nil }
    }

    var positionDescription: String { hasValidPosition ? "(\(position[0]), \(position[1]))" : "(invalid position)" }

    var typeGroupKey: String {
        if isFolder { return "folder" }
        let normalized = nameExtension.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return "file-without-extension" }
        return UTType(filenameExtension: normalized)?.identifier ?? "extension:\(normalized)"
    }

    var typeGroupLabel: String {
        if isFolder { return "Folder" }
        let normalized = nameExtension.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return "File without extension" }
        let canonical = UTType(filenameExtension: normalized)?.preferredFilenameExtension
            ?? normalized
        return ".\(canonical.uppercased())"
    }
}

enum FileTypeGrouping {
    static func groupPreservingFirstOccurrence(
        _ items: [FinderDesktopEntry]
    ) -> [FinderDesktopEntry] {
        var order: [String] = []
        var buckets: [String: [FinderDesktopEntry]] = [:]
        for item in items {
            let key = item.typeGroupKey
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(item)
        }
        return order.flatMap { buckets[$0] ?? [] }
    }
}

struct ZoneFileMembership: Equatable, Sendable {
    let zone: FileZoneGeometry
    let items: [FinderDesktopEntry]
}

/// Additional read-only evidence. Finder's scripting dictionary can report
/// "not arranged" for a sort mode its enumeration does not represent.
/// DesktopViewSettings is an undocumented preference schema, not a live API.
/// Missing/malformed data must not itself authorize coordinate mutations.
enum FinderDesktopPreferenceEvidence: String, Sendable {
    case compatible, conflicting, unknown

    static func classify(_ raw: Any?) -> Self {
        guard let settings = raw as? [String: Any] else { return .unknown }
        let grouping = settings["GroupBy"] as? String
        let arrangement = (settings["IconViewSettings"] as? [String: Any])?["arrangeBy"] as? String
        if let grouping, grouping != "None" { return .conflicting }
        if let arrangement, arrangement != "none" { return .conflicting }
        guard grouping == "None", arrangement == "none" else { return .unknown }
        return .compatible
    }

    static func read() -> Self {
        classify(CFPreferencesCopyAppValue("DesktopViewSettings" as CFString, "com.apple.finder" as CFString))
    }

    func permitsFreeArrangement(_ scriptReportsFree: Bool) -> Bool {
        self == .compatible && scriptReportsFree
    }
}

/// Conservative estimate of the desktop icon and its label, in logical points.
struct FinderIconMetrics: Codable, Equatable, Sendable {
    let iconSize: Int
    let textSize: Int
    let labelsBelow: Bool
    let showsInfo: Bool
    let freeArrangement: Bool

    static let baseline = Self(iconSize: 48, textSize: 12, labelsBelow: true, showsInfo: false, freeArrangement: true)

    var isValid: Bool { (16...512).contains(iconSize) && (8...32).contains(textSize) }
    var supportsCoordinateWrites: Bool { isValid && labelsBelow && freeArrangement }
    var width: CGFloat { max(80, CGFloat(iconSize) + 8, CGFloat(textSize) * 6) }
    var height: CGFloat { max(80, CGFloat(iconSize) + CGFloat(textSize) * (showsInfo ? 4 : 2) + 8) }
    var anchor: CGFloat { max(25, CGFloat(iconSize) / 2 + 1) }

    func estimatedFootprint(at position: [Int]) -> CGRect? {
        guard isValid, position.count == 2, position.allSatisfy({ Int32(exactly: $0) != nil }) else { return nil }
        return CGRect(x: CGFloat(position[0]) - width / 2, y: CGFloat(position[1]) - anchor,
            width: width, height: height)
    }

    func clearance(around zone: CGRect) -> CGRect {
        // Preserve the prior minimum 40pt clearance, but expand it when
        // the configured icon or estimated labels need more space.
        zone.insetBy(dx: -max(40, width / 2), dy: -max(40, max(anchor, height - anchor)))
    }
}

struct FileMembershipSnapshot: Equatable, Sendable {
    let finderItemCount: Int
    let memberships: [ZoneFileMembership]
    let outsideItems: [FinderDesktopEntry]
    let failures: [String]
    var selectedNames: Set<String>? = nil
    var iconMetrics: FinderIconMetrics? = nil

    var allItems: [FinderDesktopEntry] { memberships.flatMap(\.items) + outsideItems }

    /// Finder name-based specifiers are not guaranteed case-sensitive even
    /// on a case-sensitive filesystem. Refuse ambiguous names before writes.
    static func unambiguousNames(_ names: [String]) -> Bool {
        let folded = names.map { $0.precomposedStringWithCanonicalMapping.folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
            locale: Locale(identifier: "en_US_POSIX")) }
        return Set(names).count == names.count && Set(folded).count == names.count
    }

    var isComplete: Bool {
        let items = allItems
        return failures.isEmpty && (0...4096).contains(finderItemCount) && finderItemCount == items.count &&
            Self.unambiguousNames(items.map(\.name)) &&
            items.allSatisfy { !$0.name.isEmpty && $0.hasValidPosition } &&
            Set(memberships.map { $0.zone.id }).count == memberships.count &&
            (selectedNames.map { $0.isSubset(of: Set(items.map(\.name))) } ?? true) &&
            (iconMetrics?.isValid ?? true)
    }

    var supportsGeometryCapture: Bool {
        isComplete && iconMetrics?.supportsCoordinateWrites == true
    }

    var report: String {
        var sections = [
            "READ-ONLY FINDER SNAPSHOT",
            "Geometry usable for organization: \(supportsGeometryCapture ? "yes (not native-validated)" : "no / unknown; membership may be stale")",
            "Finder Desktop items: \(finderItemCount)",
            "Positions read: \(memberships.reduce(0) { $0 + $1.items.count } + outsideItems.count)",
            "Failures: \(failures.count)",
        ]
        for membership in memberships {
            let rows = membership.items.isEmpty ? "  (empty)" : membership.items.map {
                "  • [\($0.typeGroupLabel)] \($0.name) @ \($0.positionDescription)"
            }.joined(separator: "\n")
            sections.append("\(membership.zone.id) — \(membership.items.count) item(s)\n" + rows)
        }
        let outsideRows = outsideItems.isEmpty ? "  (none)" : outsideItems.map {
            "  • [\($0.typeGroupLabel)] \($0.name) @ \($0.positionDescription)"
        }.joined(separator: "\n")
        sections.append("Outside all Zones — \(outsideItems.count) item(s)\n" + outsideRows)
        if !failures.isEmpty {
            sections.append("Failures\n" + failures.map { "  • \($0)" }.joined(separator: "\n"))
        }
        return sections.joined(separator: "\n\n")
    }
}

enum FileOrganizationError: LocalizedError {
    case disabled
    case finder(message: String, number: Int?)
    case malformedFinderResult
    case unsafePreview([String])
    case noMoves
    case recoveryRequired(String)
    case noUndoSnapshot
    case invalidUndoSnapshot
    case staleUndoSnapshot(issues: [String], archivedPath: String?)
    case noResizeReflowMembers
    case invalidResizeReflow([String])

    // These errors reflect an interrupted or inconclusive gesture rather
    // than a disabled integration. They must not be retried automatically.
    var isTransientNativeDragFailure: Bool {
        guard case let .finder(_, number) = self, let number else { return false }
        return [-1712, 7206, 7208, 7209, 7210, 7211].contains(number)
    }

    var errorDescription: String? {
        switch self {
        case .disabled:
            return "Experimental Finder integration is disabled."
        case let .finder(message, number):
            if let number { return "Finder operation failed (\(number)): \(message)" }
            return "Finder operation failed: \(message)"
        case .malformedFinderResult:
            return "Finder returned an unexpected result."
        case let .unsafePreview(warnings):
            return "The arrangement preview is not safe to apply: \(warnings.joined(separator: "; "))"
        case .recoveryRequired(let message):
            return "The operation may be partially applied. Recover or archive the pending transaction before continuing: \(message)"
        case .noMoves:
            return "There are no Zone members to arrange."
        case .noUndoSnapshot:
            return "There is no previous arrangement to undo."
        case .invalidUndoSnapshot:
            return "The saved Undo snapshot is invalid."
        case let .staleUndoSnapshot(issues, archivedPath):
            let archive = archivedPath.map { " The stale snapshot was preserved at \($0)." }
                ?? " The stale snapshot could not be archived, but no icon positions were changed."
            return "The saved Undo snapshot is stale, so no icon positions were changed: \(issues.joined(separator: "; ")).\(archive)"
        case .noResizeReflowMembers:
            return "There are no Zone members to preserve for Resize Reflow."
        case let .invalidResizeReflow(issues):
            return "Resize Reflow cannot continue, so no icon positions were changed: \(issues.joined(separator: "; "))."
        }
    }
}

struct ResizeReflowSession: Equatable, Sendable {
    let capturedZones: [FileZoneGeometry]
    let memberships: [ZoneFileMembership]

    init(snapshot: FileMembershipSnapshot) throws {
        guard snapshot.isComplete else { throw FileOrganizationError.invalidResizeReflow(["Incomplete Finder snapshot"]) }
        guard snapshot.memberships.allSatisfy({ $0.items.isEmpty || !$0.zone.isCollapsed }) else {
            throw FileOrganizationError.invalidResizeReflow(["Expand populated zones before capturing resize members."])
        }
        guard snapshot.memberships.allSatisfy({ $0.items.allSatisfy(\.isDirectDesktopItem) }) else {
            throw FileOrganizationError.invalidResizeReflow(["Captured members include a virtual or unverified Finder item."])
        }
        let memberCount = snapshot.memberships.reduce(0) { $0 + $1.items.count }
        guard memberCount > 0 else { throw FileOrganizationError.noResizeReflowMembers }
        capturedZones = snapshot.memberships.map(\.zone)
        memberships = snapshot.memberships
    }

    var memberCount: Int {
        memberships.reduce(0) { $0 + $1.items.count }
    }

    var capturedZoneCount: Int { capturedZones.count }

    @MainActor
    func retarget(
        zones: [Zone],
        observedItems: [FinderDesktopEntry],
        finderItemCount: Int,
        failures: [String],
        iconMetrics: FinderIconMetrics? = nil
    ) throws -> FileMembershipSnapshot {
        let geometries = zones.map(FileZoneGeometry.init)
        let observation = FileMembershipSnapshot(finderItemCount: finderItemCount, memberships: [],
            outsideItems: observedItems, failures: failures, iconMetrics: iconMetrics)
        guard LayoutValidation.valid(zones), observation.isComplete else {
            throw FileOrganizationError.invalidResizeReflow(["Duplicate or malformed Finder entries"])
        }
        let geometryByID = Dictionary(uniqueKeysWithValues: geometries.map { ($0.id, $0) })
        let observedByName = Dictionary(uniqueKeysWithValues: observedItems.map { ($0.name, $0) })
        var issues: [String] = []
        var retained: [ZoneFileMembership] = []
        var retainedNames = Set<String>()

        for membership in memberships {
            guard let geometry = geometryByID[membership.zone.id] else {
                if !membership.items.isEmpty { issues.append("Zone \(membership.zone.id) was deleted") }
                continue
            }
            var items: [FinderDesktopEntry] = []
            for captured in membership.items {
                guard let observed = observedByName[captured.name] else {
                    issues.append("\(captured.name) is missing or unreadable")
                    continue
                }
                // Positions may change while editing, but a virtual item,
                // URL/provenance or metadata replacement is not the captured object.
                guard captured.isDirectDesktopItem, observed.isDirectDesktopItem,
                      captured.finderURL == observed.finderURL,
                      captured.isFolder == observed.isFolder,
                      captured.nameExtension == observed.nameExtension else {
                    issues.append("\(captured.name) changed Finder object metadata")
                    continue
                }
                items.append(observed)
                retainedNames.insert(observed.name)
            }
            retained.append(ZoneFileMembership(zone: geometry, items: items))
        }
        guard issues.isEmpty else {
            throw FileOrganizationError.invalidResizeReflow(issues)
        }
        let retainedIDs = Set(retained.map { $0.zone.id })
        // Include newly created zones, so the planner can detect overlaps with them.
        retained.append(contentsOf: geometries.filter { !retainedIDs.contains($0.id) }.map {
            ZoneFileMembership(zone: $0, items: [])
        })
        let outside = observedItems.filter { !retainedNames.contains($0.name) }
        return FileMembershipSnapshot(
            finderItemCount: finderItemCount,
            memberships: retained,
            outsideItems: FinderMembershipService.rowMajorSorted(outside),
            failures: failures, iconMetrics: iconMetrics
        )
    }
}

/// Shared URL provenance rules for Finder scan rows and explicit pasteboard
/// drops. Reject remote authorities and URL metadata before resolving the
/// parent path. File identity is verified separately before any mutation.
enum DesktopItemURLPolicy {
    private static func localName(_ url: URL) -> String? {
        guard url.isFileURL, url.path.hasPrefix("/"),
              (url.host == nil || url.host == "" || url.host?.lowercased() == "localhost"),
              url.user == nil, url.password == nil, url.port == nil,
              url.query == nil, url.fragment == nil,
              PersistentMembershipStore.isSafeName(url.lastPathComponent) else { return nil }
        return url.lastPathComponent
    }

    static func directName(_ url: URL, desktop: URL) -> String? {
        guard let name = localName(url), desktop.isFileURL,
              url.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL.path ==
                desktop.resolvingSymlinksInPath().standardizedFileURL.path else { return nil }
        return name
    }

    static func dropNames(_ urls: [URL], desktop: URL) -> [String]? {
        guard (1...512).contains(urls.count), desktop.isFileURL else { return nil }
        var names: [String] = []
        var parents = Set<URL>()
        for url in urls {
            guard let name = localName(url) else { return nil }
            names.append(name)
            parents.insert(url.deletingLastPathComponent())
        }
        guard FileMembershipSnapshot.unambiguousNames(names) else { return nil }
        let root = desktop.resolvingSymlinksInPath().standardizedFileURL.path
        guard parents.allSatisfy({ $0.resolvingSymlinksInPath().standardizedFileURL.path == root }) else { return nil }
        return names
    }
}

/// Main-actor-owned single-flight gate. A cancelled caller must still wait
/// for the reserved AppleScript call to finish before releasing the slot.
struct FinderReadGate {
    private(set) var isOccupied = false

    mutating func acquire() -> Bool {
        guard !isOccupied else { return false }
        isOccupied = true
        return true
    }

    mutating func release() { isOccupied = false }
}

@MainActor
final class FinderMembershipService {
    // All background AppleScript work is serialized. Never pass an Apple
    // event descriptor or NSAppleScript instance across isolation boundaries.
    private nonisolated static let readQueue = DispatchQueue(label: "com.steven.DesktopZones.finder-read", qos: .userInitiated)
    private static var readGate = FinderReadGate()

    nonisolated static let scanScript = """
    with timeout of 5 seconds
    tell application "Finder"
        set scanStarted to current date
        set viewOptions to icon view options of container window of desktop
        set metricsBefore to {icon size of viewOptions, text size of viewOptions, (label position of viewOptions is equal to bottom), shows item info of viewOptions, (arrangement of viewOptions is equal to (not arranged))}
        set itemNames to name of every item of desktop
        if (count of itemNames) > 4096 then error "Desktop item limit exceeded." number 7209
        if ((current date) - scanStarted) > 15 then error "Desktop scan time budget exceeded." number 7210
        set resultRows to {}
        set failureRows to {}
        repeat with itemNameReference in itemNames
            if ((current date) - scanStarted) > 15 then error "Desktop scan time budget exceeded." number 7210
            set itemName to itemNameReference as text
            try
                set desktopItem to item itemName of desktop
                set itemPosition to desktop position of desktopItem
                set folderItem to class of desktopItem is folder
                set extensionText to ""
                -- A failed property read is not an extensionless file.
                -- The outer handler records the failure and planning refuses
                -- incomplete scans. Folders do not need an extension read.
                if not folderItem then
                    set rawExtension to name extension of desktopItem
                    if rawExtension is not missing value then set extensionText to rawExtension as text
                end if
                set itemURL to ""
                try
                    set rawURL to URL of desktopItem
                    if rawURL is not missing value then set itemURL to rawURL as text
                on error errorMessage number errorNumber
                    if errorNumber is -1712 or errorNumber is -1743 then error errorMessage number errorNumber
                end try
                set end of resultRows to {itemName, itemPosition, extensionText, folderItem, itemURL}
            on error errorMessage number errorNumber
                if errorNumber is -1712 or errorNumber is -1743 then error errorMessage number errorNumber
                set end of failureRows to {itemName, errorNumber, errorMessage}
            end try
        end repeat
        if ((current date) - scanStarted) > 15 then error "Desktop scan time budget exceeded." number 7210
        set itemNamesAfter to name of every item of desktop
        considering case, diacriticals, expansion, hyphens, punctuation and white space
            if itemNamesAfter is not equal to itemNames then error "Desktop contents changed during scan." number 7211
        end considering
        set viewOptions to icon view options of container window of desktop
        set metricsAfter to {icon size of viewOptions, text size of viewOptions, (label position of viewOptions is equal to bottom), shows item info of viewOptions, (arrangement of viewOptions is equal to (not arranged))}
        if metricsBefore is not equal to metricsAfter then error "Finder desktop view options changed during scan." number 7208
        if ((current date) - scanStarted) > 15 then error "Desktop scan time budget exceeded." number 7210
        return {count of itemNames, resultRows, failureRows, metricsBefore}
    end tell
    end timeout
    """

    /// Selection is queried only for explicitly enabled native drag tracking.
    /// Require the same selection on both sides of the coordinate scan.
    nonisolated static var scanScriptWithSelection: String {
        let selectionBefore = """
        set selectedURLsBefore to {}
        set selectionBefore to (get selection)
        if (count of selectionBefore) > 256 then error "Finder selection limit exceeded." number 7209
        repeat with selectedItem in selectionBefore
            if ((current date) - scanStarted) > 15 then error "Finder selection scan time budget exceeded." number 7210
            set end of selectedURLsBefore to (URL of (contents of selectedItem)) as text
        end repeat
        set itemNames to name of every item of desktop
        """
        let selectionAfter = """
        set selectedURLsAfter to {}
        set selectionAfter to (get selection)
        if (count of selectionAfter) > 256 then error "Finder selection limit exceeded." number 7209
        repeat with selectedItem in selectionAfter
            if ((current date) - scanStarted) > 15 then error "Finder selection scan time budget exceeded." number 7210
            set end of selectedURLsAfter to (URL of (contents of selectedItem)) as text
        end repeat
        if ((current date) - scanStarted) > 15 then error "Finder selection scan time budget exceeded." number 7210
        considering case, diacriticals, expansion, hyphens, punctuation and white space
            if selectedURLsBefore is not equal to selectedURLsAfter then error "Finder selection changed during scan." number 7206
        end considering
        return {count of itemNames, resultRows, failureRows, metricsBefore, selectedURLsBefore}
        """
        let withSelection = bulkScanScript.replacingOccurrences(of: "set itemNames to name of every item of desktop", with: selectionBefore)
            .replacingOccurrences(of: "return {count of itemNames, resultRows, failureRows, metricsBefore}", with: selectionAfter)
        return boundedNativeDragScript(withSelection)
    }

    /// The release scan needs the same bounded bulk path but does not depend
    /// on the selection still being present after Finder completes the drop.
    nonisolated static var scanScriptForDragCompletion: String {
        boundedNativeDragScript(bulkScanScript)
    }

    private nonisolated static func boundedNativeDragScript(_ source: String) -> String {
        source.replacingOccurrences(of: "with timeout of 5 seconds", with: "with timeout of 1 second")
            .replacingOccurrences(of: "(count of itemNames) > 4096", with: "(count of itemNames) > 256")
            .replacingOccurrences(of: "scanStarted) > 15", with: "scanStarted) > 1")
    }

    private nonisolated static var bulkScanScript: String {
        // Prefer a grouped property read to per-icon AppleEvent round trips.
        // Fall back only for unsupported-response errors within the same budget.
        let first = "repeat with itemNameReference in itemNames"
        guard let start = scanScript.range(of: first),
              let finish = scanScript.range(of: "end repeat", range: start.upperBound..<scanScript.endIndex) else {
            return "error \"Missing native drag scan loop.\" number 7207"
        }
        let loopRange = start.lowerBound..<finish.upperBound
        let fallback = String(scanScript[loopRange])
        let batch = """
        try
            set bulkData to {name, desktop position, name extension, class, URL} of every item of desktop
            if (count of bulkData) is not equal to 5 then error "Unexpected bulk Finder response." number 7207
            set bulkNames to item 1 of bulkData
            set bulkPositions to item 2 of bulkData
            set bulkExtensions to item 3 of bulkData
            set bulkClasses to item 4 of bulkData
            set bulkURLs to item 5 of bulkData
            if (class of bulkNames is not list) or (class of bulkPositions is not list) or (class of bulkExtensions is not list) or (class of bulkClasses is not list) or (class of bulkURLs is not list) then error "Unexpected bulk Finder response." number 7207
            set bulkCount to count of itemNames
            if (count of bulkNames) is not equal to bulkCount or (count of bulkPositions) is not equal to bulkCount or (count of bulkExtensions) is not equal to bulkCount or (count of bulkClasses) is not equal to bulkCount or (count of bulkURLs) is not equal to bulkCount then error "Unexpected bulk Finder response." number 7207
            considering case, diacriticals, expansion, hyphens, punctuation and white space
                if bulkNames is not equal to itemNames then error "Desktop changed during bulk scan." number 7211
            end considering
            repeat with rowIndex from 1 to bulkCount
                if ((current date) - scanStarted) > 15 then error "Desktop scan time budget exceeded." number 7210
                set extensionText to item rowIndex of bulkExtensions
                if extensionText is missing value then set extensionText to ""
                set itemURL to item rowIndex of bulkURLs
                if itemURL is missing value then set itemURL to ""
                set end of resultRows to {item rowIndex of bulkNames, item rowIndex of bulkPositions, extensionText as text, (item rowIndex of bulkClasses is folder), itemURL as text}
            end repeat
            set namesAndURLsAfter to {name, URL} of every item of desktop
            considering case, diacriticals, expansion, hyphens, punctuation and white space
                if namesAndURLsAfter is not equal to {bulkNames, bulkURLs} then error "Desktop changed during bulk scan." number 7211
            end considering
        on error errorMessage number errorNumber
            if errorNumber is not in {7207, -1700, -1708, -1728, -10000} then error errorMessage number errorNumber
            if ((current date) - scanStarted) > 15 then error "Desktop scan time budget exceeded." number 7210
            set resultRows to {}
            set failureRows to {}
            \(fallback)
        end try
        """
        return scanScript.replacingCharacters(in: loopRange, with: batch)
    }

    static func runningFinderPID() throws -> pid_t {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder")
            .filter { !$0.isTerminated }
        guard running.count == 1, let finder = running.first else {
            throw FileOrganizationError.finder(message: "Finder is not running or its identity is ambiguous.", number: nil)
        }
        return finder.processIdentifier
    }

    func scan(zones: [Zone], includeSelection: Bool = false) throws -> FileMembershipSnapshot {
        guard Self.readGate.acquire() else {
            throw FileOrganizationError.finder(message: "Another Finder read is still in progress.", number: nil)
        }
        defer { Self.readGate.release() }
        let finderPID = try Self.runningFinderPID()
        let snapshot = try Self.readSnapshot(zones: zones, includeSelection: includeSelection)
        guard try Self.runningFinderPID() == finderPID else {
            throw FileOrganizationError.finder(message: "Finder restarted during the scan.", number: nil)
        }
        return snapshot
    }

    /// Keep the gate until the worker actually finishes, even if the caller
    /// invalidates its result. Cancellation cannot stop a live AppleEvent.
    func scanAsync(zones: [Zone], includeSelection: Bool = false,
                   nativeDragCompletion: Bool = false) async throws -> FileMembershipSnapshot {
        try Task.checkCancellation()
        guard Self.readGate.acquire() else {
            throw FileOrganizationError.finder(message: "Another Finder read is still in progress.", number: nil)
        }
        defer { Self.readGate.release() }
        let finderPID = try Self.runningFinderPID()
        let snapshot: FileMembershipSnapshot = try await withCheckedThrowingContinuation { continuation in
            Self.readQueue.async {
                let result = autoreleasepool {
                    Result { try Self.readSnapshot(zones: zones, includeSelection: includeSelection,
                        nativeDragCompletion: nativeDragCompletion) }
                }
                continuation.resume(with: result)
            }
        }
        try Task.checkCancellation()
        guard try Self.runningFinderPID() == finderPID else {
            throw FileOrganizationError.finder(message: "Finder restarted during the scan.", number: nil)
        }
        return snapshot
    }

    private nonisolated static func readSnapshot(zones: [Zone], includeSelection: Bool,
                                                 nativeDragCompletion: Bool = false) throws -> FileMembershipSnapshot {
        let preferenceBefore = FinderDesktopPreferenceEvidence.read()
        let source = includeSelection ? Self.scanScriptWithSelection :
            (nativeDragCompletion ? Self.scanScriptForDragCompletion : Self.scanScript)
        let script = NSAppleScript(source: source)
        var errorInfo: NSDictionary?
        // Do not decode a descriptor when execution reported an error, even
        // with SDKs that import executeAndReturnError as nonoptional.
        guard let descriptor = script?.executeAndReturnError(&errorInfo), errorInfo == nil else {
            let message = errorInfo?[NSAppleScript.errorMessage] as? String ?? "Unknown AppleScript error"
            let number = errorInfo?[NSAppleScript.errorNumber] as? Int
            throw FileOrganizationError.finder(message: message, number: number)
        }
        let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        let decoded = try Self.decode(descriptor, desktop: desktop)
        guard let metrics = decoded.iconMetrics, metrics.isValid else { throw FileOrganizationError.malformedFinderResult }
        var snapshot = Self.assign(
            items: decoded.items,
            finderItemCount: decoded.totalCount,
            failures: decoded.failures,
            zones: zones.map(FileZoneGeometry.init)
        )
        let preferenceAfter = FinderDesktopPreferenceEvidence.read()
        // Preserve read-only diagnostics when evidence is unavailable, but
        // downgrade the effective metric so planning/native drag cannot act.
        snapshot.iconMetrics = FinderIconMetrics(iconSize: metrics.iconSize, textSize: metrics.textSize,
            labelsBelow: metrics.labelsBelow, showsInfo: metrics.showsInfo,
            freeArrangement: preferenceBefore == preferenceAfter &&
                preferenceAfter.permitsFreeArrangement(metrics.freeArrangement))
        if includeSelection {
            guard let urls = decoded.selectedURLs else { throw FileOrganizationError.malformedFinderResult }
            snapshot.selectedNames = Self.selectedNames(urls: urls, items: decoded.items)
        }
        return snapshot
    }

    nonisolated static func integer(_ descriptor: NSAppleEventDescriptor) -> Int? {
        guard descriptor.descriptorType == typeSInt32 || descriptor.descriptorType == typeSInt16 else { return nil }
        return Int(descriptor.int32Value)
    }

    nonisolated static func directDesktopURL(_ raw: String, name: String, desktop: URL?) -> Bool {
        guard let desktop, let url = URL(string: raw) else { return false }
        return DesktopItemURLPolicy.directName(url, desktop: desktop) == name
    }

    nonisolated static func selectedNames(urls: [String], items: [FinderDesktopEntry]) -> Set<String>? {
        guard !urls.isEmpty, Set(urls).count == urls.count else { return nil }
        var byURL: [String: String] = [:]
        for item in items where item.isDirectDesktopItem {
            guard let url = item.finderURL else { continue }
            guard byURL.updateValue(item.name, forKey: url) == nil else { return nil }
        }
        var names = Set<String>()
        for url in urls {
            guard let name = byURL[url], names.insert(name).inserted else { return nil }
        }
        return names
    }

    nonisolated static func decode(
        _ descriptor: NSAppleEventDescriptor, desktop: URL? = nil
    ) throws -> (totalCount: Int, items: [FinderDesktopEntry], failures: [String], selectedURLs: [String]?, iconMetrics: FinderIconMetrics?) {
        guard descriptor.descriptorType == typeAEList,
              (3...5).contains(descriptor.numberOfItems),
              let countDescriptor = descriptor.atIndex(1),
              let rowsDescriptor = descriptor.atIndex(2),
              let failuresDescriptor = descriptor.atIndex(3),
              let total = integer(countDescriptor), (0...4096).contains(total),
              rowsDescriptor.descriptorType == typeAEList, failuresDescriptor.descriptorType == typeAEList,
              rowsDescriptor.numberOfItems + failuresDescriptor.numberOfItems == total else {
            throw FileOrganizationError.malformedFinderResult
        }
        var items: [FinderDesktopEntry] = []
        if rowsDescriptor.numberOfItems > 0 {
            for index in 1...rowsDescriptor.numberOfItems {
                guard let row = rowsDescriptor.atIndex(index), row.descriptorType == typeAEList, row.numberOfItems == 5,
                      let name = row.atIndex(1)?.stringValue, !name.isEmpty,
                      let point = row.atIndex(2), point.descriptorType == typeAEList, point.numberOfItems == 2,
                      let x = point.atIndex(1).flatMap(integer), let y = point.atIndex(2).flatMap(integer),
                      let extensionText = row.atIndex(3)?.stringValue,
                      let folderDescriptor = row.atIndex(4),
                      [typeBoolean, typeTrue, typeFalse].contains(folderDescriptor.descriptorType),
                      let rawURL = row.atIndex(5)?.stringValue else {
                    throw FileOrganizationError.malformedFinderResult
                }
                items.append(FinderDesktopEntry(
                    name: name,
                    position: [x, y],
                    // Folder type is authoritative; normalize its extension
                    // across the bulk and per-item fallback paths.
                    nameExtension: folderDescriptor.booleanValue ? "" : extensionText,
                    isFolder: folderDescriptor.booleanValue,
                    finderURL: rawURL.isEmpty ? nil : rawURL,
                    isDirectDesktopItem: Self.directDesktopURL(rawURL, name: name, desktop: desktop)
                ))
            }
        }
        var failures: [String] = []
        if failuresDescriptor.numberOfItems > 0 {
            for index in 1...failuresDescriptor.numberOfItems {
                guard let row = failuresDescriptor.atIndex(index), row.descriptorType == typeAEList, row.numberOfItems == 3,
                      let name = row.atIndex(1)?.stringValue,
                      let number = row.atIndex(2).flatMap(integer),
                      let message = row.atIndex(3)?.stringValue else {
                    throw FileOrganizationError.malformedFinderResult
                }
                failures.append("\(name) [\(number)]: \(message)")
            }
        }
        guard items.count + failures.count == total,
              Set(items.map(\.name)).count == items.count else { throw FileOrganizationError.malformedFinderResult }
        var metrics: FinderIconMetrics? = nil
        if descriptor.numberOfItems >= 4 {
            guard let view = descriptor.atIndex(4), view.descriptorType == typeAEList, view.numberOfItems == 5,
                  let icon = view.atIndex(1).flatMap(integer), let text = view.atIndex(2).flatMap(integer),
                  let below = view.atIndex(3), let info = view.atIndex(4), let free = view.atIndex(5),
                  [below, info, free].allSatisfy({ [typeBoolean, typeTrue, typeFalse].contains($0.descriptorType) }) else {
                throw FileOrganizationError.malformedFinderResult
            }
            let decoded = FinderIconMetrics(iconSize: icon, textSize: text, labelsBelow: below.booleanValue,
                showsInfo: info.booleanValue, freeArrangement: free.booleanValue)
            guard decoded.isValid else { throw FileOrganizationError.malformedFinderResult }
            metrics = decoded
        }
        var selectedURLs: [String]? = nil
        if descriptor.numberOfItems == 5 {
            guard let selection = descriptor.atIndex(5), selection.descriptorType == typeAEList,
                  selection.numberOfItems <= total else { throw FileOrganizationError.malformedFinderResult }
            var urls: [String] = []
            if selection.numberOfItems > 0 {
                for index in 1...selection.numberOfItems {
                    guard let url = selection.atIndex(index)?.stringValue, !url.isEmpty else {
                        throw FileOrganizationError.malformedFinderResult
                    }
                    urls.append(url)
                }
            }
            selectedURLs = urls
        }
        return (total, items, failures, selectedURLs, metrics)
    }

    nonisolated static func assign(
        items: [FinderDesktopEntry],
        finderItemCount: Int,
        failures: [String],
        zones: [FileZoneGeometry]
    ) -> FileMembershipSnapshot {
        var grouped = Array(repeating: [FinderDesktopEntry](), count: zones.count)
        var outside: [FinderDesktopEntry] = []
        var allFailures = failures
        for item in items {
            guard item.hasValidPosition else { allFailures.append("Malformed item position: \(item.name)"); continue }
            let point = CGPoint(x: item.position[0], y: item.position[1])
            let matches = zones.indices.filter { zones[$0].rect.contains(point) }
            if matches.count == 1, let index = matches.first {
                grouped[index].append(item)
            } else {
                outside.append(item)
                if matches.count > 1 { allFailures.append("Ambiguous overlapping zones for: \(item.name)") }
            }
        }
        return FileMembershipSnapshot(
            finderItemCount: finderItemCount,
            memberships: zip(zones, grouped).map {
                ZoneFileMembership(zone: $0.0, items: rowMajorSorted($0.1))
            },
            outsideItems: rowMajorSorted(outside),
            failures: allFailures
        )
    }

    nonisolated static func rowMajorSorted(
        _ items: [FinderDesktopEntry],
        rowTolerance: Int = 40
    ) -> [FinderDesktopEntry] {
        let vertical = items.filter(\.hasValidPosition).sorted {
            $0.position[1] == $1.position[1]
                ? $0.position[0] < $1.position[0]
                : $0.position[1] < $1.position[1]
        }
        var rows: [[FinderDesktopEntry]] = []
        var rowSum = 0.0
        for item in vertical {
            if let last = rows.indices.last {
                let averageY = rowSum / Double(rows[last].count)
                if abs(Double(item.position[1]) - averageY) <= Double(max(0, rowTolerance)) {
                    rows[last].append(item)
                    rowSum += Double(item.position[1])
                    continue
                }
            }
            rows.append([item])
            rowSum = Double(item.position[1])
        }
        return rows.flatMap { row in
            row.sorted {
                $0.position[0] == $1.position[0]
                    ? ($0.name.localizedStandardCompare($1.name) == .orderedSame
                        ? $0.name.utf8.lexicographicallyPrecedes($1.name.utf8)
                        : $0.name.localizedStandardCompare($1.name) == .orderedAscending)
                    : $0.position[0] < $1.position[0]
            }
        }
    }
}

struct PlannedFinderMove: Equatable, Sendable {
    let name: String
    let originalPosition: [Int]
    let targetPosition: [Int]
    let typeGroupLabel: String?

    init(
        name: String,
        originalPosition: [Int],
        targetPosition: [Int],
        typeGroupLabel: String? = nil
    ) {
        self.name = name
        self.originalPosition = originalPosition
        self.targetPosition = targetPosition
        self.typeGroupLabel = typeGroupLabel
    }
}

struct ZoneFileArrangement: Equatable, Sendable {
    let zone: FileZoneGeometry
    let columns: Int
    let rows: Int
    let horizontalGap: Int
    let verticalGap: Int
    let moves: [PlannedFinderMove]
}

enum ResizeMatrixOutcome: Equatable, Sendable {
    case planned, safelyBlocked, failed
}

struct FileArrangementPreview: Equatable, Sendable {
    let zonePlans: [ZoneFileArrangement]
    let warnings: [String]
    let typeGroupingEnabled: Bool
    var iconMetrics: FinderIconMetrics? = nil

    var moves: [PlannedFinderMove] { zonePlans.flatMap(\.moves) }

    func resizeMatrixOutcome(expectedCount: Int, permitsBlocked: Bool) -> ResizeMatrixOutcome {
        guard expectedCount > 0 else { return .failed }
        if warnings.isEmpty && moves.count == expectedCount { return .planned }
        if permitsBlocked && !warnings.isEmpty && moves.isEmpty { return .safelyBlocked }
        return .failed
    }

    var report: String {
        var sections = [
            "ARRANGEMENT PREVIEW",
            "Planned items: \(moves.count)",
            "Order: \(typeGroupingEnabled ? "Grouped by type (first-seen group order)" : "Current spatial order")",
        ]
        for plan in zonePlans {
            let rows = plan.moves.map {
                let group = $0.typeGroupLabel.map { "[\($0)] " } ?? ""
                let before = FinderDesktopEntry(name: $0.name, position: $0.originalPosition).positionDescription
                let after = FinderDesktopEntry(name: $0.name, position: $0.targetPosition).positionDescription
                return "  • \(group)\($0.name): \(before) → \(after)"
            }.joined(separator: "\n")
            sections.append(
                "\(plan.zone.id) — \(plan.columns) × \(plan.rows), equal visual gaps H \(plan.horizontalGap) pt / V \(plan.verticalGap) pt\n"
                    + (rows.isEmpty ? "  (empty)" : rows)
            )
        }
        if !warnings.isEmpty {
            sections.append("WARNINGS\n" + warnings.map { "  • \($0)" }.joined(separator: "\n"))
        }
        return sections.joined(separator: "\n\n")
    }
}

/// Spatial index for fixed-size, axis-aligned icon estimates. Only the
/// containing cell and its eight neighbours can intersect the footprint.
struct FinderFootprintIndex {
    private struct Cell: Hashable {
        let x: Int
        let y: Int
    }
    private let metrics: FinderIconMetrics
    private var cells: [Cell: [[Int]]] = [:]
    private var invalid = false

    init(metrics: FinderIconMetrics, positions: [[Int]] = []) {
        self.metrics = metrics
        for position in positions { insert(position) }
    }

    private func cell(for position: [Int]) -> Cell? {
        guard metrics.isValid, position.count == 2,
              position.allSatisfy({ Int32(exactly: $0) != nil }) else { return nil }
        return Cell(x: Int(floor(Double(position[0]) / Double(metrics.width))),
                    y: Int(floor(Double(position[1]) / Double(metrics.height))))
    }

    mutating func insert(_ position: [Int]) {
        guard let cell = cell(for: position) else { invalid = true; return }
        cells[cell, default: []].append(position)
    }

    func overlaps(_ position: [Int]) -> Bool {
        guard !invalid, let center = cell(for: position) else { return true }
        for y in (center.y - 1)...(center.y + 1) {
            for x in (center.x - 1)...(center.x + 1) {
                if cells[Cell(x: x, y: y)]?.contains(where: {
                    FileArrangementPlanner.positionsOverlap($0, position, metrics: metrics)
                }) == true { return true }
            }
        }
        return false
    }
}

enum FileArrangementPlanner {
    static let visualFootprintWidth: CGFloat = 80
    static let visualFootprintHeight: CGFloat = 80
    static let finderAnchorFromVisualTop: CGFloat = 25
    static let minimumVisualGap: CGFloat = 12

    static func positionsOverlap(_ a: [Int], _ b: [Int], metrics: FinderIconMetrics = .baseline) -> Bool {
        guard a.count == 2, b.count == 2, metrics.isValid else { return true }
        return abs(Double(a[0]) - Double(b[0])) < Double(metrics.width) &&
            abs(Double(a[1]) - Double(b[1])) < Double(metrics.height)
    }

    static func plan(
        _ snapshot: FileMembershipSnapshot,
        groupByType: Bool = false
    ) -> FileArrangementPreview {
        var plans: [ZoneFileArrangement] = []
        var warnings: [String] = []
        let metrics = snapshot.iconMetrics ?? .baseline
        guard metrics.supportsCoordinateWrites else {
            return FileArrangementPreview(zonePlans: [],
                warnings: ["Finder requires Sort By None and labels below icons for verified arrangement."],
                typeGroupingEnabled: groupByType, iconMetrics: snapshot.iconMetrics)
        }
        let visualFootprintWidth = metrics.width
        let visualFootprintHeight = metrics.height
        let finderAnchorFromVisualTop = metrics.anchor
        if !snapshot.failures.isEmpty {
            warnings.append("Finder position failures must be resolved before Apply.")
        }
        guard snapshot.isComplete else {
            return FileArrangementPreview(zonePlans: [], warnings: ["Malformed or duplicate desktop entries."], typeGroupingEnabled: groupByType)
        }
        for (index, membership) in snapshot.memberships.enumerated() {
            let rect = membership.zone.rect
            // A collapsed cover conceals the icon area. Never rearrange
            // members behind it, including via saved groups or resize reflow.
            if membership.zone.isCollapsed && !membership.items.isEmpty {
                warnings.append("Expand the populated zone before arranging: \(membership.zone.id)")
                continue
            }
            if !membership.items.isEmpty && snapshot.memberships.enumerated().contains(where: { otherIndex, other in
                otherIndex != index && rect.intersects(other.zone.rect)
            }) {
                warnings.append("Populated zone overlaps another zone: \(membership.zone.id)")
                continue
            }
            guard rect.minX.isFinite, rect.minY.isFinite, rect.width.isFinite, rect.height.isFinite,
                  rect.width > 0, rect.height > 0, rect.width <= 100_000, rect.height <= 100_000,
                  abs(rect.minX) <= 1_000_000, abs(rect.minY) <= 1_000_000 else {
                warnings.append("Invalid zone geometry: \(membership.zone.id)")
                continue
            }
            guard membership.items.allSatisfy(\.isDirectDesktopItem) else {
                warnings.append("Zone contains a virtual or unverified Finder item: \(membership.zone.id)")
                continue
            }
            let orderedItems = groupByType
                ? FileTypeGrouping.groupPreservingFirstOccurrence(membership.items)
                : membership.items
            let count = orderedItems.count
            let maximumColumns = max(
                0,
                Int(floor(
                    (rect.width - minimumVisualGap)
                        / (visualFootprintWidth + minimumVisualGap)
                ))
            )
            let maximumRows = max(
                0,
                Int(floor(
                    (rect.height - minimumVisualGap)
                        / (visualFootprintHeight + minimumVisualGap)
                ))
            )
            guard count == 0 || (
                maximumColumns > 0
                    && maximumRows > 0
                    && count <= maximumColumns * maximumRows
            ) else {
                warnings.append(
                    "\(membership.zone.id) has \(count) items; safe capacity is \(maximumColumns * maximumRows)."
                )
                let reportColumns = max(maximumColumns, 1)
                let reportRows = max(maximumRows, 1)
                plans.append(ZoneFileArrangement(
                    zone: membership.zone,
                    columns: reportColumns,
                    rows: reportRows,
                    horizontalGap: 0,
                    verticalGap: 0,
                    moves: []
                ))
                continue
            }
            let dimensions = gridDimensions(
                itemCount: count,
                maximumColumns: maximumColumns,
                maximumRows: maximumRows,
                aspectRatio: rect.width / max(rect.height, 1)
            )
            let columns = dimensions.columns
            let rows = dimensions.rows
            guard columns > 0 else { warnings.append("No valid grid for \(membership.zone.id)"); continue }
            let horizontalGap = (
                rect.width - CGFloat(columns) * visualFootprintWidth
            ) / CGFloat(columns + 1)
            let verticalGap = rows == 0 ? 0 : (
                rect.height - CGFloat(rows) * visualFootprintHeight
            ) / CGFloat(rows + 1)
            let moves = orderedItems.enumerated().map { index, item in
                let row = index / columns
                let column = index % columns
                let itemsInRow = min(columns, count - row * columns)
                let rowGap = (
                    rect.width - CGFloat(itemsInRow) * visualFootprintWidth
                ) / CGFloat(itemsInRow + 1)
                let targetX = rect.minX
                    + rowGap
                    + visualFootprintWidth / 2
                    + CGFloat(column) * (visualFootprintWidth + rowGap)
                let targetY = rect.minY
                    + verticalGap
                    + finderAnchorFromVisualTop
                    + CGFloat(row) * (visualFootprintHeight + verticalGap)
                return PlannedFinderMove(
                    name: item.name,
                    originalPosition: item.position,
                    targetPosition: [
                        Int(targetX.rounded()),
                        Int(targetY.rounded()),
                    ],
                    typeGroupLabel: groupByType ? item.typeGroupLabel : nil
                )
            }
            plans.append(ZoneFileArrangement(
                zone: membership.zone,
                columns: columns,
                rows: rows,
                horizontalGap: Int(horizontalGap.rounded()),
                verticalGap: Int(verticalGap.rounded()),
                moves: moves
            ))
        }
        let moves = plans.flatMap(\.moves)
        let outsideIndex = FinderFootprintIndex(metrics: metrics, positions: snapshot.outsideItems.map(\.position))
        var targetIndex = FinderFootprintIndex(metrics: metrics)
        var conflictingTargets = Set<String>()
        for move in moves.reversed() {
            if targetIndex.overlaps(move.targetPosition) { conflictingTargets.insert(move.name) }
            targetIndex.insert(move.targetPosition)
        }
        for move in moves {
            if outsideIndex.overlaps(move.targetPosition) {
                warnings.append("Target is near an unrelated icon: \(move.name)")
            }
            // Match the executor's reversibility guard at preview time,
            // rather than offering a plan that cannot pass initial preflight.
            if move.originalPosition != move.targetPosition, outsideIndex.overlaps(move.originalPosition) {
                warnings.append("Original position is near an unrelated icon: \(move.name)")
            }
            if conflictingTargets.contains(move.name) {
                warnings.append("Planned icon footprints overlap: \(move.name)")
            }
        }
        // Warnings must never leave a partially executable plan, even if a caller
        // accidentally ignores them. Keep grid metadata for diagnostics.
        if !warnings.isEmpty {
            plans = plans.map { ZoneFileArrangement(zone: $0.zone, columns: $0.columns, rows: $0.rows,
                horizontalGap: $0.horizontalGap, verticalGap: $0.verticalGap, moves: []) }
        }
        return FileArrangementPreview(
            zonePlans: plans,
            warnings: warnings,
            typeGroupingEnabled: groupByType, iconMetrics: snapshot.iconMetrics
        )
    }

    static func gridDimensions(
        itemCount: Int,
        maximumColumns: Int,
        maximumRows: Int,
        aspectRatio: CGFloat
    ) -> (columns: Int, rows: Int) {
        guard itemCount > 0 else { return (1, 0) }
        guard maximumColumns > 0, maximumRows > 0 else { return (0, 0) }
        guard aspectRatio.isFinite, itemCount <= 1_000_000, maximumColumns <= 100_000, maximumRows <= 100_000 else { return (0, 0) }
        let safeAspect = max(aspectRatio, 0.01)
        let candidates = (1...min(itemCount, maximumColumns)).compactMap { columns -> (Int, Int)? in
            let rows = Int(ceil(Double(itemCount) / Double(columns)))
            return rows <= maximumRows ? (columns, rows) : nil
        }
        return candidates.min { lhs, rhs in
            let lhsShape = CGFloat(lhs.0) / CGFloat(lhs.1)
            let rhsShape = CGFloat(rhs.0) / CGFloat(rhs.1)
            let lhsEmpty = CGFloat(lhs.0 * lhs.1 - itemCount) / CGFloat(itemCount)
            let rhsEmpty = CGFloat(rhs.0 * rhs.1 - itemCount) / CGFloat(itemCount)
            let lhsScore = abs(log(lhsShape / safeAspect)) + lhsEmpty * 0.35
            let rhsScore = abs(log(rhsShape / safeAspect)) + rhsEmpty * 0.35
            return lhsScore == rhsScore ? lhs.0 < rhs.0 : lhsScore < rhsScore
        } ?? (0, 0)
    }
}
