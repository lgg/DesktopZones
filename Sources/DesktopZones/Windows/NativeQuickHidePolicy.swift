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
/// Recovery can retire only a byte-identical journal after the original
/// preference has been independently restored. No automatic restore occurs.
struct NativeHideJournalStore {
    let url: URL

    init(url: URL = LayoutStore.defaultStorageURL.deletingLastPathComponent()
        .appendingPathComponent("native-hide-pending.json")) {
        self.url = url
    }

    struct Pending: Equatable {
        let intent: NativeHideIntent
        let bytes: Data
    }

    var hasPending: Bool { ManagedStateFile.existsOrUncertain(url) }

    func read() throws -> Pending? {
        guard let bytes = try ManagedStateFile.read(url) else { return nil }
        guard bytes.count <= 16_384 else { throw CocoaError(.fileReadTooLarge) }
        let intent = try JSONDecoder().decode(NativeHideIntent.self, from: bytes)
        guard intent.isValid else { throw CocoaError(.fileReadCorruptFile) }
        return Pending(intent: intent, bytes: bytes)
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
        try ManagedStateFile.createExclusive(bytes, at: url)
        // If a concurrent preference change occurs, retain the journal;
        // it must not authorize any future native mutation.
        guard readCurrent() == original, try ManagedStateFile.read(url) == bytes else {
            throw CocoaError(.fileWriteUnknown)
        }
        return Pending(intent: intent, bytes: bytes)
    }

    func retireAfterManualRestoration(_ pending: Pending,
                                      readCurrent: () -> NativeHidePreferenceSnapshot) throws {
        guard pending.intent.isValid, try read() == pending,
              pending.intent.recoveryDecision(observed: readCurrent()) == .noWriteNeeded else {
            throw CocoaError(.fileWriteUnknown)
        }
        let archive = url.deletingLastPathComponent().appendingPathComponent("native-hide-resolved-\(UUID().uuidString).json")
        guard try ManagedStateFile.read(url) == pending.bytes,
              pending.intent.recoveryDecision(observed: readCurrent()) == .noWriteNeeded else {
            throw CocoaError(.fileWriteUnknown)
        }
        try FileManager.default.moveItem(at: url, to: archive)
        guard try ManagedStateFile.read(archive) == pending.bytes, !hasPending else {
            throw CocoaError(.fileWriteUnknown)
        }
    }
}
