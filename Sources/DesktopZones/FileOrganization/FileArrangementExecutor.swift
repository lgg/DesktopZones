import AppKit
import Foundation
import Dispatch

struct FileArrangementUndoItem: Codable, Equatable, Sendable {
    let name: String
    let originalPosition: [Int]
    let targetPosition: [Int]
    var identity: DesktopFileIdentity? = nil
}

struct FileArrangementUndoDocument: Codable, Equatable, Sendable {
    static let currentVersion = 1

    let version: Int
    let createdAt: String
    let items: [FileArrangementUndoItem]
    var topology: LayoutTopology? = nil
    var groupChange: PersistentGroupTransition? = nil
    var iconMetrics: FinderIconMetrics? = nil

    var isValidForWrites: Bool {
        let identities = items.compactMap(\.identity)
        return version == Self.currentVersion && (1...4096).contains(items.count) &&
            FileMembershipSnapshot.unambiguousNames(items.map(\.name)) && identities.count == items.count &&
            Set(identities).count == identities.count && identities.allSatisfy(\.isValid) &&
            (topology?.isValid ?? true) &&
            (groupChange?.isValid(for: Set(identities)) ?? true) &&
            (iconMetrics?.isValid ?? true) &&
            items.allSatisfy { PersistentMembershipStore.isSafeName($0.name) &&
                $0.originalPosition.count == 2 && $0.targetPosition.count == 2 &&
                ($0.originalPosition + $0.targetPosition).allSatisfy { Int32(exactly: $0) != nil } }
    }

    var hasChanges: Bool { groupChange != nil || items.contains { $0.originalPosition != $0.targetPosition } }

    func encodedForStorage() throws -> Data {
        guard isValidForWrites else { throw FileOrganizationError.invalidUndoSnapshot }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}

struct FileArrangementExecutionResult: Equatable, Sendable {
    let action: String
    let items: [FinderDesktopEntry]

    var report: String {
        let rows = items.map {
            "  • \($0.name) @ \($0.positionDescription)"
        }.joined(separator: "\n")
        return "\(action): PASS\nVerified items: \(items.count)\n\n\(rows)"
    }
}

/// Read/identity dependencies are injectable for source-level transaction
/// regression tests. Production always uses the live Finder and filesystem.
@MainActor
struct FinderTransactionAccess {
    let read: @MainActor () async throws -> FileMembershipSnapshot
    let identify: @MainActor (String) throws -> DesktopFileIdentity
    let runningPID: @MainActor () throws -> pid_t
    private(set) var usesLiveWriter = false
    let simulatedWrite: (@MainActor (FileArrangementUndoItem) throws -> FinderDesktopEntry)?
    let synchronizeJournal: @Sendable (URL, Data?) throws -> Void
    var allowsCoordinateWrites: Bool { usesLiveWriter || simulatedWrite != nil }

    init(read: @escaping @MainActor () async throws -> FileMembershipSnapshot,
         identify: @escaping @MainActor (String) throws -> DesktopFileIdentity,
         runningPID: @escaping @MainActor () throws -> pid_t,
         simulatedWrite: (@MainActor (FileArrangementUndoItem) throws -> FinderDesktopEntry)? = nil,
         synchronizeJournal: @escaping @Sendable (URL, Data?) throws -> Void = { try ManagedStateFile.synchronizeEndpoint($0, expected: $1) }) {
        self.read = read
        self.identify = identify
        self.runningPID = runningPID
        self.simulatedWrite = simulatedWrite
        self.synchronizeJournal = synchronizeJournal
    }

    static var live: Self {
        var access = Self(read: { try await FinderMembershipService().scanAsync(zones: []) },
             identify: { try PersistentMembershipStore().identity(for: $0) },
             runningPID: { try FinderMembershipService.runningFinderPID() })
        access.usesLiveWriter = true
        return access
    }
}

@MainActor
final class FileArrangementExecutor {
    private let fileManager: FileManager
    private let undoURL: URL
    private let access: FinderTransactionAccess
    private static var transactionActive = false
    private var durableJournalVersion: ManagedStateFile.OwnedFileVersion?
    private var activeUndoVersion: ManagedStateFile.OwnedFileVersion?

    private func reserveTransaction() throws {
        try Task.checkCancellation()
        guard !Self.transactionActive, FinderWorker.isDrained else {
            throw PersistentMembershipError.conflict(["Another Finder transaction or helper is still active."])
        }
        durableJournalVersion = nil
        activeUndoVersion = ManagedStateFile.existsOrUncertain(undoURL)
            ? try ManagedStateFile.ownedVersion(at: undoURL) : nil
        Self.transactionActive = true
    }

    private func checkFinder(_ expected: pid_t) throws {
        try Task.checkCancellation()
        guard expected > 0, try access.runningPID() == expected else {
            throw FileOrganizationError.finder(message: "Finder restarted during the transaction.", number: nil)
        }
    }

    var topologyProvider: (() -> LayoutTopology?)?

    init(
        fileManager: FileManager = .default,
        undoURL: URL = FileArrangementExecutor.defaultUndoURL,
        access: FinderTransactionAccess? = nil
    ) {
        self.fileManager = fileManager
        self.undoURL = undoURL
        self.access = access ?? .live
    }

    nonisolated static var defaultUndoURL: URL {
        LayoutStore.defaultStorageURL.deletingLastPathComponent()
            .appendingPathComponent("file-organization-undo.json")
    }

    private var groupStore: PersistentMembershipStore {
        PersistentMembershipStore(url: undoURL.deletingLastPathComponent().appendingPathComponent("persistent-membership.json"),
            fileManager: fileManager)
    }

    private var pendingURL: URL { undoURL.deletingLastPathComponent().appendingPathComponent("file-organization-pending.json") }
    var hasPendingRecovery: Bool { ManagedStateFile.existsOrUncertain(pendingURL) }
    var canUndo: Bool { !hasPendingRecovery && ManagedStateFile.existsOrUncertain(undoURL) }

    private func requireNoPendingRecovery() throws {
        guard !hasPendingRecovery else {
            throw PersistentMembershipError.conflict(["An interrupted Finder operation needs recovery first."])
        }
    }

    private nonisolated static let journalQueue = DispatchQueue(label: "com.steven.DesktopZones.journal", qos: .userInitiated)

