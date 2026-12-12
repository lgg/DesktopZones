import Foundation
import CoreFoundation
import AppKit
import CoreGraphics

/// Read-only model for a possible future WindowManager backend.
/// Never conflate a missing key with an explicitly stored false value.
enum NativeHidePreferenceValue: String, Codable, Equatable, Sendable {
    case absent, shown, hidden, unsupported

    static func decode(_ raw: CFPropertyList?) -> Self {
        guard let raw else { return .absent }
        guard CFGetTypeID(raw) == CFBooleanGetTypeID(),
              let flag = raw as? Bool else { return .unsupported }
        return flag ? .hidden : .shown
    }
}

struct NativeHidePreferenceSnapshot: Codable, Equatable, Sendable {
    let anyHost: NativeHidePreferenceValue
    let currentHost: NativeHidePreferenceValue
    let effective: NativeHidePreferenceValue

    static func readForDiagnostics() -> Self {
        let domain = "com.apple.WindowManager" as CFString
        let key = "StandardHideDesktopIcons" as CFString
        return Self(
            anyHost: .decode(CFPreferencesCopyValue(key, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)),
            currentHost: .decode(CFPreferencesCopyValue(key, domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)),
            effective: .decode(CFPreferencesCopyAppValue(key, domain))
        )
    }

    var hasUnsupportedValue: Bool {
        [anyHost, currentHost, effective].contains(.unsupported)
    }

    var preparation: NativeHidePreparation {
        guard !hasUnsupportedValue else { return .unsupported }
        // Explicit current-user values must agree with the effective lookup.
        // An apparent hidden endpoint alone is not reliable provenance.
        let explicit = currentHost != .absent ? currentHost : anyHost
        guard explicit == .absent || explicit == effective else { return .unsupported }
        if effective == .hidden { return .alreadyHidden }
        // A host override or inconsistent effective value cannot safely be
        // handled by a single any-host preference mutation.
        guard currentHost == .absent, anyHost == .absent || anyHost == .shown,
              effective == .shown || (effective == .absent && anyHost == .absent) else {
            return .unsupported
        }
        return .candidate
    }
}

enum NativeHidePreparation: String, Equatable, Sendable {
    case unsupported, alreadyHidden, candidate
}

enum NativeHideRecoveryDecision: Equatable, Sendable {
    case noWriteNeeded
    case explicitRestoreCandidate(NativeHidePreferenceValue)
    case conflict
}

/// A pure decision record, NOT an enabled native backend. A future adapter
/// must persist the original state before mutation and verify visibility
/// independently. Equality is not proof of ownership: another process can
/// write the identical value. After interruption, require explicit consent.
struct NativeHideIntent: Codable, Equatable, Sendable {
    let version: Int
    let original: NativeHidePreferenceSnapshot

    init?(original: NativeHidePreferenceSnapshot) {
        guard original.preparation == .candidate else { return nil }
        self.version = 1
        self.original = original
    }

    var expectedHidden: NativeHidePreferenceSnapshot {
        NativeHidePreferenceSnapshot(anyHost: .hidden, currentHost: .absent, effective: .hidden)
    }

    var isValid: Bool { version == 1 && original.preparation == .candidate }

    func recoveryDecision(observed: NativeHidePreferenceSnapshot) -> NativeHideRecoveryDecision {
        guard isValid else { return .conflict }
        if observed == original { return .noWriteNeeded }
        if observed == expectedHidden { return .explicitRestoreCandidate(original.anyHost) }
        return .conflict
    }
}


/// These window roles are observational candidates, not a supported
/// visibility API. The policy never treats missing data as hidden icons.
struct NativeHideWindowEvidence: Equatable, Sendable {
    enum Role: String, Sendable { case finderDesktop, windowManagerCandidate, dockRevealCandidate }
    let role: Role
    let frame: CGRect
    let alpha: Double
}

enum NativeHideDisplayEvidence: String, Equatable, Sendable {
    case finderInFront, coverCandidate, revealCandidate, inconclusive
}

enum NativeHideEvidencePolicy {
    private static func validFrame(_ frame: CGRect, allowEmpty: Bool = false) -> Bool {
        !frame.isNull && !frame.isInfinite && frame.minX.isFinite && frame.minY.isFinite &&
            frame.maxX.isFinite && frame.maxY.isFinite && frame.size.width >= 0 && frame.size.height >= 0 &&
            (allowEmpty || (frame.width > 0 && frame.height > 0))
    }

