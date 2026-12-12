import Foundation
import CoreGraphics
import Darwin
import Dispatch

/// A filesystem identity survives renames on the same volume. The creation
/// date reduces the risk of treating a newly created file with a reused inode
/// as an old member. Only real files resolvable in the user's Desktop folder
/// are supported; virtual Finder items and ambiguous identities fail closed.
struct DesktopFileIdentity: Codable, Hashable, Sendable {
    let volume: String
    let inode: UInt64
    let created: Date

    var isValid: Bool {
        !volume.isEmpty && volume.utf8.count <= 256 && inode > 0 &&
            created.timeIntervalSinceReferenceDate.isFinite
    }
}

struct PersistentZoneMember: Codable, Hashable, Sendable {
    let identity: DesktopFileIdentity
    let zoneID: String
}

struct PersistentZoneDocument: Codable, Equatable, Sendable {
    let version: Int
    let members: [PersistentZoneMember]
}

enum PersistentMembershipError: LocalizedError {
    case unavailable(String)
    case invalidDocument
    case conflict([String])

    var errorDescription: String? {
        switch self {
        case .unavailable(let name): return "Cannot safely identify Desktop item: \(name)"
        case .invalidDocument: return "The saved group membership is invalid."
        case .conflict(let issues): return issues.joined(separator: "; ")
        }
    }
}

/// The exact group-file endpoints associated with a coordinate transaction.
struct PersistentGroupTransition: Codable, Equatable, Sendable {
    let before: Data?
    let after: Data?

    var reversed: Self { Self(before: after, after: before) }

    func isValid(for identities: Set<DesktopFileIdentity>) -> Bool {
        guard before != after else { return false }
        do {
            let old = try before.map(PersistentMembershipStore.decodeDocument) ?? PersistentZoneDocument(version: 1, members: [])
            let new = try after.map(PersistentMembershipStore.decodeDocument) ?? PersistentZoneDocument(version: 1, members: [])
            let oldMembers = Dictionary(uniqueKeysWithValues: old.members.map { ($0.identity, $0.zoneID) })
            let newMembers = Dictionary(uniqueKeysWithValues: new.members.map { ($0.identity, $0.zoneID) })
            let changed = Set(oldMembers.keys).union(newMembers.keys).filter { oldMembers[$0] != newMembers[$0] }
            return !changed.isEmpty && Set(changed).isSubset(of: identities)
        } catch { return false }
    }

    func accepts(_ value: Data?) -> Bool { value == before || value == after }
}

/// Coordinates are in the same logical top-left desktop space as Finder.
struct NativeDragEvidence: Sendable {
    let sourceName: String
    let start: CGPoint
    let end: CGPoint
    let accessibilityTitle: String?

    init(sourceName: String, start: CGPoint, end: CGPoint, accessibilityTitle: String? = nil) {
        self.sourceName = sourceName
        self.start = start
        self.end = end
        self.accessibilityTitle = accessibilityTitle
    }

    static func matchSource(at point: CGPoint, in snapshot: FileMembershipSnapshot,
                            selectedNames: Set<String>, accessibilityTitle: String? = nil) -> String? {
        guard snapshot.isComplete, let metrics = snapshot.iconMetrics,
              metrics.supportsCoordinateWrites, point.x.isFinite, point.y.isFinite,
              !selectedNames.isEmpty,
              selectedNames.isSubset(of: Set(snapshot.allItems.map(\.name))),
              snapshot.selectedNames.map({ $0 == selectedNames }) ?? true else { return nil }
        // Image geometry alone is sufficient only for one unambiguous icon.
        // A label hit additionally requires the exact Finder AX title, live
        // selection, direct Desktop provenance and a plausible footprint.
        let half = CGFloat(metrics.iconSize) / 2 + 4
        let matches = snapshot.allItems.filter { item in
            item.hasValidPosition &&
            abs(point.x - CGFloat(item.position[0])) <= half &&
            abs(point.y - CGFloat(item.position[1])) <= half
        }
        guard matches.count <= 1 else { return nil }
        let named = accessibilityTitle.flatMap { title in
            snapshot.allItems.first(where: { $0.name == title })
        }
        // A supplied AX title is positive evidence only if it resolves to
        // an exact current Finder name. Do not silently downgrade an
        // unresolved title to coordinate-only evidence (for example after
        // a rename or when Finder exposes a shortened display name).
        if accessibilityTitle != nil && named == nil { return nil }
        if let item = matches.first {
            guard item.isDirectDesktopItem, selectedNames.contains(item.name),
                  named.map({ $0.name == item.name }) ?? true else { return nil }
            return item.name
        }
        guard let named, named.isDirectDesktopItem, selectedNames.contains(named.name),
              metrics.estimatedFootprint(at: named.position)?.contains(point) == true else { return nil }
        return named.name
    }

