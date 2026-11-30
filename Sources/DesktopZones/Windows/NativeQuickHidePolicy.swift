import Foundation
import CoreFoundation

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