    static func validDisplayFrames(_ frames: [CGRect]) -> Bool {
        guard !frames.isEmpty, frames.count <= 32,
              frames.allSatisfy({ validFrame($0) }) else { return false }
        for (index, frame) in frames.enumerated() {
            for previous in frames[..<index] {
                let overlap = frame.intersection(previous)
                if !overlap.isNull && overlap.width > 0 && overlap.height > 0 { return false }
            }
        }
        return true
    }

    static func classify(display: CGRect, windows: [NativeHideWindowEvidence]) -> NativeHideDisplayEvidence {
        guard validFrame(display), windows.allSatisfy({
            validFrame($0.frame, allowEmpty: true) && $0.alpha.isFinite && (0...1).contains($0.alpha)
        }) else { return .inconclusive }
        let visible = windows.filter { $0.alpha > 0 && !$0.frame.isEmpty && $0.frame.intersects(display) }
        func covers(_ frame: CGRect) -> Bool {
            abs(frame.minX - display.minX) <= 2 && abs(frame.minY - display.minY) <= 2 &&
                abs(frame.width - display.width) <= 2 && abs(frame.height - display.height) <= 2
        }
        if visible.contains(where: { $0.role == .dockRevealCandidate && covers($0.frame) }) {
            return .revealCandidate
        }
        guard let finder = visible.firstIndex(where: { $0.role == .finderDesktop && covers($0.frame) }) else {
            return .inconclusive
        }
        // A partial or translucent candidate does not establish a covered
        // display, even if it is ahead of the Finder desktop window.
        if visible[..<finder].contains(where: {
            $0.role == .windowManagerCandidate && covers($0.frame) && $0.alpha >= 0.99
        }) { return .coverCandidate }
        if visible[..<finder].contains(where: { $0.role == .windowManagerCandidate }) {
            return .inconclusive
        }
        return .finderInFront
    }

    static func allCovered(_ evidence: [NativeHideDisplayEvidence]) -> Bool {
        !evidence.isEmpty && evidence.allSatisfy { $0 == .coverCandidate }
    }

    /// Keep all external window identifiers, names, and titles out of the
    /// resulting report. Only known system candidate roles are retained.
    @MainActor
    static func readForDiagnostics() -> [NativeHideDisplayEvidence]? {
        let finders = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder")
            .filter { !$0.isTerminated }
        guard finders.count == 1, let finder = finders.first,
              let rows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] else { return nil }
        func displayIDs(_ screens: [NSScreen]) -> [CGDirectDisplayID]? {
            let ids = screens.compactMap { screen -> CGDirectDisplayID? in
                guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
                return CGDirectDisplayID(number.uint32Value)
            }
            guard ids.count == screens.count, Set(ids).count == ids.count else { return nil }
            return ids
        }
        guard let ids = displayIDs(NSScreen.screens) else { return nil }
        let rects = ids.map { CGDisplayBounds($0) }
        guard validDisplayFrames(rects) else { return nil }
        let desktopLayer = Int(CGWindowLevelForKey(.desktopIconWindow))
        var evidence: [NativeHideWindowEvidence] = []
        for row in rows {
            guard let pid = row[kCGWindowOwnerPID as String] as? NSNumber,
                  let layer = row[kCGWindowLayer as String] as? NSNumber else { return nil }
            let owner = row[kCGWindowOwnerName as String] as? String
            let role: NativeHideWindowEvidence.Role
            if pid.int32Value == finder.processIdentifier && layer.intValue == desktopLayer { role = .finderDesktop }
            else if owner == "WindowManager" && layer.intValue == desktopLayer { role = .windowManagerCandidate }
            else if owner == "Dock" && layer.intValue == 18 { role = .dockRevealCandidate }
            else { continue }
            guard let bounds = row[kCGWindowBounds as String] as? [String: Any],
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  !frame.isNull, !frame.isInfinite,
                  let alpha = row[kCGWindowAlpha as String] as? NSNumber,
                  alpha.doubleValue.isFinite else { return nil }
            evidence.append(NativeHideWindowEvidence(role: role, frame: frame, alpha: alpha.doubleValue))
        }
        guard NSRunningApplication(processIdentifier: finder.processIdentifier)?.isTerminated == false,
              displayIDs(NSScreen.screens) == ids,
              ids.map({ CGDisplayBounds($0) }) == rects else { return nil }
        return rects.map { classify(display: $0, windows: evidence) }
    }
}

