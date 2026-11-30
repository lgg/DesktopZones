import Foundation

struct SessionVisibilityState: Equatable, Sendable {
    enum Blocker: Hashable, Sendable { case inactiveSession, systemSleep, displaySleep }
    private(set) var blockers: Set<Blocker> = []
    var visible: Bool { blockers.isEmpty }

    @discardableResult
    mutating func set(_ blocker: Blocker, active: Bool) -> Bool {
        let before = visible
        if active { blockers.insert(blocker) } else { blockers.remove(blocker) }
        return before != visible
    }
}
