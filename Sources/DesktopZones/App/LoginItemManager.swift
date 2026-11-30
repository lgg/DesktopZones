import Darwin
import Foundation
import ServiceManagement

enum LoginItemState: Equatable, Sendable {
    case disabled
    case enabled
    case requiresApproval
    case unavailable
}

@MainActor
final class LoginItemManager {
    static let legacyLabel = "com.steven.DesktopZones.login"

    private let fileManager: FileManager
    private let appURL: URL
    private let launchAgentURL: URL

    init(
        fileManager: FileManager = .default,
        appURL: URL = Bundle.main.bundleURL,
        launchAgentURL: URL? = nil
    ) {
        self.fileManager = fileManager
        self.appURL = appURL
        self.launchAgentURL = launchAgentURL
            ?? fileManager.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
                .appendingPathComponent("\(Self.legacyLabel).plist")
    }

    var state: LoginItemState {
        // A legacy plist must not be hidden by a newly available main-app
        // service after upgrading. Resolve it first, without creating a second registration.
        if ManagedStateFile.existsOrUncertain(launchAgentURL) { return legacyState }
        if SMAppService.mainApp.status != .notFound {
            return Self.state(for: SMAppService.mainApp.status)
        }
        return legacyState
    }

    func performMenuAction() throws {
        if ManagedStateFile.existsOrUncertain(launchAgentURL) {
            try performLegacyAction()
        } else if SMAppService.mainApp.status != .notFound {
            try performServiceManagementAction()
        } else {
            try performLegacyAction()
        }
    }

    static func launchAgentPropertyList(appURL: URL) -> [String: Any] {
        [
            "Label": legacyLabel,
            "ProgramArguments": [
                "/usr/bin/open",
                "-gja",
                appURL.path,
            ],
            "RunAtLoad": true,
            "LimitLoadToSessionType": "Aqua",
            "AssociatedBundleIdentifiers": ["com.steven.DesktopZones"],
        ]
    }

    private var legacyState: LoginItemState {
        guard ManagedStateFile.existsOrUncertain(launchAgentURL) else { return .disabled }
        guard let bytes = try? ManagedStateFile.read(launchAgentURL), Self.isOwnedLegacyPlist(bytes) else {
            return .unavailable
        }
        switch SMAppService.statusForLegacyPlist(at: launchAgentURL) {
        case .requiresApproval:
            return .requiresApproval
        case .notRegistered, .enabled, .notFound:
            return .enabled
        @unknown default:
            return .unavailable
        }
    }

    static func isOwnedLegacyPlist(_ bytes: Data) -> Bool {
        guard let plist = (try? PropertyListSerialization.propertyList(from: bytes, options: [], format: nil)) as? [String: Any],
              let args = plist["ProgramArguments"] as? [String], args.count == 3,
              args[0] == "/usr/bin/open", args[1] == "-gja",
              args[2].hasPrefix("/"), args[2].hasSuffix(".app") else { return false }
        let expected = launchAgentPropertyList(appURL: URL(fileURLWithPath: args[2]))
        return NSDictionary(dictionary: plist).isEqual(to: expected)
    }

    private static func state(for status: SMAppService.Status) -> LoginItemState {
        switch status {
        case .notRegistered: .disabled
        case .enabled: .enabled
        case .requiresApproval: .requiresApproval
        case .notFound: .unavailable
        @unknown default: .unavailable
        }
    }

    private func performServiceManagementAction() throws {
        switch Self.state(for: SMAppService.mainApp.status) {
        case .enabled:
            try SMAppService.mainApp.unregister()
        case .disabled:
            try SMAppService.mainApp.register()
        case .requiresApproval:
            SMAppService.openSystemSettingsLoginItems()
        case .unavailable:
            throw LoginItemError.unavailable
        }
    }

    private func performLegacyAction() throws {
        switch legacyState {
        case .disabled:
            try installLegacyLaunchAgent()
        case .enabled:
            try removeLegacyLaunchAgent()
        case .requiresApproval:
            SMAppService.openSystemSettingsLoginItems()
        case .unavailable:
            throw LoginItemError.unavailable
        }
    }

    private func installLegacyLaunchAgent() throws {
        let directory = launchAgentURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try PropertyListSerialization.data(
            fromPropertyList: Self.launchAgentPropertyList(appURL: appURL),
            format: .xml,
            options: 0
        )
        try ManagedStateFile.createExclusive(data, at: launchAgentURL)
        let domain = "gui/\(getuid())"
        // A failed bootstrap may have partially registered the job. Keep the
        // exact plist for diagnosis rather than deleting uncertain state.
        let exitCode = try runLaunchctl(["bootstrap", domain, launchAgentURL.path])
        guard exitCode == 0 else { throw LoginItemError.launchctlFailed(exitCode) }
    }

    private func removeLegacyLaunchAgent() throws {
        guard let original = try ManagedStateFile.read(launchAgentURL), Self.isOwnedLegacyPlist(original) else {
            throw LoginItemError.unavailable
        }
        let target = "gui/\(getuid())/\(Self.legacyLabel)"
        let status = try runLaunchctl(["bootout", target])
        guard status == 0 else { throw LoginItemError.launchctlFailed(status) }
        guard try ManagedStateFile.read(launchAgentURL) == original else { throw LoginItemError.unavailable }
        try fileManager.removeItem(at: launchAgentURL)
    }

    private func runLaunchctl(_ arguments: [String]) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }

    private enum LoginItemError: LocalizedError {
        case unavailable
        case launchctlFailed(Int32)

        var errorDescription: String? {
            switch self {
            case .unavailable:
                "Launch at Login is unavailable for this copy of Desktop Zones."
            case let .launchctlFailed(code):
                "Desktop Zones could not change Launch at Login (launchctl status \(code))."
            }
        }
    }
}