/// Storage for an eventual explicitly enabled native backend. At present no
/// production code publishes an intent or writes a system preference.
/// The manual review UI can retire only a byte-identical journal after the
/// original preference is observed and the user confirms visible icons.
/// No automatic restore occurs; the journal alone cannot prove visibility.
struct NativeHideJournalStore {
    let url: URL

    init(url: URL = LayoutStore.defaultStorageURL.deletingLastPathComponent()
        .appendingPathComponent("native-hide-pending.json")) {
        self.url = url
    }

    struct Pending: Equatable {
        let intent: NativeHideIntent
        let bytes: Data
        // Pure transition-model fixtures have no persisted endpoint and
        // cannot authorize archive of a live journal.
        let endpoint: ManagedStateFile.EndpointSnapshot?

        init(intent: NativeHideIntent, bytes: Data, endpoint: ManagedStateFile.EndpointSnapshot? = nil) {
            self.intent = intent
            self.bytes = bytes
            self.endpoint = endpoint
        }
    }

    var hasPending: Bool { ManagedStateFile.existsOrUncertain(url) }

    func read() throws -> Pending? {
        let endpoint = try ManagedStateFile.captureEndpoint(at: url)
        guard let bytes = endpoint.bytes else { return nil }
        guard bytes.count <= 16_384 else { throw CocoaError(.fileReadTooLarge) }
        let intent = try JSONDecoder().decode(NativeHideIntent.self, from: bytes)
        guard intent.isValid else { throw CocoaError(.fileReadCorruptFile) }
        return Pending(intent: intent, bytes: bytes, endpoint: endpoint)
    }

    func prepare(original: NativeHidePreferenceSnapshot,
                 readCurrent: () -> NativeHidePreferenceSnapshot) throws -> Pending {
        guard let intent = NativeHideIntent(original: original), readCurrent() == original else {
            throw CocoaError(.fileWriteUnknown)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let bytes = try encoder.encode(intent)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard readCurrent() == original else { throw CocoaError(.fileWriteUnknown) }
        let prepared = try ManagedStateFile.prepareExclusive(bytes, at: url)
        defer { ManagedStateFile.discardPrepared(prepared) }
        try ManagedStateFile.publishExclusive(prepared)
        let version = try ManagedStateFile.verifyExclusive(prepared)
        let endpoint = ManagedStateFile.EndpointSnapshot(destination: url.standardizedFileURL, bytes: bytes, version: version)
        // If a concurrent preference or file change occurs, retain the journal;
        // it must not authorize any future native mutation.
        guard readCurrent() == original else { throw CocoaError(.fileWriteUnknown) }
        try endpoint.requireCurrent(at: url)
        return Pending(intent: intent, bytes: bytes, endpoint: endpoint)
    }

    func retireAfterManualRestoration(_ pending: Pending,
                                      validateContext: () throws -> Void = {},
                                      readCurrent: () -> NativeHidePreferenceSnapshot) throws {
        try validateContext()
        guard pending.intent.isValid, let endpoint = pending.endpoint,
              endpoint.bytes == pending.bytes, try read() == pending,
              pending.intent.recoveryDecision(observed: readCurrent()) == .noWriteNeeded else {
            throw CocoaError(.fileWriteUnknown)
        }
        let archive = url.deletingLastPathComponent().appendingPathComponent("native-hide-resolved-\(UUID().uuidString).json")
        try ManagedStateFile.archive(url, to: archive, expected: pending.bytes) {
            try validateContext()
            guard pending.intent.recoveryDecision(observed: readCurrent()) == .noWriteNeeded else {
                throw CocoaError(.fileWriteUnknown)
            }
            try endpoint.requireCurrent(at: url)
        }
    }
}


/// An independent, verified visibility observation supplied by a future
/// native adapter. Window-list heuristics and the preference value itself
/// MUST NOT be converted into a verified state.
enum NativeHideVerifiedVisibility: Equatable, Sendable {
    case visible, hidden, unknown
}

struct NativeHideTransitionObservation: Equatable, Sendable {
    let preferences: NativeHidePreferenceSnapshot
    let topology: LayoutTopology
    let finderPID: Int32
    let visibility: [String: NativeHideVerifiedVisibility]

    var isValid: Bool {
        finderPID > 0 && FinderCoordinateMapper.validatedFrames(for: topology) != nil &&
            Set(visibility.keys) == topology.displayIDs
    }

