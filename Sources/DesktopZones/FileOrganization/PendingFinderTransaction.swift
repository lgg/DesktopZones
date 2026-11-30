import Foundation

struct PendingFinderTransaction: Codable, Equatable, Sendable {
    let version: Int
    let action: String
    let document: FileArrangementUndoDocument
    var previousUndo: FileArrangementUndoDocument? = nil

    var isValid: Bool {
        version == 1 && ["ARRANGE", "UNDO"].contains(action) &&
        document.version == FileArrangementUndoDocument.currentVersion &&
        !document.items.isEmpty &&
        Set(document.items.map(\.name)).count == document.items.count &&
        document.items.allSatisfy {
            !$0.name.isEmpty && $0.identity != nil &&
            $0.originalPosition.count == 2 && $0.targetPosition.count == 2 &&
            ($0.originalPosition + $0.targetPosition).allSatisfy { Int32(exactly: $0) != nil }
        }
    }

    /// Restore the pre-operation state only if each affected icon is still at
    /// either endpoint. Unknown positions may be deliberate user changes.
    func recoveryMoves(observed: [FinderDesktopEntry]) throws -> [FileArrangementUndoItem] {
        guard isValid, Set(observed.map(\.name)).count == observed.count,
              observed.allSatisfy({ $0.position.count == 2 }) else {
            throw FileOrganizationError.invalidUndoSnapshot
        }
        let byName = Dictionary(uniqueKeysWithValues: observed.map { ($0.name, $0.position) })
        let affected = Set(document.items.map(\.name))
        var moves: [FileArrangementUndoItem] = []
        for item in document.items {
            guard let actual = byName[item.name],
                  actual == item.originalPosition || actual == item.targetPosition else {
                throw PersistentMembershipError.conflict(["Missing or changed icon: \(item.name)"])
            }
            if actual != item.originalPosition {
                guard !observed.contains(where: {
                    !affected.contains($0.name) && abs(Double($0.position[0]) - Double(item.originalPosition[0])) < 80 &&
                    abs(Double($0.position[1]) - Double(item.originalPosition[1])) < 80
                }) else {
                    throw PersistentMembershipError.conflict(["Recovery target is occupied: \(item.name)"])
                }
                moves.append(FileArrangementUndoItem(name: item.name, originalPosition: actual,
                    targetPosition: item.originalPosition, identity: item.identity))
            }
        }
        return moves
    }
}
