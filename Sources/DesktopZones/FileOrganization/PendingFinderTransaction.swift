import Foundation
import CryptoKit

struct PendingFinderTransaction: Codable, Equatable, Sendable {
    let version: Int
    let action: String
    let document: FileArrangementUndoDocument
    var previousUndo: FileArrangementUndoDocument? = nil
    // Optional for compatibility with existing version-1 journals. New
    // transactions retain the predecessor's exact serialized representation.
    var previousUndoBytes: Data? = nil
    // Bind the new Undo endpoint to the exact bytes prepared before the
    // journal was published, even for the first arrangement. A digest
    // avoids duplicating another potentially large document in the journal.
    var committedUndoDigest: Data? = nil

    static func digest(_ bytes: Data) -> Data { Data(SHA256.hash(data: bytes)) }

    var isValid: Bool {
        guard version == 1, ["ARRANGE", "UNDO"].contains(action),
              document.isValidForWrites, previousUndo?.isValidForWrites ?? true else { return false }
        if let previousUndoBytes {
            guard let previousUndo, previousUndoBytes.count <= 64 * 1024 * 1024,
                  let decoded = try? JSONDecoder().decode(FileArrangementUndoDocument.self, from: previousUndoBytes),
                  decoded == previousUndo else { return false }
        }
        if let committedUndoDigest {
            guard action == "ARRANGE", committedUndoDigest.count == 32,
                  (previousUndo == nil) == (previousUndoBytes == nil) else { return false }
        }
        if action == "UNDO", let previousUndo {
            return previousUndo.items == originalUndoItems && compatibleUndoTopology(previousUndo) &&
                previousUndo.groupChange?.reversed == document.groupChange &&
                (previousUndo.iconMetrics == nil || previousUndo.iconMetrics == document.iconMetrics)
        }
        if action == "UNDO", document.groupChange != nil { return false }
        return true
    }

    /// An unrelated active Undo may have been restored or edited externally.
    /// Never replace or silently accept that record during journal recovery.
    func acceptsActiveUndo(_ active: FileArrangementUndoDocument?) -> Bool {
        guard let active else { return true }
        switch action {
        case "ARRANGE": return active == document || active == previousUndo
        case "UNDO":
            if let previousUndo { return active == previousUndo }
            return active.isValidForWrites && active.groupChange == nil && active.items == originalUndoItems &&
                compatibleUndoTopology(active) && (active.iconMetrics == nil || active.iconMetrics == document.iconMetrics)
        default: return false
        }
    }

    /// Legacy journals used semantic comparison. New journals with a raw
    /// predecessor reject even a same-content independent rewrite.
    func acceptsActiveUndoBytes(_ bytes: Data?) -> Bool {
        guard isValid else { return false }
        guard let bytes else { return true }
        guard let active = try? JSONDecoder().decode(FileArrangementUndoDocument.self, from: bytes),
              acceptsActiveUndo(active) else { return false }
        if let committedUndoDigest {
            if active == previousUndo, bytes == previousUndoBytes { return true }
            return action == "ARRANGE" && active == document && Self.digest(bytes) == committedUndoDigest
        }
        guard let previousUndoBytes else { return true }
        if active == previousUndo, bytes == previousUndoBytes { return true }
        // Compatibility with journals created before the commit digest.
        if action == "ARRANGE", active == document,
           let committed = try? document.encodedForStorage(), bytes == committed { return true }
        return false
    }

    /// A committed ARRANGE can decode to the same document as its predecessor
    /// (for example a repeated operation in the same timestamp second).
    /// New journals distinguish the two exact serialized endpoints.
    func isActivePredecessor(_ bytes: Data) -> Bool {
        guard isValid, let previousUndo else { return false }
        if let previousUndoBytes { return bytes == previousUndoBytes }
        return (try? JSONDecoder().decode(FileArrangementUndoDocument.self, from: bytes)) == previousUndo
    }

    private func compatibleUndoTopology(_ undo: FileArrangementUndoDocument) -> Bool {
        undo.topology == document.topology || (undo.topology == nil && document.topology?.screens.count == 1)
    }

    var originalUndoItems: [FileArrangementUndoItem] {
        document.items.map {
            FileArrangementUndoItem(name: $0.name, originalPosition: $0.targetPosition,
                targetPosition: $0.originalPosition, identity: $0.identity)
        }
    }

    /// Restore the pre-operation state only if each affected icon is still at
    /// either endpoint. Unknown positions may be deliberate user changes.
    func recoveryMoves(observed: [FinderDesktopEntry], metrics: FinderIconMetrics? = nil,
                       includeRestored: Bool = false) throws -> [FileArrangementUndoItem] {
        guard isValid, observed.count <= 4096, FileMembershipSnapshot.unambiguousNames(observed.map(\.name)),
              observed.allSatisfy(\.hasValidPosition) else {
            throw FileOrganizationError.invalidUndoSnapshot
        }
        let effectiveMetrics = metrics ?? document.iconMetrics ?? .baseline
        guard effectiveMetrics.isValid, document.iconMetrics == nil || document.iconMetrics == effectiveMetrics else {
            throw FileOrganizationError.invalidUndoSnapshot
        }
        let byName = Dictionary(uniqueKeysWithValues: observed.map { ($0.name, $0) })
        let affected = Set(document.items.map(\.name))
        let untouched = FinderFootprintIndex(metrics: effectiveMetrics,
            positions: observed.filter { !affected.contains($0.name) }.map(\.position))
        var moves: [FileArrangementUndoItem] = []
        for item in document.items {
            guard let entry = byName[item.name], entry.isDirectDesktopItem,
                  entry.position == item.originalPosition || entry.position == item.targetPosition else {
                throw PersistentMembershipError.conflict(["Missing or changed icon: \(item.name)"])
            }
            let actual = entry.position
            if actual != item.originalPosition {
                guard !untouched.overlaps(item.originalPosition) else {
                    throw PersistentMembershipError.conflict(["Recovery target is occupied: \(item.name)"])
                }
            }
            // Keep already-restored journal members in the executor's
            // verification set, without sending writes for their coordinates.
            // Their original overlaps with other journal members are allowed.
            if includeRestored || actual != item.originalPosition {
                moves.append(FileArrangementUndoItem(name: item.name, originalPosition: actual,
                    targetPosition: item.originalPosition, identity: item.identity))
            }
        }
        return moves
    }
}