    func matches(before: FileMembershipSnapshot, after: FileMembershipSnapshot,
                 selectedNames: Set<String>) -> Bool {
        guard Self.matchSource(at: start, in: before, selectedNames: selectedNames,
            accessibilityTitle: accessibilityTitle) == sourceName,
              before.iconMetrics == after.iconMetrics, after.isComplete,
              let metrics = before.iconMetrics,
              let original = before.allItems.first(where: { $0.name == sourceName }),
              let moved = after.allItems.first(where: { $0.name == sourceName }),
              moved.isDirectDesktopItem, moved.position != original.position,
              end.x.isFinite, end.y.isFinite else { return false }
        let offsetX = end.x - start.x
        let offsetY = end.y - start.y
        let actualX = CGFloat(moved.position[0]) - CGFloat(original.position[0])
        let actualY = CGFloat(moved.position[1]) - CGFloat(original.position[1])
        // The Finder may adjust an endpoint. Reject an independent movement
        // or a drop elsewhere; allow only a bounded icon-size tolerance.
        let tolerance = max(12, CGFloat(metrics.iconSize) / 2)
        guard abs(offsetX - actualX) <= tolerance && abs(offsetY - actualY) <= tolerance else { return false }
        let old = Dictionary(uniqueKeysWithValues: before.allItems.map { ($0.name, $0) })
        let latest = Dictionary(uniqueKeysWithValues: after.allItems.map { ($0.name, $0) })
        guard Set(old.keys) == Set(latest.keys) else { return false }
        // Finder drags a selection together. A selected item moving in an
        // unrelated direction is not evidence that it participated in this drag.
        for item in after.allItems {
            guard let prior = old[item.name],
                  prior.isDirectDesktopItem == item.isDirectDesktopItem,
                  prior.finderURL == item.finderURL,
                  prior.isFolder == item.isFolder,
                  prior.nameExtension == item.nameExtension else { return false }
            if item.position == prior.position { continue }
            guard selectedNames.contains(item.name), item.isDirectDesktopItem,
                  abs(CGFloat(item.position[0]) - CGFloat(prior.position[0]) - actualX) <= tolerance,
                  abs(CGFloat(item.position[1]) - CGFloat(prior.position[1]) - actualY) <= tolerance else { return false }
        }
        return true
    }
}

/// Immutable evidence captured before a native Finder drag completes.
struct NativeDragBaseline {
    let finderPID: pid_t
    let zones: [Zone]
    let topology: LayoutTopology
    let snapshot: FileMembershipSnapshot
    let identities: [String: DesktopFileIdentity]
    let selectedNames: Set<String>
    let state: ManagedStateFile.EndpointSnapshot
}

@MainActor
final class PersistentMembershipStore {
    private let url: URL
    private let desktop: URL?
    private let fileManager: FileManager

    init(url: URL = LayoutStore.defaultStorageURL.deletingLastPathComponent()
            .appendingPathComponent("persistent-membership.json"),
         desktop: URL? = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first,
         fileManager: FileManager = .default) {
        self.url = url
        self.desktop = desktop
        self.fileManager = fileManager
    }

    var hasSavedGroups: Bool { ManagedStateFile.existsOrUncertain(url) }

    nonisolated static func isSafeName(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && !name.contains("/") &&
        name.rangeOfCharacter(from: .controlCharacters) == nil
    }

    /// A regular file with multiple hard links has one inode but can have
    /// multiple independent Finder icons. The persisted v1 identity cannot
    /// distinguish those names, even if only one appears in a scan.
    nonisolated static func supportsIdentity(mode: mode_t, links: UInt64) -> Bool {
        let kind = mode & mode_t(S_IFMT)
        if kind == mode_t(S_IFREG) { return links == 1 }
        return kind == mode_t(S_IFDIR) && links > 0
    }

    func identity(for name: String) throws -> DesktopFileIdentity {
        try Self.readIdentity(for: name, desktop: desktop, fileManager: fileManager)
    }

    private nonisolated static func readIdentity(for name: String, desktop: URL?,
                                                fileManager: FileManager) throws -> DesktopFileIdentity {
        guard let desktop, Self.isSafeName(name) else {
            throw PersistentMembershipError.unavailable(name)
        }
        let root = desktop.resolvingSymlinksInPath().standardizedFileURL
        let item = root.appendingPathComponent(name, isDirectory: false)
        var rootBefore = stat()
        var before = stat()
        guard lstat(root.path, &rootBefore) == 0,
              (rootBefore.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR),
              lstat(item.path, &before) == 0, before.st_dev == rootBefore.st_dev,
              Self.supportsIdentity(mode: before.st_mode, links: UInt64(before.st_nlink)),
              let attrs = try? fileManager.attributesOfItem(atPath: item.path),
              let volume = try? root.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString,
              !volume.isEmpty,
              let inode = attrs[.systemFileNumber] as? NSNumber,
              inode.uint64Value == UInt64(before.st_ino),
              let created = attrs[.creationDate] as? Date,
              created.timeIntervalSinceReferenceDate.isFinite else {
            throw PersistentMembershipError.unavailable(name)
        }
        // Never follow a symlink or accept an item replaced while reading
        // metadata. Retain the v1 volume/inode/Foundation creation-date format.
        var after = stat()
        var rootAfter = stat()
        guard lstat(item.path, &after) == 0, lstat(root.path, &rootAfter) == 0,
              rootBefore.st_dev == rootAfter.st_dev, rootBefore.st_ino == rootAfter.st_ino,
              rootBefore.st_birthtimespec.tv_sec == rootAfter.st_birthtimespec.tv_sec,
              rootBefore.st_birthtimespec.tv_nsec == rootAfter.st_birthtimespec.tv_nsec,
              (rootAfter.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR),
              desktop.resolvingSymlinksInPath().standardizedFileURL == root,
              before.st_dev == after.st_dev, before.st_ino == after.st_ino,
              before.st_mode == after.st_mode,
              Self.supportsIdentity(mode: after.st_mode, links: UInt64(after.st_nlink)),
              (before.st_mode & mode_t(S_IFMT) != mode_t(S_IFREG) || before.st_nlink == after.st_nlink),
              before.st_birthtimespec.tv_sec == after.st_birthtimespec.tv_sec,
              before.st_birthtimespec.tv_nsec == after.st_birthtimespec.tv_nsec else {
            throw PersistentMembershipError.unavailable(name)
        }
        let result = DesktopFileIdentity(volume: volume, inode: inode.uint64Value, created: created)
        guard result.isValid else { throw PersistentMembershipError.unavailable(name) }
        return result
    }