    func all(_ expected: NativeHideVerifiedVisibility) -> Bool {
        expected != .unknown && isValid && visibility.values.allSatisfy { $0 == expected }
    }
}

/// Source-only transaction state machine. It issues conditional *requests*
/// to a future adapter, not system preference writes. There is deliberately
/// no live adapter, timer, watchdog, or integration into QuickHideController.
/// The caller must persist the journal before creation and revalidate the
/// returned expected preference and exact journal immediately before a write.
/// Independent processes can write an identical value: this model is not
/// proof of exclusive ownership, nor a cross-process compare-and-swap.
struct NativeHideTransitionSession {
    enum Phase: Equatable {
        case prepared, awaitingHide, hidden, awaitingRestore, restored, recoveryRequired
    }

    struct WriteRequest: Equatable {
        let expected: NativeHidePreferenceSnapshot
        let anyHostValue: NativeHidePreferenceValue
        let journalBytes: Data
        let topology: LayoutTopology
        let finderPID: Int32
        let issuedAt: TimeInterval
        let expiresAt: TimeInterval
        let id: UUID

        func matches(_ observation: NativeHideTransitionObservation, journal: Data?, now: TimeInterval) -> Bool {
            observation.isValid && observation.topology == topology && observation.finderPID == finderPID &&
                observation.preferences == expected && journal == journalBytes &&
                now.isFinite && now >= issuedAt && now <= expiresAt &&
                (anyHostValue != .hidden || observation.all(.visible))
        }
    }

    let pending: NativeHideJournalStore.Pending
    private let topology: LayoutTopology
    private let finderPID: Int32
    private(set) var phase: Phase = .prepared
    private var deadline: TimeInterval?
    private var lastTime: TimeInterval
    private var hideDispatched = false
    private var pendingDispatch: WriteRequest?
    private var environmentInvalidated = false

    init?(pending: NativeHideJournalStore.Pending, initial: NativeHideTransitionObservation,
          now: TimeInterval) {
        guard now.isFinite, now >= 0, pending.intent.isValid,
              pending.bytes.count <= 16_384,
              (try? JSONDecoder().decode(NativeHideIntent.self, from: pending.bytes)) == pending.intent,
              initial.preferences == pending.intent.original, initial.all(.visible) else { return nil }
        self.pending = pending
        topology = initial.topology
        finderPID = initial.finderPID
        lastTime = now
    }

    private func matchesEnvironment(_ observation: NativeHideTransitionObservation, journalBytes: Data?) -> Bool {
        journalBytes == pending.bytes && observation.isValid &&
            observation.topology == topology && observation.finderPID == finderPID
    }

    private mutating func acceptTime(_ now: TimeInterval) -> Bool {
        guard now.isFinite, now >= lastTime else { return false }
        lastTime = now
        return true
    }

    private mutating func setDeadline(now: TimeInterval, timeout: TimeInterval) -> Bool {
        guard timeout.isFinite, (0.1...30).contains(timeout), acceptTime(now),
              (now + timeout).isFinite else { return false }
        deadline = now + timeout
        return true
    }

    mutating func requireRecovery() {
        phase = .recoveryRequired
        deadline = nil
        pendingDispatch = nil
    }

    /// The future adapter must serialize this session on a single owner and
    /// consume the current request immediately before its write. A returned
    /// request alone is not permission to write or evidence of dispatch.
    /// This is a one-shot in-process gate, not a system-level CAS.
    mutating func consumeForDispatch(_ request: WriteRequest, observed: NativeHideTransitionObservation,
                                      journalBytes: Data?, now: TimeInterval) -> Bool {
        guard pendingDispatch == request,
              phase == .awaitingHide || phase == .awaitingRestore else { return false }
        guard matchesEnvironment(observed, journalBytes: journalBytes) else {
            environmentInvalidated = true
            requireRecovery()
            return false
        }
        guard request.matches(observed, journal: journalBytes, now: now), acceptTime(now) else {
            requireRecovery()
            return false
        }
        pendingDispatch = nil
        if phase == .awaitingHide { hideDispatched = true }
        return true
    }

    /// The initial preference and independently visible desktop must still
    /// match. A request can be issued only once for this phase.
    mutating func authorizeHide(confirmed: Bool, observed: NativeHideTransitionObservation,
                                journalBytes: Data?, now: TimeInterval,
                                timeout: TimeInterval = 5) -> WriteRequest? {
        guard confirmed, phase == .prepared else { return nil }
        guard matchesEnvironment(observed, journalBytes: journalBytes),
              observed.preferences == pending.intent.original, observed.all(.visible),
              setDeadline(now: now, timeout: timeout) else {
            requireRecovery()
            return nil
        }
        guard let deadline else { requireRecovery(); return nil }
        phase = .awaitingHide
        let request = WriteRequest(expected: pending.intent.original, anyHostValue: .hidden, journalBytes: pending.bytes,
            topology: topology, finderPID: finderPID, issuedAt: now, expiresAt: deadline, id: UUID())
        pendingDispatch = request
        return request
    }

