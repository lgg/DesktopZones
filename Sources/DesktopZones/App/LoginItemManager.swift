import Darwin
import Dispatch
import Foundation
import ServiceManagement

enum LoginItemState: Equatable, Sendable {
    case disabled
    case enabled
    case requiresApproval
    case legacyNeedsCleanup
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
    private var legacyOutcomeUncertain = false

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
        if legacyOutcomeUncertain { return .unavailable }
        // A legacy plist must not be hidden by a newly available main-app
        // service after upgrading. Resolve it first, without creating a second registration.
        if ManagedStateFile.existsOrUncertain(launchAgentURL) { return legacyState }
        if SMAppService.mainApp.status != .notFound {
            return Self.state(for: SMAppService.mainApp.status)
        }
        return legacyState
    }

    func performMenuAction(onActivityChanged: @MainActor () -> Void = {}) async throws {
        guard !isUpdating, !legacyOutcomeUncertain else { throw LoginItemError.unavailable }
        isUpdating = true
        onActivityChanged()
        defer { isUpdating = false; onActivityChanged() }
        do {
            if ManagedStateFile.existsOrUncertain(launchAgentURL) {
                try await performLegacyAction()
            } else if SMAppService.mainApp.status != .notFound {
                try performServiceManagementAction()
            } else {
                try await performLegacyAction()
            }
        } catch LoginItemError.timedOut {
            // A timed-out service operation may already have reached launchd.
            // Retain its plist and refuse further changes in this process.
            legacyOutcomeUncertain = true
            throw LoginItemError.timedOut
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
        return Self.legacyState(for: SMAppService.statusForLegacyPlist(at: launchAgentURL))
    }

    static func legacyState(for status: SMAppService.Status) -> LoginItemState {
        switch status {
        case .requiresApproval: return .requiresApproval
        case .enabled: return .enabled
        case .notRegistered, .notFound: return .legacyNeedsCleanup
        @unknown default: return .unavailable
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
        case .unavailable, .updating, .legacyNeedsCleanup:
            throw LoginItemError.unavailable
        }
    }

    private func performLegacyAction() async throws {
        switch legacyState {
        case .disabled:
            try await installLegacyLaunchAgent()
        case .enabled, .legacyNeedsCleanup:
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
        let prepared = try ManagedStateFile.prepareExclusive(data, at: launchAgentURL)
        defer { ManagedStateFile.discardPrepared(prepared) }
        try ManagedStateFile.publishExclusive(prepared)
        let version = try ManagedStateFile.verifyExclusive(prepared)
        let domain = "gui/\(getuid())"
        // A failed bootstrap may have partially registered the job. Keep the
        // exact plist for diagnosis rather than deleting uncertain state.
        try ManagedStateFile.requireOwnedVersion(version, at: launchAgentURL, bytes: data)
        do {
            let exitCode = try await Self.runLaunchctl(["bootstrap", domain, launchAgentURL.path])
            try ManagedStateFile.requireOwnedVersion(version, at: launchAgentURL, bytes: data)
            guard exitCode == 0 else { throw LoginItemError.launchctlFailed(exitCode) }
        } catch {
            // launchd may already have consumed the original file. Do not
            // register or remove a replacement in this process.
            legacyOutcomeUncertain = true
            throw error
        }
    }

    // Inject only the process transport for deterministic service-race tests.
    func removeLegacyLaunchAgent(run injected: (@MainActor ([String]) async throws -> Int32)? = nil) async throws {
        guard !legacyOutcomeUncertain else { throw LoginItemError.unavailable }
        let run: @MainActor ([String]) async throws -> Int32 = injected ?? { try await Self.runLaunchctl($0) }
        let version = try ManagedStateFile.ownedVersion(at: launchAgentURL)
        guard let original = try ManagedStateFile.read(launchAgentURL), Self.isOwnedLegacyPlist(original) else {
            throw LoginItemError.unavailable
        }
        let domain = "gui/\(getuid())"
        let target = "\(domain)/\(Self.legacyLabel)"
        try ManagedStateFile.requireOwnedVersion(version, at: launchAgentURL, bytes: original)
        do {
            let status = try await run(["bootout", target])
            try ManagedStateFile.requireOwnedVersion(version, at: launchAgentURL, bytes: original)
            if status != 0 {
                // A failed bootstrap or an interruption after bootout can leave
                // our plist behind with no registered job. Never treat a generic
                // bootout failure as successful removal. Corroborate the missing
                // service in the actual GUI domain using read-only queries.
                guard Self.isMissingLegacyServiceStatus(status) else {
                    throw LoginItemError.launchctlFailed(status)
                }
                let domainStatus = try await run(["print", domain])
                try ManagedStateFile.requireOwnedVersion(version, at: launchAgentURL, bytes: original)
                guard domainStatus == 0 else { throw LoginItemError.launchctlFailed(domainStatus) }
                let serviceStatus = try await run(["print", target])
                guard Self.permitsLegacyPlistRemoval(bootoutStatus: status,
                    domainStatus: domainStatus, serviceStatus: serviceStatus) else {
                    throw LoginItemError.launchctlFailed(status)
                }
            }
            try ManagedStateFile.unlinkOwned(version, at: launchAgentURL, bytes: original)
        } catch {
            // Once bootout is dispatched, any failed verification or cleanup
            // leaves service ownership uncertain until the next process.
            legacyOutcomeUncertain = true
            throw error
        }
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

    private nonisolated static func runLaunchctl(_ arguments: [String]) async throws -> Int32 {
        do {
            return try await BoundedLoginProcess.run(executable: URL(fileURLWithPath: "/bin/launchctl"),
                arguments: arguments, timeout: 10)
        } catch BoundedLoginProcess.Failure.timedOut {
            throw LoginItemError.timedOut
        } catch BoundedLoginProcess.Failure.abnormalExit {
            throw LoginItemError.timedOut
        }
    }

    private enum LoginItemError: LocalizedError {
        case unavailable
        case timedOut
        case launchctlFailed(Int32)

        var errorDescription: String? {
            switch self {
            case .unavailable:
                "Launch at Login is unavailable for this copy of Desktop Zones."
            case .timedOut:
                "Launch at Login did not finish normally. Its state may have changed; check System Settings and restart Desktop Zones before retrying."
            case let .launchctlFailed(code):
                "Desktop Zones could not change Launch at Login (launchctl status \(code))."
            }
        }
    }
}

enum BoundedLoginProcess {
    enum Failure: Error, Equatable { case invalidTimeout, timedOut, abnormalExit }

    static func run(executable: URL, arguments: [String], timeout: TimeInterval) async throws -> Int32 {
        guard timeout.isFinite, timeout > 0, timeout <= 60 else { throw Failure.invalidTimeout }
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let result = Result<Int32, Error> {
                    let process = Process()
                    let terminated = DispatchSemaphore(value: 0)
                    process.executableURL = executable
                    process.arguments = arguments
                    process.standardInput = FileHandle.nullDevice
                    process.standardOutput = FileHandle.nullDevice
                    process.standardError = FileHandle.nullDevice
                    process.terminationHandler = { _ in terminated.signal() }
                    try process.run()
                    guard terminated.wait(timeout: .now() + timeout) == .success else {
                        if process.isRunning { process.terminate() }
                        // A timeout is never a successful service mutation, even if
                        // the child exits during the bounded termination grace period.
                        _ = terminated.wait(timeout: .now() + 1)
                        throw Failure.timedOut
                    }
                    guard process.terminationReason == .exit else { throw Failure.abnormalExit }
                    return process.terminationStatus
                }
                continuation.resume(with: result)
            }
        }
    }
}