    private nonisolated static let identityQueue = DispatchQueue(label: "com.steven.DesktopZones.identity", qos: .userInitiated)

    nonisolated static func readDropIdentities(urls: [URL], origin: DesktopDropOrigin) async throws -> [String: DesktopFileIdentity] {
        try Task.checkCancellation()
        let identities: [String: DesktopFileIdentity] = try await withCheckedThrowingContinuation { continuation in
            identityQueue.async {
                continuation.resume(with: Result {
                    try origin.verify()
                    guard let names = DesktopItemURLPolicy.dropNames(urls, desktop: origin.requested) else {
                        throw PersistentMembershipError.conflict(["Only items already directly on the Desktop can be assigned."])
                    }
                    let manager = FileManager.default
                    let result = try Self.identities(names: names) {
                        try Self.readIdentity(for: $0, desktop: origin.requested, fileManager: manager)
                    }
                    guard DesktopItemURLPolicy.dropNames(urls, desktop: origin.requested) == names else {
                        throw PersistentMembershipError.conflict(["The drop source path changed during verification."])
                    }
                    try origin.verify()
                    return result
                })
            }
        }
        try Task.checkCancellation()
        return identities
    }

    nonisolated static func readLiveIdentities(names: [String], strict: Bool = true) async throws -> [String: DesktopFileIdentity] {
        return try await readIdentities(names: names,
            desktop: FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first,
            strict: strict)
    }

    private nonisolated static func readIdentities(names: [String], desktop: URL?,
        strict: Bool) async throws -> [String: DesktopFileIdentity] {
        guard names.count <= 4096, FileMembershipSnapshot.unambiguousNames(names),
              !strict || names.allSatisfy(Self.isSafeName) else { throw PersistentMembershipError.invalidDocument }
        try Task.checkCancellation()
        let identities: [String: DesktopFileIdentity] = try await withCheckedThrowingContinuation { continuation in
            identityQueue.async {
                continuation.resume(with: Result {
                    let manager = FileManager()
                    return try Self.readIdentityBatch(names: names, desktop: desktop, strict: strict) { name, root in
                        try Self.readIdentity(for: name, desktop: root, fileManager: manager)
                    }
                })
            }
        }
        try Task.checkCancellation()
        return identities
    }

    /// Bind an entire batch to a single resolved Desktop and directory
    /// revision. A best-effort item lookup may omit an unavailable file,
    /// but must never omit a root change or return mixed-root identities.
    nonisolated static func readIdentityBatch(names: [String], desktop: URL?, strict: Bool,
        identify: (String, URL) throws -> DesktopFileIdentity) throws -> [String: DesktopFileIdentity] {
        guard names.count <= 4096, FileMembershipSnapshot.unambiguousNames(names),
              !strict || names.allSatisfy(Self.isSafeName) else { throw PersistentMembershipError.invalidDocument }
        guard !names.isEmpty else { return [:] }
        guard let desktop else {
            if strict { throw PersistentMembershipError.unavailable(names[0]) }
            return [:]
        }
        let origin = try DesktopDropOrigin.capture(desktop)
        var result: [String: DesktopFileIdentity] = [:]
        var seen = Set<DesktopFileIdentity>()
        for name in names {
            try origin.verify()
            do {
                guard Self.isSafeName(name) else { throw PersistentMembershipError.unavailable(name) }
                let identity = try identify(name, origin.resolved)
                guard identity.isValid, seen.insert(identity).inserted else {
                    throw PersistentMembershipError.invalidDocument
                }
                result[name] = identity
            } catch PersistentMembershipError.unavailable where !strict {
                // A missing item is distinct from a changed directory.
            }
            try origin.verify()
        }
        return result
    }

    nonisolated static func identities(names: [String], identify: (String) throws -> DesktopFileIdentity) throws -> [String: DesktopFileIdentity] {
        guard FileMembershipSnapshot.unambiguousNames(names), names.allSatisfy(Self.isSafeName) else {
            throw PersistentMembershipError.invalidDocument
        }
        var result: [String: DesktopFileIdentity] = [:]
        var seen = Set<DesktopFileIdentity>()
        for name in names {
            let identity = try identify(name)
            guard identity.isValid, seen.insert(identity).inserted else {
                throw PersistentMembershipError.conflict(["Invalid or ambiguous file identity: \(name)"])
            }
            result[name] = identity
        }
        return result
    }