    private func writePending(_ transaction: PendingFinderTransaction,
                              authorize: @MainActor () throws -> Void) async throws -> Data {
        try Task.checkCancellation()
        try requireNoPendingRecovery()
        let destination = pendingURL
        let prepared: ManagedStateFile.PreparedExclusive = try await withCheckedThrowingContinuation { continuation in
            Self.journalQueue.async {
                continuation.resume(with: Result {
                    guard transaction.isValid else { throw FileOrganizationError.invalidUndoSnapshot }
                    let directory = destination.deletingLastPathComponent()
                    try FileManager().createDirectory(at: directory, withIntermediateDirectories: true)
                    try RoutineBackupStore.requireAvailable(directory: directory,
                        prefix: "file-organization-pending.resolved-", validate: RoutineBackupStore.validateJournal)
                    if transaction.action == "UNDO" {
                        try RoutineBackupStore.requireAvailable(directory: directory,
                            prefix: "file-organization-undo.completed-", validate: RoutineBackupStore.validateUndo)
                    }
                    if let change = transaction.document.groupChange, change.before == nil || change.after == nil {
                        try RoutineBackupStore.requireAvailable(directory: directory,
                            prefix: "persistent-membership.restored-absence-") {
                                _ = try PersistentMembershipStore.decodeDocument($0)
                            }
                    }
                    let encoder = JSONEncoder()
                    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                    return try ManagedStateFile.prepareExclusive(encoder.encode(transaction), at: destination)
                })
            }
        }
        do {
            // Staging is reversible; publish only after the current main-actor
            // authorization and exact transaction endpoints have been checked.
            try Task.checkCancellation()
            try authorize()
            try requireNoPendingRecovery()
            try ManagedStateFile.publishExclusive(prepared)
        } catch {
            await Self.discardStagedJournal(prepared)
            throw error
        }
        do {
            durableJournalVersion = try await Self.verifyStagedJournal(prepared, destination: destination, synchronize: access.synchronizeJournal)
            try Task.checkCancellation()
            try authorize()
            try requireDurableJournal(prepared.bytes)
            return prepared.bytes
        } catch {
            // Publication succeeded. Even a canceled verification leaves an
            // active journal which must not be silently removed or overwritten.
            throw FileOrganizationError.recoveryRequired(error.localizedDescription)
        }
    }