    /// Only known endpoint values (or effective-value propagation lag) may
    /// be observed during a transition. A host override is never accepted.
    private func isPlausibleTransition(_ value: NativeHidePreferenceSnapshot) -> Bool {
        let original = pending.intent.original
        let hidden = pending.intent.expectedHidden
        return !value.hasUnsupportedValue && value.currentHost == original.currentHost &&
            (value.anyHost == original.anyHost || value.anyHost == hidden.anyHost) &&
            (value.effective == original.effective || value.effective == hidden.effective)
    }

    /// Advance from fresh observations; never poll indefinitely or retry a
    /// preference write on timeout. A partially covered desktop is not success.
    @discardableResult
    mutating func observe(_ observed: NativeHideTransitionObservation, journalBytes: Data?,
                          now: TimeInterval) -> Phase {
        guard matchesEnvironment(observed, journalBytes: journalBytes) else {
            environmentInvalidated = true
            requireRecovery()
            return phase
        }
        guard phase != .recoveryRequired else { return phase }
        guard acceptTime(now) else {
            requireRecovery()
            return phase
        }
        if let request = pendingDispatch {
            // An endpoint reached before the adapter consumes the request
            // may be an independent change. Never claim it as our result.
            if !request.matches(observed, journal: journalBytes, now: now) { requireRecovery() }
            return phase
        }
        switch phase {
        case .prepared:
            if observed.preferences != pending.intent.original || !observed.all(.visible) { requireRecovery() }
        case .awaitingHide, .awaitingRestore:
            guard let deadline, now <= deadline, isPlausibleTransition(observed.preferences) else {
                requireRecovery()
                return phase
            }
            if phase == .awaitingHide, observed.preferences == pending.intent.expectedHidden, observed.all(.hidden) {
                phase = .hidden
                self.deadline = nil
            } else if phase == .awaitingRestore, observed.preferences == pending.intent.original, observed.all(.visible) {
                phase = .restored
                hideDispatched = false
                self.deadline = nil
            }
        case .hidden:
            // Show Desktop, Stage Manager or an external preference change
            // can invalidate a previously verified hidden state.
            if observed.preferences != pending.intent.expectedHidden || !observed.all(.hidden) { requireRecovery() }
        case .restored:
            if observed.preferences != pending.intent.original || !observed.all(.visible) { requireRecovery() }
        case .recoveryRequired: break
        }
        return phase
    }

    /// Restoration requires explicit intent and the exact hidden endpoint.
    /// A failed hide with partially visible icons can be restored by a new
    /// explicit action, but never automatically retried or overwritten.
    mutating func authorizeRestore(confirmed: Bool, observed: NativeHideTransitionObservation,
                                   journalBytes: Data?, now: TimeInterval,
                                   timeout: TimeInterval = 5) -> WriteRequest? {
        // A prepared but unconsumed request establishes no ownership.
        // A completed restore or invalidated environment also cannot be
        // used to overwrite a subsequent independent hide.
        guard confirmed, hideDispatched, !environmentInvalidated,
              [.hidden, .awaitingHide, .recoveryRequired].contains(phase) else { return nil }
        guard matchesEnvironment(observed, journalBytes: journalBytes) else {
            environmentInvalidated = true
            requireRecovery()
            return nil
        }
        guard observed.preferences == pending.intent.expectedHidden,
              setDeadline(now: now, timeout: timeout) else {
            requireRecovery()
            return nil
        }
        guard let deadline else { requireRecovery(); return nil }
        phase = .awaitingRestore
        let request = WriteRequest(expected: pending.intent.expectedHidden,
            anyHostValue: pending.intent.original.anyHost, journalBytes: pending.bytes,
            topology: topology, finderPID: finderPID, issuedAt: now, expiresAt: deadline, id: UUID())
        pendingDispatch = request
        return request
    }

    /// The journal store must still check exact bytes and the original
    /// preference when actually retiring the intent. No preference write
    /// is authorized by this predicate.
    mutating func canRetire(observed: NativeHideTransitionObservation, journalBytes: Data?,
                            now: TimeInterval) -> Bool {
        guard phase == .restored else { return false }
        return observe(observed, journalBytes: journalBytes, now: now) == .restored
    }
}