    nonisolated static func verify(_ expected: [String: DesktopFileIdentity], identify: (String) throws -> DesktopFileIdentity) throws {
        let names = Array(expected.keys)
        guard FileMembershipSnapshot.unambiguousNames(names), names.allSatisfy(Self.isSafeName),
              expected.values.allSatisfy(\.isValid), Set(expected.values).count == expected.count else {
            throw PersistentMembershipError.invalidDocument
        }
        for (name, identity) in expected {
            guard try identify(name) == identity else {
                throw PersistentMembershipError.conflict(["File changed since preview: \(name)"])
            }
        }
    }

    /// A preview expanded from an accepted explicit drop may include other
    /// target members, but must retain every original drop identity.
    static func requireIncludedIdentities(_ required: [String: DesktopFileIdentity],
                                          in expanded: [String: DesktopFileIdentity]) throws {
        guard required.allSatisfy({ expanded[$0.key] == $0.value }) else {
            throw PersistentMembershipError.conflict(["An accepted Desktop drop identity changed during planning."])
        }
    }

    typealias Baseline = ManagedStateFile.EndpointSnapshot

    private nonisolated static func capture(at destination: URL) throws -> Baseline {
        let baseline = try ManagedStateFile.captureEndpoint(at: destination)
        if let bytes = baseline.bytes { _ = try decodeDocument(bytes) }
        return baseline
    }

    func captureBaseline() throws -> Baseline {
        try StateIOObservation.measure("membership state capture") { try Self.capture(at: url) }
    }

    func captureBaselineAsync() async throws -> Baseline {
        try Task.checkCancellation()
        let destination = url
        let baseline: Baseline = try await withCheckedThrowingContinuation { continuation in
            Self.stateQueue.async {
                continuation.resume(with: Result { try Self.capture(at: destination) })
            }
        }
        try Task.checkCancellation()
        return baseline
    }

    func requireBaseline(_ expected: Baseline) throws {
        do { try expected.requireCurrent(at: url) }
        catch {
            throw PersistentMembershipError.conflict(["Saved groups changed while planning the operation."])
        }
    }

    /// Resolve explicit memberships by identity, not the current visual zone.
    /// Ambiguous hard-linked aliases must not make an automatic rule act.
    static func savedAssignments(document: PersistentZoneDocument, identities: [String: DesktopFileIdentity]) throws -> [String: String] {
        guard valid(document), Set(identities.values).count == identities.count else {
            throw PersistentMembershipError.invalidDocument
        }
        let byIdentity = Dictionary(uniqueKeysWithValues: document.members.map { ($0.identity, $0.zoneID) })
        return identities.reduce(into: [:]) { result, pair in
            if let zone = byIdentity[pair.value] { result[pair.key] = zone }
        }
    }

    /// Capture all identifiable visible objects, including outside icons
    /// whose identity controls removal of a prior visible-zone assignment.
    func captureIdentities(_ snapshot: FileMembershipSnapshot) async throws -> [String: DesktopFileIdentity] {
        guard snapshot.isComplete else { throw PersistentMembershipError.invalidDocument }
        let required = Set(snapshot.memberships.filter { !$0.zone.isCollapsed }.flatMap(\.items).map(\.name))
        let identities = try await Self.readIdentities(
            names: snapshot.allItems.filter(\.isDirectDesktopItem).map(\.name),
            desktop: desktop, strict: false)
        guard required.isSubset(of: Set(identities.keys)) else {
            throw PersistentMembershipError.conflict(["An expanded group contains an unidentifiable Desktop item."])
        }
        return identities
    }

    func capture(_ snapshot: FileMembershipSnapshot, expectedBaseline: Baseline,
                 expectedIdentities: [String: DesktopFileIdentity]? = nil,
                 readCurrent: @escaping @MainActor () async throws -> FileMembershipSnapshot,
                 validateContext: () throws -> Void = {}) async throws -> Int {
        try requireBaseline(expectedBaseline)
        let previous = try expectedBaseline.bytes.map(Self.decodeDocument) ?? PersistentZoneDocument(version: 1, members: [])
        let captured = try await captureIdentities(snapshot)
        if let expectedIdentities, captured != expectedIdentities {
            throw PersistentMembershipError.conflict(["Desktop identities changed after group capture preview."])
        }
        let document = try Self.mergeVisible(previous: previous, snapshot: snapshot) { name in
            guard let identity = captured[name] else { throw PersistentMembershipError.unavailable(name) }
            return identity
        }
        let revalidate: @MainActor () async throws -> Void = {
            try Self.requireCurrentGeometry(snapshot, observed: try await readCurrent())
            guard try await self.captureIdentities(snapshot) == captured else {
                throw PersistentMembershipError.conflict(["Desktop identities changed during group capture."])
            }
        }
        if expectedBaseline.bytes != nil, Set(previous.members) == Set(document.members) {
            try await revalidate()
            try validateContext()
            try requireBaseline(expectedBaseline)
            return document.members.count
        }
        try await write(document, replacing: expectedBaseline, backup: true,
            revalidate: revalidate, validateContext: validateContext)
        return document.members.count
    }

