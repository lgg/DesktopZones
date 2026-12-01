import Darwin
import Dispatch
import Foundation
import ServiceManagement

enum LoginItemState: Equatable, Sendable {
    case disabled
    case enabled
    case requiresApproval
    case unavailable
    case updating
}

@MainActor
final class LoginItemManager {
    static let legacyLabel = "com.steven.DesktopZones.login"

    private let fileManager: FileManager
    private let appURL: URL
    private let launchAgentURL: URL
    private(set) var isUpdating = false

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
        if isUpdating { return .updating }
        // A legacy plist must not be hidden by a newly available main-app
        // service after upgrading. Resolve it first, without creating a second registration.
        if ManagedStateFile.existsOrUncertain(launchAgentURL) { return legacyState }
        if SMAppService.mainApp.status != .notFound {
            return Self.state(for: SMAppService.mainApp.status)
        }
        return legacyState
    }

    func performMenuAction(onActivityChanged: @MainActor () -> Void = {}) async throws {
        guard !isUpdating else { return }
        isUpdating = true
        onActivityChanged()
        defer { isUpdating = false; onActivityChanged() }
        if ManagedStateFile.existsOrUncertain(launchAgentURL) {
            try await performLegacyAction()
        } else if SMAppService.mainApp.status != .notFound {
            try performServiceManagementAction()
        } else {
            try await performLegacyAction()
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
        case .unavailable, .updating:
            throw LoginItemError.unavailable
        }
    }

    private func performLegacyAction() async throws {
        switch legacyState {
        case .disabled:
            try await installLegacyLaunchAgent()
        case .enabled:
            try await removeLegacyLaunchAgent()
        case .requiresApproval:
            SMAppService.openSystemSettingsLoginItems()
        case .unavailable, .updating:
            throw LoginItemError.unavailable
        }
    }

    private func installLegacyLaunchAgent() async throws {
        guard appURL.isFileURL, appURL.pathExtension == "app",
              Bundle(url: appURL)?.bundleIdentifier == "com.steven.DesktopZones",
              SMAppService.mainApp.status == .notFound else { throw LoginItemError.unavailable }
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
        guard try ManagedStateFile.read(launchAgentURL) == data else { throw LoginItemError.unavailable }
        let exitCode = try await Self.runLaunchctl(["bootstrap", domain, launchAgentURL.path])
        guard exitCode == 0 else { throw LoginItemError.launchctlFailed(exitCode) }
        guard try ManagedStateFile.read(launchAgentURL) == data else { throw LoginItemError.unavailable }
    }

    private func removeLegacyLaunchAgent() async throws {
        guard let original = try ManagedStateFile.read(launchAgentURL), Self.isOwnedLegacyPlist(original) else {
            throw LoginItemError.unavailable
        }
        let domain = "gui/\(getuid())"
        let target = "\(domain)/\(Self.legacyLabel)"
        let status = try await Self.runLaunchctl(["bootout", target])
        if status != 0 {
            // A failed bootstrap or an interruption after bootout can leave
            // our plist behind with no registered job. Never treat a generic
            // bootout failure as successful removal. Corroborate the missing
            // service in the actual GUI domain using read-only queries.
            guard Self.isMissingLegacyServiceStatus(status),
                  try ManagedStateFile.read(launchAgentURL) == original else {
                throw LoginItemError.launchctlFailed(status)
            }
            let domainStatus = try await Self.runLaunchctl(["print", domain])
            guard domainStatus == 0 else { throw LoginItemError.launchctlFailed(domainStatus) }
            let serviceStatus = try await Self.runLaunchctl(["print", target])
            guard Self.permitsLegacyPlistRemoval(bootoutStatus: status,
                domainStatus: domainStatus, serviceStatus: serviceStatus) else {
                throw LoginItemError.launchctlFailed(status)
            }
        }
        guard try ManagedStateFile.read(launchAgentURL) == original else { throw LoginItemError.unavailable }
        try fileManager.removeItem(at: launchAgentURL)
        guard !ManagedStateFile.existsOrUncertain(launchAgentURL) else { throw LoginItemError.unavailable }
    }

    // launchctl's numeric missing-service statuses are empirical, not a
    // stable ServiceManagement API. Accept only the narrowly corroborated
    // combination; unexpected macOS versions retain the plist for review.
    private static func isMissingLegacyServiceStatus(_ status: Int32) -> Bool {
        status == ESRCH || status == 113
    }

    static func permitsLegacyPlistRemoval(bootoutStatus: Int32, domainStatus: Int32? = nil,
                                          serviceStatus: Int32? = nil) -> Bool {
        bootoutStatus == 0 || (isMissingLegacyServiceStatus(bootoutStatus) &&
            domainStatus == 0 && serviceStatus == 113)
    }

    /// Keep a potentially slow launchctl operation off AppKit's main actor.
    /// No cancellation claim: the service mutation may already have occurred.
    private nonisolated static func runLaunchctl(_ arguments: [String]) async throws -> Int32 {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let result = Result<Int32, Error> {
                    let process = Process()
                    process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
                    process.arguments = arguments
                    process.standardOutput = FileHandle.nullDevice
                    process.standardError = FileHandle.nullDevice
                    try process.run()
                    process.waitUntilExit()
                    // A signal number is not a launchctl exit status.
                    guard process.terminationReason == .exit else { throw LoginItemError.unavailable }
                    return process.terminationStatus
                }
                continuation.resume(with: result)
            }
        }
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