    private nonisolated static func discardStagedJournal(_ prepared: ManagedStateFile.PreparedExclusive) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            journalQueue.async {
                ManagedStateFile.discardPrepared(prepared)
                continuation.resume()
            }
        }
    }

    private nonisolated static func verifyStagedJournal(_ prepared: ManagedStateFile.PreparedExclusive, destination: URL,
                                                        synchronize: @escaping @Sendable (URL, Data?) throws -> Void) async throws -> ManagedStateFile.OwnedFileVersion {
        try await withCheckedThrowingContinuation { continuation in
            journalQueue.async {
                let result = Result<ManagedStateFile.OwnedFileVersion, Error> {
                    defer { ManagedStateFile.discardPrepared(prepared) }
                    let version = try ManagedStateFile.verifyExclusive(prepared)
                    try synchronize(destination, prepared.bytes)
                    try ManagedStateFile.requireOwnedVersion(version, at: destination, bytes: prepared.bytes)
                    return version
                }
                continuation.resume(with: result)
            }
        }
    }

    private func requireDurableJournal(_ bytes: Data) throws {
        guard let version = durableJournalVersion else { throw FileOrganizationError.invalidUndoSnapshot }
        try ManagedStateFile.requireOwnedVersion(version, at: pendingURL, bytes: bytes)
    }

    func pendingBaseline() throws -> Data {
        guard let bytes = try ManagedStateFile.read(pendingURL) else { throw FileOrganizationError.noUndoSnapshot }
        return bytes
    }

    func undoBaseline() throws -> Data {
        try requireNoPendingRecovery()
        guard let bytes = try ManagedStateFile.read(undoURL) else { throw FileOrganizationError.noUndoSnapshot }
        return bytes
    }

    private func archivePending(reason: String = "resolved", expected: Data,
                                committedUndo: Data? = nil, groupChange: PersistentGroupTransition? = nil,
                                committedGroupVersion: ManagedStateFile.OwnedFileVersion? = nil,
                                validateContext: @MainActor () throws -> Void = {}) throws {
        func requireCommittedEndpoints() throws {
            try requireUndoBytes(committedUndo)
            if let groupChange {
                let groups = undoURL.deletingLastPathComponent().appendingPathComponent("persistent-membership.json")
                try ManagedStateFile.requireEndpointVersion(committedGroupVersion, at: groups, bytes: groupChange.after)
            }
        }
        // Both archive implementations validate the exact source before moving
        // it and verify the resulting archive and source absence.
        if reason == "resolved" {
            // Flush committed endpoints before retiring the recovery record.
            try requireDurableJournal(expected)
            try requireCommittedEndpoints()
            try access.synchronizeJournal(undoURL, committedUndo)
            if let groupChange {
                let groups = undoURL.deletingLastPathComponent().appendingPathComponent("persistent-membership.json")
                try access.synchronizeJournal(groups, groupChange.after)
            }
            try access.synchronizeJournal(pendingURL, expected)
            try requireDurableJournal(expected)
            try requireCommittedEndpoints()
            do {
                try RoutineBackupStore.archive(pendingURL, expected: expected,
                    prefix: "file-organization-pending.resolved-",
                    validateSource: {
                        try self.requireDurableJournal(expected)
                        try requireCommittedEndpoints()
                    }, validate: RoutineBackupStore.validateJournal)
                try access.synchronizeJournal(pendingURL, nil)
                try requireCommittedEndpoints()
            } catch {
                // Keep the archived evidence. Re-establish the active journal
                // only at an absent endpoint; do not overwrite an external file.
                if !ManagedStateFile.existsOrUncertain(pendingURL) {
                    try ManagedStateFile.createExclusive(expected, at: pendingURL)
                }
                throw error
            }
        } else {
            let archive = pendingURL.deletingLastPathComponent().appendingPathComponent("file-organization-pending.\(reason)-\(UUID().uuidString).json")
            try ManagedStateFile.archive(pendingURL, to: archive, expected: expected) {
                try validateContext()
                try self.requireDurableJournal(expected)
                try requireCommittedEndpoints()
            }
        }
    }

    struct Confirmation {
        let pending: ManagedStateFile.EndpointSnapshot
        let undo: ManagedStateFile.EndpointSnapshot
        let groups: ManagedStateFile.EndpointSnapshot?
    }

    private var groupsURL: URL {
        undoURL.deletingLastPathComponent().appendingPathComponent("persistent-membership.json")
    }

    func captureConfirmation(recovery: Bool, includeGroups: Bool = true) throws -> Confirmation {
        let pending = try ManagedStateFile.captureEndpoint(at: pendingURL)
        let undo = try ManagedStateFile.captureEndpoint(at: undoURL)
        let hasGroupChange: Bool
        if recovery {
            guard let bytes = pending.bytes else { throw FileOrganizationError.noUndoSnapshot }
            hasGroupChange = includeGroups &&
                (try? JSONDecoder().decode(PendingFinderTransaction.self, from: bytes))?.document.groupChange != nil
        } else {
            guard pending.bytes == nil, let bytes = undo.bytes else { throw FileOrganizationError.noUndoSnapshot }
            hasGroupChange = includeGroups &&
                (try? JSONDecoder().decode(FileArrangementUndoDocument.self, from: bytes))?.groupChange != nil
        }
        let groups = hasGroupChange ? try ManagedStateFile.captureEndpoint(at: groupsURL) : nil
        let confirmation = Confirmation(pending: pending, undo: undo, groups: groups)
        try requireConfirmation(confirmation)
        return confirmation
    }

    private func requireConfirmation(_ confirmation: Confirmation?) throws {
        guard let confirmation else { return }
        try confirmation.pending.requireCurrent(at: pendingURL)
        try confirmation.undo.requireCurrent(at: undoURL)
        try confirmation.groups?.requireCurrent(at: groupsURL)
    }

    func undoStateForArchive() throws -> Data? { try ManagedStateFile.read(undoURL) }

    func archiveUnrecoverablePending(expected: Data, expectedUndo: Data? = nil,
                                     confirmation: Confirmation? = nil,
                                     validateContext: @MainActor () throws -> Void = {}) throws {
        try reserveTransaction()
        defer { Self.transactionActive = false }
        // Keep the admitted endpoint, including its identity, throughout both
        // archives. A caller without a modal confirmation admits a fresh one.
        let admitted = try confirmation ?? captureConfirmation(recovery: true, includeGroups: false)
        try requireConfirmation(admitted)
        guard admitted.pending.bytes == expected, let version = admitted.pending.version,
              admitted.undo.bytes == expectedUndo, admitted.undo.version == activeUndoVersion else {
            throw PersistentMembershipError.conflict(["The pending journal changed after confirmation was opened."])
        }
        durableJournalVersion = version
        try validateContext()
        try requireConfirmation(admitted)
        try requireDurableJournal(expected)
        try requireUndoBytes(expectedUndo)
        // Do not trust an active undo after an unresolved coordinate transaction.
        if let expectedUndo {
            _ = try quarantineUndoSnapshot(expected: expectedUndo) {
                try validateContext()
                try self.requireConfirmation(admitted)
                try self.requireDurableJournal(expected)
            }
        }
        try requireUndoBytes(nil)
        try archivePending(reason: "abandoned", expected: expected, validateContext: {
            try validateContext()
            try admitted.groups?.requireCurrent(at: self.groupsURL)
        })
    }

    private func checkedTopology(_ expected: LayoutTopology?) throws {
        if let provider = topologyProvider {
            guard let actual = provider(), actual == expected else {
                throw PersistentMembershipError.conflict(["Display configuration changed."])
            }
        }
    }

    func recoverPending(expected: Data, expectedUndo: Data? = nil,
                        confirmation: Confirmation? = nil,
                        validateContext: @MainActor () throws -> Void = {}) async throws -> FileArrangementExecutionResult {
        try reserveTransaction()
        defer { Self.transactionActive = false }
        try requireConfirmation(confirmation)
        guard try pendingBaseline() == expected, try ManagedStateFile.read(undoURL) == expectedUndo else {
            throw PersistentMembershipError.conflict(["The pending journal changed after confirmation was opened."])
        }
        let admittedVersion: ManagedStateFile.OwnedFileVersion?
        if let confirmation {
            guard confirmation.pending.bytes == expected, confirmation.undo.bytes == expectedUndo,
                  confirmation.undo.version == activeUndoVersion else {
                throw PersistentMembershipError.conflict(["The pending journal changed after confirmation was opened."])
            }
            admittedVersion = confirmation.pending.version
        } else {
            admittedVersion = try ManagedStateFile.captureEndpointVersion(at: pendingURL, expected: expected)
        }
        guard let recoveryVersion = admittedVersion else {
            throw FileOrganizationError.invalidUndoSnapshot
        }
        try requireUndoBytes(expectedUndo)
        let transaction = try JSONDecoder().decode(PendingFinderTransaction.self, from: expected)
        guard transaction.isValid else { throw FileOrganizationError.invalidUndoSnapshot }
        try validateContext()
        try verifyActiveUndo(for: transaction)
        if let change = transaction.document.groupChange { try groupStore.requireTransitionEndpoint(change) }
        if let provider = topologyProvider {
            guard let current = provider(), current == transaction.document.topology else {
                throw PersistentMembershipError.conflict(["Reconnect the original display configuration before recovery."])
            }
        }
        let preparedGroup: PersistentMembershipStore.PreparedTransition?
        if let change = transaction.document.groupChange {
            preparedGroup = try await groupStore.prepareTransition(change.reversed, allowAlreadyApplied: true)
        } else { preparedGroup = nil }
        defer { preparedGroup?.discard() }
        try requireConfirmation(confirmation)
        let quarantineCurrent = transaction.action == "ARRANGE" &&
            expectedUndo.map { !transaction.isActivePredecessor($0) } == true
        let restoredDocument: FileArrangementUndoDocument?
        if transaction.action == "ARRANGE", expectedUndo == nil || quarantineCurrent {
            restoredDocument = transaction.previousUndo
        } else if transaction.action == "UNDO", expectedUndo == nil {
            restoredDocument = transaction.previousUndo ?? FileArrangementUndoDocument(version: transaction.document.version,
                createdAt: transaction.document.createdAt, items: transaction.originalUndoItems,
                topology: transaction.document.topology, iconMetrics: transaction.document.iconMetrics)
        } else { restoredDocument = nil }
        let stagedUndo: ManagedStateFile.PreparedExclusive?
        if let restoredDocument {
            stagedUndo = try await prepareUndo(restoredDocument, expected: expectedUndo, exactBytes: transaction.previousUndoBytes)
        } else { stagedUndo = nil }
        defer { if let stagedUndo { ManagedStateFile.discardPrepared(stagedUndo) } }
        try await verifyIdentities(transaction.document.items)
        try validateContext()
        try checkedTopology(transaction.document.topology)
        try requireUndoBytes(expectedUndo)
        try ManagedStateFile.requireOwnedVersion(recoveryVersion, at: pendingURL, bytes: expected)
        if let preparedGroup { try groupStore.requirePreparedSource(preparedGroup) }
        let finderPID = try access.runningPID()
        let snapshot = try await access.read()
        try checkFinder(finderPID)
        guard snapshot.isComplete else { throw FileOrganizationError.unsafePreview(snapshot.failures + ["Incomplete Finder scan"]) }
        let affectedNames = Set(transaction.document.items.map(\.name))
        let initialObjects = snapshot.outsideItems.filter { affectedNames.contains($0.name) }
        guard initialObjects.count == affectedNames.count,
              initialObjects.allSatisfy({ $0.isDirectDesktopItem && $0.finderURL != nil }) else {
            throw PersistentMembershipError.conflict(["Recovery includes a missing, virtual or unverified Finder item."])
        }
        let initialByName = Dictionary(uniqueKeysWithValues: initialObjects.map { ($0.name, $0) })
        guard let metrics = snapshot.iconMetrics,
              transaction.document.iconMetrics == nil || transaction.document.iconMetrics == metrics else {
            throw PersistentMembershipError.conflict(["Restore the original Finder view options before recovery."])
        }
        let recoveryPlan = try transaction.recoveryMoves(observed: snapshot.outsideItems, metrics: metrics,
            includeRestored: true)
        // Recovery can follow a failed journal flush. Do not send a new
        // external mutation until the existing record has been flushed.
        let recoveryURL = pendingURL
        let synchronize = access.synchronizeJournal
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            Self.journalQueue.async {
                continuation.resume(with: Result {
                    try ManagedStateFile.requireOwnedVersion(recoveryVersion, at: recoveryURL, bytes: expected)
                    try synchronize(recoveryURL, expected)
                    try ManagedStateFile.requireOwnedVersion(recoveryVersion, at: recoveryURL, bytes: expected)
                })
            }
        }
        durableJournalVersion = recoveryVersion
        try Task.checkCancellation()
        try validateContext()
        try checkFinder(finderPID)
        try requireUndoBytes(expectedUndo)
        try requireDurableJournal(expected)
        if let preparedGroup { try groupStore.requirePreparedSource(preparedGroup) }
        if recoveryPlan.contains(where: { $0.originalPosition != $0.targetPosition }) {
            guard access.allowsCoordinateWrites else { throw FileOrganizationError.invalidUndoSnapshot }
            _ = try await execute(items: recoveryPlan, action: "RECOVER", topology: transaction.document.topology, expectedMetrics: metrics, finderPID: finderPID) {
                try validateContext()
                try self.requireUndoBytes(expectedUndo)
                try self.requireDurableJournal(expected)
                if let preparedGroup { try self.groupStore.requirePreparedSource(preparedGroup) }
            }
        }
        // Recheck the whole journal, including items already at their original
        // endpoints. A successful subset of writes is not proof of full recovery.
        try checkedTopology(transaction.document.topology)
        try await verifyIdentities(transaction.document.items)
        let finalSnapshot = try await access.read()
        try checkFinder(finderPID)
        guard finalSnapshot.isComplete, finalSnapshot.iconMetrics == metrics,
              finalSnapshot.outsideItems.filter({ affectedNames.contains($0.name) }).allSatisfy({ item in
                  guard let original = initialByName[item.name] else { return false }
                  return item.isDirectDesktopItem && item.finderURL != nil &&
                      Self.sameObjectMetadata(original, item)
              }),
              try transaction.recoveryMoves(observed: finalSnapshot.outsideItems, metrics: metrics).isEmpty else {
            throw FileOrganizationError.recoveryRequired("Not all recorded icons are at their original positions.")
        }
        try await verifyIdentities(transaction.document.items)
        try checkedTopology(transaction.document.topology)
        try validateContext()
        try checkFinder(finderPID)
        try requireUndoBytes(expectedUndo)
        try requireDurableJournal(expected)
        let committedGroupVersion = try preparedGroup.map { try groupStore.commitTransition($0) } ?? nil
        try requireUndoBytes(expectedUndo)
        try requireDurableJournal(expected)
        // Restore the preceding Undo, never silently accept an unrelated one.
        var finalUndoBytes = expectedUndo
        if quarantineCurrent, let bytes = expectedUndo {
            _ = try quarantineUndoSnapshot(expected: bytes)
            finalUndoBytes = nil
        }
        if let stagedUndo {
            guard finalUndoBytes == nil else { throw FileOrganizationError.invalidUndoSnapshot }
            finalUndoBytes = try publishUndo(stagedUndo, expected: nil)
        }
        try requireUndoBytes(finalUndoBytes)
        try checkedTopology(transaction.document.topology)
        if let change = transaction.document.groupChange { try groupStore.requireTransitionSource(change) }
        try requireUndoBytes(finalUndoBytes)
        try archivePending(expected: expected, committedUndo: finalUndoBytes,
            groupChange: transaction.document.groupChange?.reversed, committedGroupVersion: committedGroupVersion)
        let affected = Set(transaction.document.items.map(\.name))
        return FileArrangementExecutionResult(action: "RECOVER", items: finalSnapshot.outsideItems.filter { affected.contains($0.name) })
    }

    func apply(_ preview: FileArrangementPreview, expectedIdentities: [String: DesktopFileIdentity],
               groupChange: PersistentGroupTransition? = nil,
               validateContext: @MainActor () throws -> Void = {}) async throws -> FileArrangementExecutionResult {
        try reserveTransaction()
        defer { Self.transactionActive = false }
        try requireNoPendingRecovery()
        try validateContext()
        let initialUndo = try ManagedStateFile.read(undoURL)
        try requireUndoBytes(initialUndo)
        let topology = topologyProvider?()
        guard topologyProvider == nil || topology != nil else { throw FileOrganizationError.invalidUndoSnapshot }
        guard preview.warnings.isEmpty else {
            throw FileOrganizationError.unsafePreview(preview.warnings)
        }
        guard Set(expectedIdentities.keys) == Set(preview.moves.map(\.name)) else { throw FileOrganizationError.invalidUndoSnapshot }
        try await verifyExpectedIdentities(expectedIdentities)
        try validateContext()
        try checkedTopology(topology)
        let items = preview.moves.map {
            FileArrangementUndoItem(
                name: $0.name,
                originalPosition: $0.originalPosition,
                targetPosition: $0.targetPosition,
                identity: expectedIdentities[$0.name]
            )
        }
        guard !items.isEmpty else { throw FileOrganizationError.noMoves }
        guard Set(items.map(\.name)).count == items.count,
              items.allSatisfy({ !$0.name.isEmpty && $0.originalPosition.count == 2 && $0.targetPosition.count == 2 }) else {
            throw FileOrganizationError.invalidUndoSnapshot
        }
        let changesCoordinates = items.contains { $0.originalPosition != $0.targetPosition }
        guard !changesCoordinates || (access.allowsCoordinateWrites && preview.iconMetrics?.supportsCoordinateWrites == true) else {
            // A preview produced without live icon metrics may be useful for
            // diagnostics but must not authorize coordinate mutation.
            throw FileOrganizationError.invalidUndoSnapshot
        }
        let finderPID = try access.runningPID()
        let verified = try await preflight(items: items, topology: topology, action: "ARRANGE", expectedMetrics: preview.iconMetrics)
        try checkFinder(finderPID)
        try validateContext()
        try requireNoPendingRecovery()
        try requireUndoBytes(initialUndo)
        if let groupChange {
            guard groupChange.isValid(for: Set(expectedIdentities.values)) else { throw FileOrganizationError.invalidUndoSnapshot }
            try groupStore.requireTransitionSource(groupChange)
        }
        // A coordinate and group no-op must not replace useful Undo.
        if groupChange == nil, !items.contains(where: { $0.originalPosition != $0.targetPosition }) {
            return FileArrangementExecutionResult(action: "UNCHANGED", items: items.map {
                FinderDesktopEntry(name: $0.name, position: $0.originalPosition)
            })
        }
        // Keep the preceding verified undo instead of silently replacing the
        // only recovery snapshot on the next attempted arrangement.
        var previousUndo: FileArrangementUndoDocument?
        var expectedUndoBytes = initialUndo
        if let bytes = expectedUndoBytes {
            if let previous = try? JSONDecoder().decode(FileArrangementUndoDocument.self, from: bytes), previous.isValidForWrites {
                previousUndo = previous
                try RoutineBackupStore.save(bytes, directory: undoURL.deletingLastPathComponent(),
                    prefix: "file-organization-undo.previous-", validate: RoutineBackupStore.validateUndo)
            } else {
                // A legacy or corrupt record is not a valid recovery predecessor.
                // Preserve it separately before starting a new transaction.
                _ = try quarantineUndoSnapshot(expected: bytes)
                expectedUndoBytes = nil
            }
        }
        let document = FileArrangementUndoDocument(
            version: FileArrangementUndoDocument.currentVersion,
            createdAt: ISO8601DateFormatter().string(from: Date()),
            items: items, topology: topology, groupChange: groupChange, iconMetrics: verified.metrics)
        let preparedUndo = try document.encodedForStorage()
        let stagedUndo = try await prepareUndo(document, expected: expectedUndoBytes, exactBytes: preparedUndo)
        defer { ManagedStateFile.discardPrepared(stagedUndo) }
        let preparedGroup: PersistentMembershipStore.PreparedTransition?
        if let groupChange { preparedGroup = try await groupStore.prepareTransition(groupChange) }
        else { preparedGroup = nil }
        defer { preparedGroup?.discard() }
        let transaction = PendingFinderTransaction(version: 1, action: "ARRANGE", document: document,
            previousUndo: previousUndo, previousUndoBytes: previousUndo == nil ? nil : expectedUndoBytes,
            committedUndoDigest: PendingFinderTransaction.digest(preparedUndo))
        try validateContext()
        try requireUndoBytes(expectedUndoBytes)
        if let preparedGroup { try groupStore.requirePreparedSource(preparedGroup) }
        let journal = try await writePending(transaction) {
            try validateContext()
            try self.checkFinder(finderPID)
            try self.checkedTopology(topology)
            try self.requireUndoBytes(expectedUndoBytes)
            if let preparedGroup { try self.groupStore.requirePreparedSource(preparedGroup) }
        }
        do {
            try requireUndoBytes(expectedUndoBytes)
            let result = try await execute(items: items, action: "ARRANGE", topology: topology, expectedMetrics: document.iconMetrics, finderPID: finderPID) {
                try validateContext()
                try self.requireUndoBytes(expectedUndoBytes)
                try self.requireDurableJournal(journal)
                if let preparedGroup { try self.groupStore.requirePreparedSource(preparedGroup) }
            }
            try validateContext()
            try checkFinder(finderPID)
            try requireUndoBytes(expectedUndoBytes)
            try requireDurableJournal(journal)
            let committedGroupVersion = try preparedGroup.map { try groupStore.commitTransition($0) } ?? nil
            try requireUndoBytes(expectedUndoBytes)
            try requireDurableJournal(journal)
            let committedUndo = try publishUndo(stagedUndo, expected: expectedUndoBytes)
            if let groupChange { try groupStore.requireTransitionSource(groupChange.reversed) }
            try requireUndoBytes(committedUndo)
            try archivePending(expected: journal, committedUndo: committedUndo, groupChange: groupChange,
                committedGroupVersion: committedGroupVersion)
            return result
        } catch { throw FileOrganizationError.recoveryRequired(error.localizedDescription) }
    }

    func undo(expected: Data? = nil, confirmation: Confirmation? = nil, validateContext: @MainActor () throws -> Void = {}) async throws -> FileArrangementExecutionResult {
        try reserveTransaction()
        defer { Self.transactionActive = false }
        try requireConfirmation(confirmation)
        let baselineBytes = try undoBaseline()
        try requireUndoBytes(baselineBytes)
        if let expected, baselineBytes != expected {
            throw PersistentMembershipError.conflict(["The Undo record changed after confirmation was opened."])
        }
        let document = try JSONDecoder().decode(FileArrangementUndoDocument.self, from: baselineBytes)
        try validateContext()
        guard document.isValidForWrites else {
            throw FileOrganizationError.invalidUndoSnapshot
        }
        let baseline = topologyProvider?()
        if topologyProvider != nil {
            guard let topology = baseline,
                  document.topology == topology || (document.topology == nil && topology.screens.count == 1) else {
                throw PersistentMembershipError.conflict(["Undo belongs to another display configuration."])
            }
        }
        try await verifyIdentities(document.items)
        try validateContext()
        try checkedTopology(baseline)
        try requireUndoBytes(baselineBytes)
        guard access.allowsCoordinateWrites || document.items.allSatisfy({ $0.originalPosition == $0.targetPosition }) else {
            throw FileOrganizationError.invalidUndoSnapshot
        }
        let finderPID = try access.runningPID()
        let snapshot = try await access.read()
        try checkFinder(finderPID)
        guard snapshot.isComplete else {
            throw FileOrganizationError.unsafePreview(snapshot.failures + ["Incomplete Finder scan"])
        }
        // A temporary view change is not stale Undo. Preserve the active
        // record until the user can restore the recorded Finder settings.
        guard let metrics = snapshot.iconMetrics,
              document.iconMetrics == nil || document.iconMetrics == metrics,
              metrics.supportsCoordinateWrites || document.items.allSatisfy({ $0.originalPosition == $0.targetPosition }) else {
            throw PersistentMembershipError.conflict(["Restore the original Finder view options before Undo."])
        }
        try validateContext()
        try await verifyIdentities(document.items)
        try validateContext()
        try checkFinder(finderPID)
        let affected = Set(document.items.map(\.name))
        let direct = snapshot.outsideItems.filter { affected.contains($0.name) && $0.isDirectDesktopItem && $0.finderURL != nil }
        guard direct.count == affected.count else {
            // Finder can temporarily omit items or return an unverified URL
            // while an iCloud Desktop or volume is reconnecting. Do not
            // quarantine a useful Undo based on incomplete object evidence.
            throw PersistentMembershipError.conflict(["Undo includes missing or unverified Finder objects. Restore Desktop access and retry."])
        }
        let issues = Self.undoStaleness(document: document, observed: snapshot.outsideItems)
        try checkedTopology(baseline)
        try requireUndoBytes(baselineBytes)
        guard issues.isEmpty else {
            try requireNoPendingRecovery()
            try requireConfirmation(confirmation)
            let archive: URL
            do { archive = try quarantineUndoSnapshot(expected: baselineBytes) }
            catch {
                throw PersistentMembershipError.conflict(issues + ["Could not safely archive the stale Undo: \(error.localizedDescription)"])
            }
            throw FileOrganizationError.staleUndoSnapshot(issues: issues, archivedPath: archive.path)
        }
        if let change = document.groupChange { try groupStore.requireTransitionSource(change.reversed) }
        let reversed = document.items.map {
            FileArrangementUndoItem(name: $0.name, originalPosition: $0.targetPosition,
                targetPosition: $0.originalPosition, identity: $0.identity)
        }
        // Even a legacy record without stored metrics has a live baseline
        // from the first Undo scan. Do not silently adopt new view options.
        let verified = try await preflight(items: reversed, topology: baseline, action: "UNDO", expectedMetrics: metrics)
        try checkFinder(finderPID)
        try validateContext()
        let pending = FileArrangementUndoDocument(version: document.version,
            createdAt: ISO8601DateFormatter().string(from: Date()), items: reversed, topology: baseline,
            groupChange: document.groupChange?.reversed, iconMetrics: verified.metrics)
        try requireUndoBytes(baselineBytes)
        let transaction = PendingFinderTransaction(version: 1, action: "UNDO", document: pending,
            previousUndo: document, previousUndoBytes: baselineBytes)
        let preparedGroup: PersistentMembershipStore.PreparedTransition?
        if let change = pending.groupChange { preparedGroup = try await groupStore.prepareTransition(change) }
        else { preparedGroup = nil }
        defer { preparedGroup?.discard() }
        try requireConfirmation(confirmation)
        try validateContext()
        try checkFinder(finderPID)
        try checkedTopology(baseline)
        try requireUndoBytes(baselineBytes)
        if let preparedGroup { try groupStore.requirePreparedSource(preparedGroup) }
        let journal = try await writePending(transaction) {
            try validateContext()
            try self.checkFinder(finderPID)
            try self.checkedTopology(baseline)
            try self.requireUndoBytes(baselineBytes)
            if let preparedGroup { try self.groupStore.requirePreparedSource(preparedGroup) }
        }
        do {
            try requireUndoBytes(baselineBytes)
            let result = try await execute(items: reversed, action: "UNDO", topology: pending.topology, expectedMetrics: pending.iconMetrics, finderPID: finderPID) {
                try validateContext()
                try self.requireUndoBytes(baselineBytes)
                try self.requireDurableJournal(journal)
                if let preparedGroup { try self.groupStore.requirePreparedSource(preparedGroup) }
            }
            try validateContext()
            try checkFinder(finderPID)
            try requireUndoBytes(baselineBytes)
            try requireDurableJournal(journal)
            let committedGroupVersion = try preparedGroup.map { try groupStore.commitTransition($0) } ?? nil
            try requireUndoBytes(baselineBytes)
            try requireDurableJournal(journal)
            try RoutineBackupStore.archive(undoURL, expected: baselineBytes,
                prefix: "file-organization-undo.completed-",
                validateSource: { try self.requireUndoBytes(baselineBytes) }, validate: RoutineBackupStore.validateUndo)
            activeUndoVersion = nil
            if let change = pending.groupChange { try groupStore.requireTransitionSource(change.reversed) }
            try requireUndoBytes(nil)
            try archivePending(expected: journal, groupChange: pending.groupChange,
                committedGroupVersion: committedGroupVersion)
            return result
        } catch { throw FileOrganizationError.recoveryRequired(error.localizedDescription) }
    }

    static func undoStaleness(
        document: FileArrangementUndoDocument,
        observed: [FinderDesktopEntry]
    ) -> [String] {
        var positionsByName: [String: [Int]] = [:]
        for item in observed {
            guard positionsByName[item.name] == nil else { return ["Ambiguous duplicate Finder item: \(item.name)"] }
            positionsByName[item.name] = item.position
        }
        return document.items.compactMap { item in
            guard let position = positionsByName[item.name] else {
                return "\(item.name) is missing or unreadable"
            }
            guard position == item.targetPosition else {
                return "\(item.name) moved after the arrangement"
            }
            return nil
        }
    }

    private func verifyActiveUndo(for transaction: PendingFinderTransaction) throws {
        let bytes = try ManagedStateFile.read(undoURL)
        try requireUndoBytes(bytes)
        guard transaction.acceptsActiveUndoBytes(bytes) else {
            throw PersistentMembershipError.conflict(["The active Undo record changed or is invalid. The recovery journal has been retained."])
        }
    }

    private func requireUndoBytes(_ expected: Data?) throws {
        do {
            try ManagedStateFile.requireEndpointVersion(activeUndoVersion, at: undoURL, bytes: expected)
        } catch {
            throw PersistentMembershipError.conflict(["The active Undo record was changed or removed."])
        }
    }

    private func prepareUndo(_ document: FileArrangementUndoDocument, expected: Data?,
                             exactBytes: Data? = nil) async throws -> ManagedStateFile.PreparedExclusive {
        guard document.isValidForWrites else { throw FileOrganizationError.invalidUndoSnapshot }
        let bytes: Data
        if let exactBytes {
            guard try JSONDecoder().decode(FileArrangementUndoDocument.self, from: exactBytes) == document else {
                throw FileOrganizationError.invalidUndoSnapshot
            }
            bytes = exactBytes
        } else {
            bytes = try document.encodedForStorage()
        }
        return try await ManagedStateFile.prepareReplacementAsync(bytes, at: undoURL, expected: expected)
    }

    private func publishUndo(_ prepared: ManagedStateFile.PreparedExclusive, expected: Data?) throws -> Data {
        try ManagedStateFile.publishReplacement(prepared, expected: expected) {
            try self.requireUndoBytes(expected)
        }
        activeUndoVersion = try ManagedStateFile.verifyExclusive(prepared)
        return prepared.bytes
    }

    private func quarantineUndoSnapshot(expected: Data,
                                        validateContext: @MainActor () throws -> Void = {}) throws -> URL {
        try requireUndoBytes(expected)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        let archiveURL = undoURL.deletingLastPathComponent().appendingPathComponent(
            "file-organization-undo.stale-\(formatter.string(from: Date()))-\(UUID().uuidString).json"
        )
        try ManagedStateFile.archive(undoURL, to: archiveURL, expected: expected) {
            try validateContext()
            try self.requireUndoBytes(expected)
        }
        activeUndoVersion = nil
        try requireUndoBytes(nil)
        return archiveURL
    }

    private func verifyExpectedIdentities(_ expected: [String: DesktopFileIdentity]) async throws {
        if access.usesLiveWriter {
            let actual = try await PersistentMembershipStore.readLiveIdentities(names: Array(expected.keys))
            guard actual == expected else {
                throw PersistentMembershipError.conflict(["File identity changed or was not recorded."])
            }
        } else {
            try PersistentMembershipStore.verify(expected) { try access.identify($0) }
        }
    }

    private func verifyIdentities(_ items: [FileArrangementUndoItem]) async throws {
        var expected: [String: DesktopFileIdentity] = [:]
        for item in items {
            guard let identity = item.identity, expected.updateValue(identity, forKey: item.name) == nil else {
                throw FileOrganizationError.invalidUndoSnapshot
            }
        }
        try await verifyExpectedIdentities(expected)
    }

    private struct VerifiedPreflight {
        let urls: [String: String]
        let entries: [FinderDesktopEntry]
        let metrics: FinderIconMetrics
    }

    @discardableResult
    private func preflight(items: [FileArrangementUndoItem], topology: LayoutTopology?, action: String,
                           expectedMetrics: FinderIconMetrics? = nil) async throws -> VerifiedPreflight {
        try checkedTopology(topology)
        try await verifyIdentities(items)
        let snapshot = try await access.read()
        try Task.checkCancellation()
        guard snapshot.isComplete else {
            throw FileOrganizationError.unsafePreview(snapshot.failures + ["Incomplete Finder scan"])
        }
        guard let metrics = snapshot.iconMetrics, metrics.isValid,
              expectedMetrics == nil || expectedMetrics == metrics,
              metrics.supportsCoordinateWrites || items.allSatisfy({ $0.originalPosition == $0.targetPosition }) else {
            throw PersistentMembershipError.conflict(["Finder icon appearance or arrangement changed. Restore the original view options before continuing."])
        }
        let warnings = Self.positionConflicts(items: items, observed: snapshot.outsideItems, topology: topology,
            checkTargetOverlap: action == "ARRANGE", metrics: metrics)
        guard warnings.isEmpty else { throw FileOrganizationError.unsafePreview(warnings) }
        let affected = Set(items.map(\.name))
        let verified = snapshot.outsideItems.filter { affected.contains($0.name) }
        guard verified.count == items.count, verified.allSatisfy({ $0.isDirectDesktopItem && $0.finderURL != nil }) else {
            throw PersistentMembershipError.conflict(["A Finder item is not a verified direct Desktop file."])
        }
        try checkedTopology(topology)
        try await verifyIdentities(items)
        try checkedTopology(topology)
        return VerifiedPreflight(urls: Dictionary(uniqueKeysWithValues: verified.compactMap { item in
            item.finderURL.map { (item.name, $0) }
        }), entries: snapshot.outsideItems, metrics: metrics)
    }

    static func positionConflicts(items: [FileArrangementUndoItem], observed: [FinderDesktopEntry],
                                  topology: LayoutTopology?, checkTargetOverlap: Bool,
                                  metrics: FinderIconMetrics = .baseline) -> [String] {
        guard !items.isEmpty, metrics.isValid, FileMembershipSnapshot.unambiguousNames(items.map(\.name)),
              FileMembershipSnapshot.unambiguousNames(observed.map(\.name)),
              items.allSatisfy({ $0.originalPosition.count == 2 && $0.targetPosition.count == 2 &&
                  ($0.originalPosition + $0.targetPosition).allSatisfy { Int32(exactly: $0) != nil } }),
              observed.allSatisfy(\.hasValidPosition) else { return ["Invalid or duplicate coordinates."] }
        let frames = topology.flatMap { FinderCoordinateMapper.validatedFrames(for: $0) }
        guard topology == nil || frames != nil else { return ["Ambiguous or invalid display configuration."] }
        let byName = Dictionary(uniqueKeysWithValues: observed.map { ($0.name, $0.position) })
        let affected = Set(items.map(\.name))
        let untouched = FinderFootprintIndex(metrics: metrics,
            positions: observed.filter { !affected.contains($0.name) }.map(\.position))
        var targets = FinderFootprintIndex(metrics: metrics)
        var targetConflicts = Set<String>()
        if checkTargetOverlap {
            for item in items.reversed() {
                if targets.overlaps(item.targetPosition) { targetConflicts.insert(item.name) }
                targets.insert(item.targetPosition)
            }
        }
        var issues: [String] = []
        for item in items {
            if byName[item.name] != item.originalPosition { issues.append("Icon changed: " + item.name) }
            let changesPosition = item.originalPosition != item.targetPosition
            if (checkTargetOverlap || changesPosition), let frames, !frames.accepts(position: item.targetPosition) {
                issues.append("Target is outside connected displays: " + item.name)
            }
            // A new ARRANGE must also be reversible. Never create an Undo
            // whose original anchor would be refused by the same topology.
            // Legacy Undo/recovery may still rescue a valid destination.
            if checkTargetOverlap, let frames, !frames.accepts(position: item.originalPosition) {
                issues.append("Original position is outside connected displays: " + item.name)
            }
            if checkTargetOverlap, let frames,
               !frames.containsFootprint(position: item.targetPosition, metrics: metrics) {
                issues.append("Planned icon footprint crosses display boundary: " + item.name)
            }
            if (checkTargetOverlap || changesPosition), untouched.overlaps(item.targetPosition) {
                issues.append("Target is near an unrelated icon: " + item.name)
            }
            // If an unrelated icon already overlaps a moved item's source,
            // a new arrangement would create an immediately blocked Undo.
            if checkTargetOverlap && changesPosition && untouched.overlaps(item.originalPosition) {
                issues.append("Original position is near an unrelated icon: " + item.name)
            }
            if targetConflicts.contains(item.name) {
                issues.append("Planned icon footprints overlap: " + item.name)
            }
        }
        return issues
    }

    private func execute(
        items: [FileArrangementUndoItem],
        action: String,
        topology: LayoutTopology?,
        expectedMetrics: FinderIconMetrics?,
        finderPID: pid_t,
        authorizeWrite: @MainActor () throws -> Void
    ) async throws -> FileArrangementExecutionResult {
        try checkFinder(finderPID)
        let before = try await preflight(items: items, topology: topology, action: action, expectedMetrics: expectedMetrics)
        try authorizeWrite()
        guard try access.runningPID() == finderPID else {
            throw FileOrganizationError.finder(message: "Finder restarted before coordinate writes.", number: nil)
        }
        let observed = try await executeAuthorizedScript(items: items, before: before, topology: topology,
            finderPID: finderPID, action: action, authorizeWrite: authorizeWrite)
        guard try access.runningPID() == finderPID else {
            throw FileOrganizationError.finder(message: "Finder restarted during coordinate writes.", number: nil)
        }
        guard observed.count == items.count,
              FileMembershipSnapshot.unambiguousNames(observed.map(\.name)) else {
            throw FileOrganizationError.malformedFinderResult
        }
        let observedPositions = Dictionary(uniqueKeysWithValues: observed.map { ($0.name, $0.position) })
        guard items.allSatisfy({ observedPositions[$0.name] == $0.targetPosition }) else {
            throw FileOrganizationError.malformedFinderResult
        }
        let final = try await access.read()
        try checkFinder(finderPID)
        guard final.isComplete, final.iconMetrics == before.metrics else { throw FileOrganizationError.malformedFinderResult }
        let conflicts = Self.postflightConflicts(items: items, before: before.entries, after: final.outsideItems)
        guard conflicts.isEmpty else { throw FileOrganizationError.unsafePreview(conflicts) }
        guard try access.runningPID() == finderPID else {
            throw FileOrganizationError.finder(message: "Finder restarted during verification.", number: nil)
        }
        try await verifyIdentities(items)
        try checkFinder(finderPID)
        try checkedTopology(topology)
        try authorizeWrite()
        let affected = Set(items.map(\.name))
        return FileArrangementExecutionResult(action: action, items: final.outsideItems.filter { affected.contains($0.name) })
    }

    /// Detect collateral changes without silently moving unrelated icons back.
    private func executeAuthorizedScript(items: [FileArrangementUndoItem], before: VerifiedPreflight,
                                         topology: LayoutTopology?, finderPID: pid_t, action: String,
                                         authorizeWrite: @MainActor () throws -> Void) async throws -> [FinderDesktopEntry] {
        let changesCoordinates = items.contains { $0.originalPosition != $0.targetPosition }
        try authorizeWrite()
        try checkedTopology(topology)
        try await verifyIdentities(items)
        try checkedTopology(topology)
        try authorizeWrite()
        guard try access.runningPID() == finderPID else {
            throw FileOrganizationError.finder(message: "Finder restarted before coordinate writes.", number: nil)
        }
        if !changesCoordinates {
            return before.entries.filter { before.urls[$0.name] != nil }
        }
        if let simulate = access.simulatedWrite {
            var rows: [FinderDesktopEntry] = []
            for item in items {
                try Task.checkCancellation()
                try authorizeWrite()
                try checkFinder(finderPID)
                try checkedTopology(topology)
                guard let identity = item.identity, try access.identify(item.name) == identity else {
                    throw FileOrganizationError.invalidUndoSnapshot
                }
                if item.originalPosition != item.targetPosition {
                    let observed = try simulate(item)
                    try Task.checkCancellation()
                    try authorizeWrite()
                    try checkFinder(finderPID)
                    try checkedTopology(topology)
                    guard try access.identify(item.name) == identity else {
                        throw FileOrganizationError.invalidUndoSnapshot
                    }
                    rows.append(observed)
                } else {
                    guard let entry = before.entries.first(where: { $0.name == item.name }) else {
                        throw FileOrganizationError.invalidUndoSnapshot
                    }
                    rows.append(entry)
                }
            }
            return rows
        }
        guard access.usesLiveWriter, let topology, let journalVersion = durableJournalVersion else {
            throw FileOrganizationError.invalidUndoSnapshot
        }
        let journalBytes = try pendingBaseline()
        try requireDurableJournal(journalBytes)
        let request = FinderWriteRequest(action: action, items: items, expectedURLs: before.urls,
            metrics: before.metrics, topology: topology, finderPID: finderPID,
            journalDigest: PendingFinderTransaction.digest(journalBytes), journalVersion: journalVersion)
        // The parent checks the current layout and authorization immediately
        // before granting the permit. The child independently checks the journal,
        // topology, identities and Finder state before its first AppleEvent.
        let response = try await FinderWorker.run(.write(request)) {
            try authorizeWrite()
            try self.checkedTopology(topology)
            try self.requireDurableJournal(journalBytes)
            // The child revalidates every file identity after receiving the permit.
            guard try self.access.runningPID() == finderPID,
                  FinderDesktopPreferenceEvidence.read() == .compatible,
                  PendingFinderTransaction.digest(try self.pendingBaseline()) == request.journalDigest else {
                throw PersistentMembershipError.conflict(["Finder or recovery context changed before worker authorization."])
            }
        }
        guard case let .positions(positions) = response else { throw FileOrganizationError.malformedFinderResult }
        return positions
    }

    /// The caller retains the journal if the environment changes mid-operation.
    private static func sameObjectMetadata(_ original: FinderDesktopEntry, _ current: FinderDesktopEntry) -> Bool {
        original.name == current.name && original.finderURL == current.finderURL &&
            original.isDirectDesktopItem == current.isDirectDesktopItem &&
            original.isFolder == current.isFolder && original.nameExtension == current.nameExtension
    }

    static func postflightConflicts(items: [FileArrangementUndoItem], before: [FinderDesktopEntry],
                                    after: [FinderDesktopEntry]) -> [String] {
        guard FileMembershipSnapshot.unambiguousNames(before.map(\.name)),
              FileMembershipSnapshot.unambiguousNames(after.map(\.name)),
              FileMembershipSnapshot.unambiguousNames(items.map(\.name)),
              before.allSatisfy(\.hasValidPosition), after.allSatisfy(\.hasValidPosition),
              items.allSatisfy({ $0.targetPosition.count == 2 &&
                  $0.targetPosition.allSatisfy { Int32(exactly: $0) != nil } }) else {
            return ["Malformed or duplicate Finder verification rows."]
        }
        let old = Dictionary(uniqueKeysWithValues: before.map { ($0.name, $0) })
        let latest = Dictionary(uniqueKeysWithValues: after.map { ($0.name, $0) })
        let affected = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.targetPosition) })
        guard Set(old.keys) == Set(latest.keys), Set(affected.keys).isSubset(of: Set(old.keys)) else {
            return ["Desktop items changed during coordinate writes."]
        }
        var issues: [String] = []
        for name in old.keys.sorted() {
            guard let original = old[name], let current = latest[name] else { continue }
            if !sameObjectMetadata(original, current) {
                issues.append("Finder object changed: " + name)
            }
            if current.position != (affected[name] ?? original.position) {
                issues.append((affected[name] != nil ? "Target did not retain position: " : "Unrelated icon moved: ") + name)
            }
        }
        return issues
    }

    static func appleScript(items: [FileArrangementUndoItem], expectedURLs: [String: String] = [:],
                            metrics: FinderIconMetrics? = nil, writeCoordinates: Bool = true, settle: Bool = true,
                            verifyCoordinates: Bool = true) -> String {
        let viewCheck: String
        if let metrics {
            viewCheck = """
            set currentOptions to icon view options of container window of desktop
            if (icon size of currentOptions is not equal to \(metrics.iconSize)) or (text size of currentOptions is not equal to \(metrics.textSize)) or (label position of currentOptions is not equal to bottom) or (shows item info of currentOptions is not equal to \(metrics.showsInfo ? "true" : "false")) or (arrangement of currentOptions is not equal to (not arranged)) then error "Finder icon view changed." number 7208
            """
        } else { viewCheck = "" }
        func checkURL(_ item: FileArrangementUndoItem) -> String {
            guard let url = expectedURLs[item.name] else { return "" }
            return """
            considering case, diacriticals, hyphens, punctuation and white space
                if (URL of item \(quote(item.name)) of desktop as text) is not equal to \(quote(url)) then error "Finder item URL changed." number 7205
            end considering
            """
        }
        guard (1...4096).contains(items.count), FileMembershipSnapshot.unambiguousNames(items.map(\.name)),
              expectedURLs.isEmpty || Set(expectedURLs.keys) == Set(items.map(\.name)),
              metrics == nil || metrics?.supportsCoordinateWrites == true,
              items.allSatisfy({
            PersistentMembershipStore.isSafeName($0.name) &&
            $0.originalPosition.count == 2 && $0.targetPosition.count == 2 &&
            ($0.originalPosition + $0.targetPosition).allSatisfy { Int32(exactly: $0) != nil }
        }) else { return "error \"Invalid coordinate transaction.\" number 7207" }
        let preflight = items.map {
            """
            if ((current date) - operationStarted) > 15 then error "Finder preflight time budget exceeded." number 7210
            \(checkURL($0))
            set observedOriginalPosition to desktop position of item \(quote($0.name)) of desktop
                if observedOriginalPosition is not equal to {\($0.originalPosition[0]), \($0.originalPosition[1])} then error "Finder positions changed after the preview. No positions were changed." number 7202
            """
        }.joined(separator: "\n        ")
        let writes = items.filter { writeCoordinates && $0.originalPosition != $0.targetPosition }.map {
            """
            if ((current date) - operationStarted) > 15 then error "Finder write time budget exceeded." number 7210
            \(viewCheck)
            \(checkURL($0))
            if desktop position of item \(quote($0.name)) of desktop is not equal to {\($0.originalPosition[0]), \($0.originalPosition[1])} then error "Finder position changed during arrangement." number 7204
            set desktop position of item \(quote($0.name)) of desktop to {\($0.targetPosition[0]), \($0.targetPosition[1])}
            """
        }.joined(separator: "\n        ")
        let checks = items.filter { _ in verifyCoordinates }.map {
            """
            if ((current date) - operationStarted) > 15 then error "Finder verification time budget exceeded." number 7210
            \(checkURL($0))
            set observedPosition to desktop position of item \(quote($0.name)) of desktop
                    if observedPosition is not equal to {\(writeCoordinates ? $0.targetPosition[0] : $0.originalPosition[0]), \(writeCoordinates ? $0.targetPosition[1] : $0.originalPosition[1])} then error "Finder did not keep a planned desktop position." number 7201
                    set end of observedRows to {\(quote($0.name)), observedPosition}
            """
        }.joined(separator: "\n        ")
        return """
        with timeout of 5 seconds
        tell application "Finder"
            set operationStarted to current date
            set desktopArrangement to arrangement of icon view options of container window of desktop
            if desktopArrangement is not equal to (not arranged) then error "Disable Finder Sort By and Snap to Grid before arranging icons." number 7203
            \(viewCheck)
            \(preflight)
            \(viewCheck)
            \(writes)
            if ((current date) - operationStarted) > 15 then error "Finder write time budget exceeded." number 7210
            \(settle ? "delay 0.8" : "")
            \(viewCheck)
            set observedRows to {}
            \(checks)
            if ((current date) - operationStarted) > 15 then error "Finder verification time budget exceeded." number 7210
            return observedRows
        end tell
        end timeout
        """
    }

    static func quote(_ value: String) -> String {
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }

    static func decode(_ descriptor: NSAppleEventDescriptor) throws -> [FinderDesktopEntry] {
        guard descriptor.descriptorType == typeAEList, (0...4096).contains(descriptor.numberOfItems) else {
            throw FileOrganizationError.malformedFinderResult
        }
        var items: [FinderDesktopEntry] = []
        guard descriptor.numberOfItems > 0 else { return items }
        for index in 1...descriptor.numberOfItems {
            guard let row = descriptor.atIndex(index), row.descriptorType == typeAEList, row.numberOfItems == 2,
                  let name = row.atIndex(1)?.stringValue, !name.isEmpty,
                  let point = row.atIndex(2), point.descriptorType == typeAEList, point.numberOfItems == 2,
                  let x = point.atIndex(1).flatMap(FinderMembershipService.integer),
                  let y = point.atIndex(2).flatMap(FinderMembershipService.integer) else {
                throw FileOrganizationError.malformedFinderResult
            }
            items.append(FinderDesktopEntry(
                name: name,
                position: [x, y]
            ))
        }
        return items
    }
}