    /// Prepare a journalable, identity-scoped update before any coordinate
    /// writes. The executor owns applying it, Undo and interrupted recovery.
    func prepareExplicit(_ identities: [String: DesktopFileIdentity], targetID: String,
                         expectedBaseline: Baseline) async throws -> PersistentGroupTransition? {
        try requireBaseline(expectedBaseline)
        let verified = try await Self.readIdentities(names: Array(identities.keys),
            desktop: desktop, strict: true)
        guard verified == identities else {
            throw PersistentMembershipError.conflict(["Desktop identity changed after drop confirmation."])
        }
        try requireBaseline(expectedBaseline)
        let previous = try expectedBaseline.bytes.map(Self.decodeDocument) ?? PersistentZoneDocument(version: 1, members: [])
        let document = try Self.mergeExplicit(previous: previous, identities: Array(identities.values), targetID: targetID)
        guard Set(document.members) != Set(previous.members) else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return PersistentGroupTransition(before: expectedBaseline.bytes, after: try encoder.encode(document))
    }

    func requireTransitionSource(_ transition: PersistentGroupTransition) throws {
        guard try stateBytes() == transition.before else {
            throw PersistentMembershipError.conflict(["Saved groups do not match the recorded transaction endpoint."])
        }
    }

    func requireTransitionEndpoint(_ transition: PersistentGroupTransition) throws {
        guard transition.accepts(try stateBytes()) else {
            throw PersistentMembershipError.conflict(["Saved groups differ from both recorded recovery endpoints."])
        }
    }

    struct PreparedTransition {
        let transition: PersistentGroupTransition
        let destination: URL
        let source: Data?
        let sourceVersion: ManagedStateFile.OwnedFileVersion?
        let replacement: ManagedStateFile.PreparedExclusive?

        func discard() {
            if let replacement { ManagedStateFile.discardPrepared(replacement) }
        }
    }

    /// Prepare bytes before the coordinate operation. The final publication
    /// stays synchronous with the executor's verified postflight.
    func prepareTransition(_ transition: PersistentGroupTransition,
                           allowAlreadyApplied: Bool = false) async throws -> PreparedTransition {
        guard transition.before != transition.after else { throw PersistentMembershipError.invalidDocument }
        if let before = transition.before { _ = try Self.decodeDocument(before) }
        if let after = transition.after { _ = try Self.decodeDocument(after) }
        let endpoint = try ManagedStateFile.captureEndpoint(at: url)
        let current = endpoint.bytes
        let version = endpoint.version
        if allowAlreadyApplied, current == transition.after {
            return PreparedTransition(transition: transition, destination: url.standardizedFileURL,
                source: current, sourceVersion: version, replacement: nil)
        }
        guard current == transition.before else {
            throw PersistentMembershipError.conflict(["Saved groups changed during the coordinate transaction."])
        }
        let replacement: ManagedStateFile.PreparedExclusive?
        if let after = transition.after {
            replacement = try await ManagedStateFile.prepareReplacementAsync(after, at: url, expected: current)
        } else { replacement = nil }
        let prepared = PreparedTransition(transition: transition, destination: url.standardizedFileURL,
            source: current, sourceVersion: version, replacement: replacement)
        do {
            try requirePreparedSource(prepared)
            return prepared
        } catch {
            prepared.discard()
            throw error
        }
    }

    func requirePreparedSource(_ prepared: PreparedTransition) throws {
        guard prepared.destination == url.standardizedFileURL else {
            throw PersistentMembershipError.invalidDocument
        }
        do {
            try ManagedStateFile.requireEndpointVersion(prepared.sourceVersion, at: url, bytes: prepared.source)
        } catch {
            throw PersistentMembershipError.conflict(["Saved groups changed after transaction preparation."])
        }
    }

    @discardableResult
    func commitTransition(_ prepared: PreparedTransition) throws -> ManagedStateFile.OwnedFileVersion? {
        let transition = prepared.transition
        guard prepared.destination == url.standardizedFileURL else {
            throw PersistentMembershipError.invalidDocument
        }
        let current = prepared.source
        if current == transition.after {
            try requirePreparedSource(prepared)
            return prepared.sourceVersion
        }
        try requirePreparedSource(prepared)
        guard current == transition.before else {
            throw PersistentMembershipError.conflict(["Saved groups changed during the coordinate transaction."])
        }
        if transition.after != nil {
            guard let replacement = prepared.replacement else { throw PersistentMembershipError.invalidDocument }
            try ManagedStateFile.publishReplacement(replacement, expected: current) {
                try self.requirePreparedSource(prepared)
            }
            return try ManagedStateFile.verifyExclusive(replacement)
        } else {
            guard let current else { throw PersistentMembershipError.invalidDocument }
            try RoutineBackupStore.archive(url, expected: current, prefix: "persistent-membership.restored-absence-",
                validateSource: { try self.requirePreparedSource(prepared) }) {
                    _ = try Self.decodeDocument($0)
                }
            guard !ManagedStateFile.existsOrUncertain(url) else {
                throw PersistentMembershipError.conflict(["Saved group absence could not be verified."])
            }
            return nil
        }
    }

    static func mergeExplicit(previous: PersistentZoneDocument, identities: [DesktopFileIdentity],
                              targetID: String) throws -> PersistentZoneDocument {
        guard valid(previous), !identities.isEmpty, Set(identities).count == identities.count,
              !targetID.isEmpty, targetID.count <= 256 else { throw PersistentMembershipError.invalidDocument }
        let selected = Set(identities)
        let document = PersistentZoneDocument(version: 1,
            members: previous.members.filter { !selected.contains($0.identity) } +
                identities.map { PersistentZoneMember(identity: $0, zoneID: targetID) })
        guard valid(document) else { throw PersistentMembershipError.invalidDocument }
        return document
    }

