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


/// Pure decision for every AppKit quit request. In-flight Finder/launchctl
/// calls are not assumed cancellable merely because termination was requested.
enum TerminationSafetyPolicy {
    enum Decision: Equatable { case waitForModal, waitForLogin, cancelFinderAndWait, checkLayout }

    static func decision(modal: Bool, updatingLogin: Bool, activeFinder: Bool) -> Decision {
        if modal { return .waitForModal }
        if updatingLogin { return .waitForLogin }
        if activeFinder { return .cancelFinderAndWait }
        return .checkLayout
    }
}

/// Opening a modal or changing the organization context while another
/// Finder operation is active can invalidate a published transaction.
/// Explicit Cancel/restore actions have their own, separate admission.
enum ManualCommandPolicy {
    static func canStart(visible: Bool, dropQueued: Bool, modal: Bool, finderActive: Bool,
                         loginUpdating: Bool) -> Bool {
        visible && !dropQueued && !modal && !finderActive && !loginUpdating
    }

    static func consentStillCurrent(captured: UInt64, current: UInt64, allowed: Bool) -> Bool {
        captured == current && allowed
    }
}

/// Automatic profile restore is independent of the optional Finder feature.
/// Use one predicate both when scheduling and when actually restoring.
enum AutomaticProfilePolicy {
    // A conflicting command may finish before an old catalog reader drains.
    // Retry only for new external context, never for a cancellation with the
    // same generation and topology. The caller still checks pending topology
    // and current admission, including precedence of explicit layout changes.
    static func shouldReconsiderAfterRead(topologyChanged: Bool, generationChanged: Bool) -> Bool {
        topologyChanged || generationChanged
    }

    static func canRestore(manualAllowed: Bool, locked: Bool, sessionVisible: Bool,
                           finderBusy: Bool?, recoveryPending: Bool?,
                           quickHidden: Bool, dragTracking: Bool) -> Bool {
        manualAllowed && locked && sessionVisible && finderBusy != true &&
            recoveryPending != true && !quickHidden && !dragTracking
    }
}
