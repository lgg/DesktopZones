import Foundation

enum QuickHideFallback: String, CaseIterable, Sendable {
    case refuse
    case solid
}

enum QuickHideShortcut: String, CaseIterable, Sendable {
    case controlOptionH
    case controlShiftH
    case controlOptionD

    var displayName: String {
        switch self {
        case .controlOptionH: "Control–Option–H"
        case .controlShiftH: "Control–Shift–H"
        case .controlOptionD: "Control–Option–D"
        }
    }
}

@MainActor
final class GeneralSettings {
    private let defaults: UserDefaults
    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    var language: AppLanguage {
        get { defaults.string(forKey: "interface.v1.language").flatMap(AppLanguage.init(rawValue:)) ?? .system }
        set { defaults.set(newValue.rawValue, forKey: "interface.v1.language") }
    }

    var fallback: QuickHideFallback {
        get { defaults.string(forKey: "quickHide.v2.fallback").flatMap(QuickHideFallback.init(rawValue:)) ?? .refuse }
        set { defaults.set(newValue.rawValue, forKey: "quickHide.v2.fallback") }
    }

    var shortcut: QuickHideShortcut {
        get { defaults.string(forKey: "quickHide.v2.shortcut").flatMap(QuickHideShortcut.init(rawValue:)) ?? .controlOptionH }
        set { defaults.set(newValue.rawValue, forKey: "quickHide.v2.shortcut") }
    }

    var lockedDropTargets: Bool {
        get { defaults.bool(forKey: "organization.v1.lockedDropTargets") }
        set { defaults.set(newValue, forKey: "organization.v1.lockedDropTargets") }
    }

    var shortcutEnabled: Bool {
        get { defaults.bool(forKey: "quickHide.v2.shortcutEnabled") }
        set { defaults.set(newValue, forKey: "quickHide.v2.shortcutEnabled") }
    }
}