    func synchronizeDrag(_ baseline: NativeDragBaseline, evidence: NativeDragEvidence,
                         after: FileMembershipSnapshot,
                         readCurrent: @MainActor () async throws -> FileMembershipSnapshot,
                         validateContext: () throws -> Void = {}) async throws {
        guard evidence.matches(before: baseline.snapshot, after: after, selectedNames: baseline.selectedNames) else { return }
        try requireBaseline(baseline.state)
        let previous = try baseline.state.bytes.map(Self.decodeDocument) ?? PersistentZoneDocument(version: 1, members: [])
        let names = after.allItems.filter(\.isDirectDesktopItem).map(\.name)
        let actual = try await Self.readIdentities(names: names, desktop: desktop, strict: false)
        let document = try Self.mergeDragged(previous: previous, before: baseline.snapshot, after: after,
            zones: baseline.zones, identities: baseline.identities,
            selectedNames: baseline.selectedNames) { name in
                guard let identity = actual[name] else { throw PersistentMembershipError.unavailable(name) }
                return identity
            }
        guard Set(document.members) != Set(previous.members) else {
            try validateContext()
            try requireBaseline(baseline.state)
            return
        }
        try await write(document, replacing: baseline.state, backup: false, revalidate: {
            try Self.requireCurrentGeometry(after, observed: try await readCurrent())
            let verified = try await Self.readIdentities(names: names, desktop: self.desktop, strict: false)
            guard verified == baseline.identities else {
                throw PersistentMembershipError.conflict(["Desktop identity changed before group publication."])
            }
        }, validateContext: validateContext)
    }

    /// Only actual coordinate changes can update membership; an aborted drag
    /// and unrelated icons never rewrite their saved assignments.
    static func mergeDragged(previous: PersistentZoneDocument, before: FileMembershipSnapshot,
                             after: FileMembershipSnapshot, zones: [Zone],
                             identities: [String: DesktopFileIdentity], selectedNames: Set<String>,
                             identify: (String) throws -> DesktopFileIdentity) throws -> PersistentZoneDocument {
        guard valid(previous), before.isComplete, after.isComplete, LayoutValidation.valid(zones),
              OrganizationRules.snapshotMatchesZones(before, zones: zones),
              OrganizationRules.snapshotMatchesZones(after, zones: zones),
              Set(identities.values).count == identities.count else {
            throw PersistentMembershipError.invalidDocument
        }
        let old = Dictionary(uniqueKeysWithValues: before.allItems.map { ($0.name, $0) })
        let latest = Dictionary(uniqueKeysWithValues: after.allItems.map { ($0.name, $0) })
        // A drop onto a folder, a copy, rename or concurrent directory change
        // is not a pure desktop repositioning. Do not infer group assignments.
        guard before.iconMetrics == after.iconMetrics,
              Set(old.keys) == Set(latest.keys), Set(identities.keys).isSubset(of: Set(old.keys)),
              !selectedNames.isEmpty, selectedNames.isSubset(of: Set(identities.keys)) else { return previous }
        let changed = after.allItems.filter { old[$0.name]?.position != $0.position }
        guard !changed.isEmpty, Set(changed.map(\.name)).isSubset(of: selectedNames) else { return previous }
        var members = Dictionary(uniqueKeysWithValues: previous.members.map { ($0.identity, $0.zoneID) })
        // Check the identity of every resolvable item, not just changed names:
        // same-name replacement and hard-link ambiguity must fail closed.
        for item in after.allItems {
            guard old[item.name]?.isDirectDesktopItem == item.isDirectDesktopItem,
                  old[item.name]?.finderURL == item.finderURL,
                  old[item.name]?.isFolder == item.isFolder,
                  old[item.name]?.nameExtension == item.nameExtension else { return previous }
            let actual = item.isDirectDesktopItem ? (try? identify(item.name)) : nil
            guard actual == identities[item.name] else {
                throw PersistentMembershipError.conflict(["Desktop identity changed: \(item.name)"])
            }
        }
        for item in changed {
            guard item.isDirectDesktopItem, let identity = identities[item.name] else { return previous }
            let point = CGPoint(x: item.position[0], y: item.position[1])
            let targets = zones.filter { FileZoneGeometry(zone: $0).rect.contains(point) }
            guard targets.count <= 1, targets.first?.collapsed != true else { return previous }
            if let target = targets.first {
                members[identity] = target.id
            } else {
                // A genuinely moved icon is now outside all visible zones.
                // Preserve an assignment belonging to a disconnected display.
                if let assigned = members[identity], zones.contains(where: { $0.id == assigned }) {
                    members.removeValue(forKey: identity)
                }
            }
        }
        let document = PersistentZoneDocument(version: 1, members: members.map {
            PersistentZoneMember(identity: $0.key, zoneID: $0.value)
        })
        guard valid(document) else { throw PersistentMembershipError.invalidDocument }
        return document
    }

    static func requireCurrentGeometry(_ expected: FileMembershipSnapshot, observed: FileMembershipSnapshot) throws {
        guard expected.supportsGeometryCapture, observed.supportsGeometryCapture, expected == observed else {
            throw PersistentMembershipError.conflict(["Desktop contents or Finder geometry changed before group publication."])
        }
    }

