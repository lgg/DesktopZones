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
        if SMAppService.mainApp.status != .notFound {
            return Self.state(for: SMAppService.mainApp.status)
        }
        return legacyState
    }

    func performMenuAction() throws {
        if SMAppService.mainApp.status != .notFound {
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
        guard fileManager.fileExists(atPath: launchAgentURL.path) else {
            return .disabled
        }
        switch SMAppService.statusForLegacyPlist(at: launchAgentURL) {
        case .requiresApproval:
            return .requiresApproval
        case .notRegistered, .enabled, .notFound:
            return .enabled
        @unknown default:
            return .enabled
        }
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
        try data.write(to: launchAgentURL, options: .atomic)

        let domain = "gui/\(getuid())"
        let exitCode = try runLaunchctl(["bootstrap", domain, launchAgentURL.path])
        guard exitCode == 0 else {
            try? fileManager.removeItem(at: launchAgentURL)
            throw LoginItemError.launchctlFailed(exitCode)
        }
    }

    private func removeLegacyLaunchAgent() throws {
        let target = "gui/\(getuid())/\(Self.legacyLabel)"
        _ = try? runLaunchctl(["bootout", target])
        if fileManager.fileExists(atPath: launchAgentURL.path) {
            try fileManager.removeItem(at: launchAgentURL)
        }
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
                "Desktop Zones could not enable Launch at Login (launchctl status \(code))."
            }
        }
    }
}