    func synchronizeVisible(_ snapshot: FileMembershipSnapshot,
                            readCurrent: @MainActor () async throws -> FileMembershipSnapshot) async throws {
        let baseline = try await captureBaselineAsync()
        let previous = try baseline.bytes.map(Self.decodeDocument) ?? PersistentZoneDocument(version: 1, members: [])
        let captured = try await captureIdentities(snapshot)
        let document = try Self.mergeVisible(previous: previous, snapshot: snapshot) { name in
            guard let identity = captured[name] else { throw PersistentMembershipError.unavailable(name) }
            return identity
        }
        guard Set(document.members) != Set(previous.members) else {
            try Self.requireCurrentGeometry(snapshot, observed: try await readCurrent())
            try requireBaseline(baseline)
            return
        }
        try await write(document, replacing: baseline, backup: false, revalidate: {
            try Self.requireCurrentGeometry(snapshot, observed: try await readCurrent())
            guard try await self.captureIdentities(snapshot) == captured else {
                throw PersistentMembershipError.conflict(["Desktop identities changed during group synchronization."])
            }
        }, validateContext: {})
    }

    private func stateBytes() throws -> Data? {
        try StateIOObservation.measure("membership state read") { try ManagedStateFile.read(url) }
    }

    private nonisolated static let stateQueue = DispatchQueue(label: "com.steven.DesktopZones.membership-state", qos: .userInitiated)

    private func write(_ document: PersistentZoneDocument, replacing baseline: Baseline, backup: Bool,
                       revalidate: @MainActor () async throws -> Void,
                       validateContext: () throws -> Void) async throws {
        try Task.checkCancellation()
        try validateContext()
        let destination = url
        let prepared: ManagedStateFile.PreparedExclusive = try await withCheckedThrowingContinuation { continuation in
            Self.stateQueue.async {
                continuation.resume(with: Result {
                    guard Self.valid(document) else { throw PersistentMembershipError.invalidDocument }
                    try baseline.requireCurrent(at: destination)
                    let directory = destination.deletingLastPathComponent()
                    try FileManager().createDirectory(at: directory, withIntermediateDirectories: true)
                    if backup, let bytes = baseline.bytes {
                        try RoutineBackupStore.save(bytes, directory: directory,
                            prefix: "persistent-membership.previous-") { _ = try Self.decodeDocument($0) }
                    }
                    let encoder = JSONEncoder()
                    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                    return try ManagedStateFile.prepareExclusive(encoder.encode(document), at: destination)
                })
            }
        }
        defer { ManagedStateFile.discardPrepared(prepared) }
        try await revalidate()
        try Task.checkCancellation()
        try validateContext()
        try StateIOObservation.measure("membership publication") {
            try ManagedStateFile.publishReplacement(prepared, expected: baseline.bytes) {
                try self.requireBaseline(baseline)
            }
            try ManagedStateFile.verifyExclusive(prepared)
        }
    }

    static func mergeVisible(previous: PersistentZoneDocument, snapshot: FileMembershipSnapshot,
                             identify: (String) throws -> DesktopFileIdentity) throws -> PersistentZoneDocument {
        guard valid(previous), snapshot.isComplete else { throw PersistentMembershipError.invalidDocument }
        let all = snapshot.memberships.flatMap(\.items) + snapshot.outsideItems
        guard all.count == snapshot.finderItemCount, Set(all.map(\.name)).count == all.count,
              all.allSatisfy({ $0.position.count == 2 }) else { throw PersistentMembershipError.invalidDocument }
        let geometries = snapshot.memberships.map(\.zone)
        for (index, geometry) in geometries.enumerated() {
            guard !geometries.dropFirst(index + 1).contains(where: { $0.rect.intersects(geometry.rect) }) else {
                throw PersistentMembershipError.conflict(["Overlapping zones make automatic membership ambiguous."])
            }
        }
        var seen = Set<DesktopFileIdentity>()
        var removable = Set<DesktopFileIdentity>()
        var assignments: [PersistentZoneMember] = []
        for membership in snapshot.memberships {
            for item in membership.items {
                // A collapsed panel conceals its contents; its icons cannot
                // authorize a new assignment or removal from another group.
                if membership.zone.isCollapsed {
                    if item.isDirectDesktopItem, let identity = try? identify(item.name) {
                        guard seen.insert(identity).inserted else { throw PersistentMembershipError.invalidDocument }
                    }
                    continue
                }
                guard item.isDirectDesktopItem else { throw PersistentMembershipError.unavailable(item.name) }
                let identity = try identify(item.name)
                guard seen.insert(identity).inserted else { throw PersistentMembershipError.invalidDocument }
                removable.insert(identity)
                assignments.append(PersistentZoneMember(identity: identity, zoneID: membership.zone.id))
            }
        }
        // Virtual/unidentifiable outside entries are ignored, never rewritten.
        for item in snapshot.outsideItems {
            if item.isDirectDesktopItem, let identity = try? identify(item.name) {
                guard seen.insert(identity).inserted else { throw PersistentMembershipError.invalidDocument }
                removable.insert(identity)
            }
        }
        // A visible outside icon may belong to a collapsed or disconnected
        // saved group. Preserve that assignment unless the icon is explicitly
        // captured in an expanded zone.
        let visibleZoneIDs = Set(geometries.filter { !$0.isCollapsed }.map(\.id))
        let assignedIDs = Set(assignments.map(\.identity))
        let document = PersistentZoneDocument(version: 1,
            members: previous.members.filter { member in
                !assignedIDs.contains(member.identity) && (!removable.contains(member.identity) || !visibleZoneIDs.contains(member.zoneID))
            } + assignments)
        guard valid(document) else { throw PersistentMembershipError.invalidDocument }
        return document
    }

    func load() throws -> PersistentZoneDocument {
        guard let bytes = try stateBytes() else { throw PersistentMembershipError.invalidDocument }
        return try Self.decodeDocument(bytes)
    }

    nonisolated static func decodeDocument(_ bytes: Data) throws -> PersistentZoneDocument {
        let document = try JSONDecoder().decode(PersistentZoneDocument.self, from: bytes)
        guard Self.valid(document) else { throw PersistentMembershipError.invalidDocument }
        return document
    }

    nonisolated static func valid(_ document: PersistentZoneDocument) -> Bool {
        document.version == 1
            && Set(document.members.map(\.identity)).count == document.members.count
            && document.members.allSatisfy { !$0.zoneID.isEmpty && $0.zoneID.count <= 256 &&
                $0.identity.isValid }
    }

    static func makeDocument(snapshot: FileMembershipSnapshot,
                             identify: (String) throws -> DesktopFileIdentity) throws -> PersistentZoneDocument {
        guard snapshot.isComplete else { throw PersistentMembershipError.invalidDocument }
        let geometries = snapshot.memberships.map(\.zone)
        for (index, geometry) in geometries.enumerated() {
            guard !geometries.dropFirst(index + 1).contains(where: { $0.rect.intersects(geometry.rect) }) else {
                throw PersistentMembershipError.conflict(["Overlapping zones make group capture ambiguous."])
            }
        }
        var members: [PersistentZoneMember] = []
        for membership in snapshot.memberships {
            for item in membership.items {
                guard item.isDirectDesktopItem else { throw PersistentMembershipError.unavailable(item.name) }
                members.append(PersistentZoneMember(identity: try identify(item.name), zoneID: membership.zone.id))
            }
        }
        let document = PersistentZoneDocument(version: 1, members: members)
        guard valid(document) else { throw PersistentMembershipError.invalidDocument }
        return document
    }

    static func retarget(document: PersistentZoneDocument, observed: FileMembershipSnapshot,
                         zones: [Zone], identify: (String) throws -> DesktopFileIdentity) throws -> FileMembershipSnapshot {
        guard valid(document) else { throw PersistentMembershipError.invalidDocument }
        guard observed.isComplete, LayoutValidation.valid(zones) else { throw PersistentMembershipError.invalidDocument }
        let geometries = zones.map(FileZoneGeometry.init)
        guard Set(geometries.map(\.id)).count == geometries.count else {
            throw PersistentMembershipError.invalidDocument
        }
        // A saved group on a collapsed zone is not a request to move
        // hidden icons. Keep its membership intact and its current icons
        // as obstacles; expanded groups can still be restored independently.
        let zoneIDs = Set(geometries.filter { !$0.isCollapsed }.map(\.id))
        let assignments = Dictionary(uniqueKeysWithValues: document.members.map { ($0.identity, $0.zoneID) })
        let items = observed.memberships.flatMap(\.items) + observed.outsideItems
        var assigned: [String: [FinderDesktopEntry]] = [:]
        var outside: [FinderDesktopEntry] = []
        var seen: Set<DesktopFileIdentity> = []
        var issues: [String] = []
        for item in items {
            guard item.position.count == 2 else { throw PersistentMembershipError.invalidDocument }
            // Unidentifiable virtual items may remain outside; they cannot be
            // moved by a stored assignment.
            guard item.isDirectDesktopItem, let identity = try? identify(item.name) else { outside.append(item); continue }
            guard seen.insert(identity).inserted else {
                throw PersistentMembershipError.conflict(["Ambiguous file identity: \(item.name)"])
            }
            if let zoneID = assignments[identity] {
                guard zoneIDs.contains(zoneID) else {
                    outside.append(item)
                    continue
                }
                assigned[zoneID, default: []].append(item)
            } else {
                outside.append(item)
            }
        }
        let populated = geometries.filter { !(assigned[$0.id] ?? []).isEmpty }
        for (index, geometry) in populated.enumerated() {
            if populated.dropFirst(index + 1).contains(where: { $0.rect.intersects(geometry.rect) }) {
                issues.append("Populated zones overlap: \(geometry.id)")
            }
            // Do not lay out stored members over unrelated/unidentified icons.
            let clearance = (observed.iconMetrics ?? .baseline).clearance(around: geometry.rect)
            for item in outside where clearance.contains(CGPoint(x: item.position[0], y: item.position[1])) {
                issues.append("Unassigned icon near zone \(geometry.id): \(item.name)")
            }
        }
        guard issues.isEmpty else { throw PersistentMembershipError.conflict(issues) }
        return FileMembershipSnapshot(finderItemCount: observed.finderItemCount,
            memberships: geometries.map { geometry in
                ZoneFileMembership(zone: geometry, items: FinderMembershipService.rowMajorSorted(assigned[geometry.id] ?? []))
            }, outsideItems: outside, failures: [], iconMetrics: observed.iconMetrics)
    }
}
