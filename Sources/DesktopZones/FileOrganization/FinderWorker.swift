import AppKit
import Darwin
import Dispatch
import Foundation

struct FinderWriteRequest: Codable, Sendable {
    let action: String
    let items: [FileArrangementUndoItem]
    let expectedURLs: [String: String]
    let metrics: FinderIconMetrics
    let topology: LayoutTopology
    let finderPID: pid_t
    let journalDigest: Data
    let journalVersion: ManagedStateFile.OwnedFileVersion

    @MainActor
    func validateItem(_ item: FileArrangementUndoItem, journalVersion: ManagedStateFile.OwnedFileVersion) throws {
        let pendingURL = FileArrangementExecutor.defaultUndoURL.deletingLastPathComponent()
            .appendingPathComponent("file-organization-pending.json")
        // The entire digest is checked before and after the batch. The exact
        // inode/version captured around the initial digest is checked per item.
        guard try ManagedStateFile.ownedVersion(at: pendingURL) == journalVersion else {
            throw FileOrganizationError.invalidUndoSnapshot
        }
        let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        guard DisplayIdentity.topology == topology, try FinderMembershipService.runningFinderPID() == finderPID,
              FinderDesktopPreferenceEvidence.read() == .compatible,
              let raw = expectedURLs[item.name],
              FinderMembershipService.directDesktopURL(raw, name: item.name, desktop: desktop),
              let identity = item.identity, try PersistentMembershipStore().identity(for: item.name) == identity else {
            throw PersistentMembershipError.conflict(["Finder item identity or context changed."])
        }
    }

    @MainActor
    func validate(checkLive: Bool = true) throws {
        guard ["ARRANGE", "UNDO", "RECOVER"].contains(action),
              (1...4096).contains(items.count), metrics.supportsCoordinateWrites,
              topology.isValid, finderPID > 0, journalDigest.count == 32,
              FileMembershipSnapshot.unambiguousNames(items.map(\.name)),
              Set(expectedURLs.keys) == Set(items.map(\.name)) else {
            throw FileOrganizationError.invalidUndoSnapshot
        }
        let pendingURL = FileArrangementExecutor.defaultUndoURL.deletingLastPathComponent()
            .appendingPathComponent("file-organization-pending.json")
        guard try ManagedStateFile.ownedVersion(at: pendingURL) == journalVersion,
              let bytes = try ManagedStateFile.read(pendingURL),
              PendingFinderTransaction.digest(bytes) == journalDigest,
              try ManagedStateFile.ownedVersion(at: pendingURL) == journalVersion else {
            throw FileOrganizationError.invalidUndoSnapshot
        }
        let journal = try JSONDecoder().decode(PendingFinderTransaction.self, from: bytes)
        guard journal.isValid, journal.document.topology == topology,
              journal.document.iconMetrics == nil || journal.document.iconMetrics == metrics else {
            throw FileOrganizationError.invalidUndoSnapshot
        }
        if action == "RECOVER" {
            let recorded = Dictionary(uniqueKeysWithValues: journal.document.items.map { ($0.name, $0) })
            guard Set(recorded.keys) == Set(items.map(\.name)), items.allSatisfy({ item in
                guard let original = recorded[item.name] else { return false }
                return item.identity == original.identity && item.targetPosition == original.originalPosition &&
                    (item.originalPosition == original.originalPosition || item.originalPosition == original.targetPosition)
            }) else { throw FileOrganizationError.invalidUndoSnapshot }
        } else {
            guard journal.action == action, journal.document.items == items else {
                throw FileOrganizationError.invalidUndoSnapshot
            }
        }
        guard checkLive else { return }
        guard DisplayIdentity.topology == topology, try FinderMembershipService.runningFinderPID() == finderPID,
              FinderDesktopPreferenceEvidence.read() == .compatible else {
            throw PersistentMembershipError.conflict(["Finder display or view configuration changed."])
        }
        let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        let store = PersistentMembershipStore()
        for item in items {
            guard let identity = item.identity, try store.identity(for: item.name) == identity,
                  let raw = expectedURLs[item.name],
                  FinderMembershipService.directDesktopURL(raw, name: item.name, desktop: desktop) else {
                throw PersistentMembershipError.conflict(["Finder item identity or URL changed."])
            }
        }
    }
}

enum FinderWorkerOperation: Codable, Sendable {
    case probe
    case scan(zones: [Zone], includeSelection: Bool, nativeDragCompletion: Bool, finderPID: pid_t)
    case write(FinderWriteRequest)

    var writes: Bool { if case .write = self { return true }; return false }
}

enum FinderWorkerResponse: Codable, Sendable {
    case probe
    case snapshot(FileMembershipSnapshot)
    case positions([FinderDesktopEntry])
    case failed(message: String, number: Int?)
}

/// Bind cleanup and result admission to the private directory originally created
/// by the parent. Never recursively remove a path that may have been replaced.
struct FinderWorkerDirectory: Sendable {
    let url: URL
    private let device: Int64
    private let inode: UInt64

    init?(_ url: URL) {
        var info = stat()
        guard lstat(url.path, &info) == 0,
              (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR),
              info.st_uid == geteuid(), info.st_mode & mode_t(S_IRWXG | S_IRWXO) == 0 else { return nil }
        self.url = url
        device = Int64(info.st_dev)
        inode = UInt64(info.st_ino)
    }

    private func matches(_ info: stat) -> Bool {
        Int64(info.st_dev) == device && UInt64(info.st_ino) == inode &&
            (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR) &&
            info.st_uid == geteuid() && info.st_mode & mode_t(S_IRWXG | S_IRWXO) == 0
    }

    func isCurrent() -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0 && matches(info)
    }

    @discardableResult
    func cleanup() -> Bool {
        let fd = Darwin.open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return false }
        defer { Darwin.close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, matches(info), isCurrent() else { return false }
        // Only the two protocol files may be removed, using the opened
        // directory rather than a path that could have changed.
        for name in ["request.json", "result.json"] {
            var entry = stat()
            if fstatat(fd, name, &entry, AT_SYMLINK_NOFOLLOW) != 0 {
                guard errno == ENOENT else { return false }
                continue
            }
            guard (entry.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
                  entry.st_uid == geteuid(), entry.st_nlink == 1 else { return false }
            guard unlinkat(fd, name, 0) == 0 else { return false }
        }
        // rmdir refuses nonempty directories, preserving unexpected contents.
        guard isCurrent() else { return false }
        return Darwin.rmdir(url.path) == 0
    }
}

@MainActor
enum FinderWorker {
    private static let argument = "--desktopzones-finder-worker"
    private static let readyByte = Data([0x52])
    private static let permitByte = Data([0xA5])
    private nonisolated static let queue = DispatchQueue(label: "com.steven.DesktopZones.finder-worker", qos: .userInitiated)
    private static var running = false
    private static var activeWrites = false
    private static var cancelled = false
    private static var permitGranted = false
    static let leaseIdentifier = SingleInstanceGuard.finderWorkerIdentifier
    private static var active: Session?
    private static var undrained: Session?

    private struct Request: Codable, Sendable {
        let parent: pid_t
        let operation: FinderWorkerOperation
    }

    private struct Session: Sendable {
        let directory: FinderWorkerDirectory
        let process: Process
        let permit: FileHandle
        let readiness: FileHandle
        let terminated: DispatchSemaphore
    }

    private enum WaitOutcome: Sendable { case exited, timedOut, undrained }
    private enum ReadyOutcome: Sendable, Equatable { case ready, ended, timedOut }

    static var isDrained: Bool {
        guard !running, undrained?.process.isRunning != true,
              let lease = SingleInstanceGuard.acquire(identifier: leaseIdentifier) else { return false }
        return withExtendedLifetime(lease) { true }
    }

    static func cancelActiveWrite() {
        guard activeWrites, !cancelled else { return }
        cancelled = true
        // Before dispatch, let the worker prove denial by observing EOF.
        // After dispatch, termination may stop subsequent events, not recall an event already sent.
        if permitGranted, let active, active.process.isRunning { active.process.terminate() }
    }

    static func run(_ operation: FinderWorkerOperation,
                    authorize: @MainActor () throws -> Void) async throws -> FinderWorkerResponse {
        if let undrained {
            guard !undrained.process.isRunning else {
                throw FileOrganizationError.finder(message: "The previous Finder worker has not exited.", number: nil)
            }
            scheduleCleanup(undrained.directory)
            self.undrained = nil
        }
        guard !running else {
            throw FileOrganizationError.finder(message: "Another Finder worker is active.", number: nil)
        }
        try Task.checkCancellation()
        running = true
        activeWrites = operation.writes
        cancelled = false
        permitGranted = false
        defer { running = false; activeWrites = false; cancelled = false; permitGranted = false; active = nil }

        let session = try await launch(Request(parent: getpid(), operation: operation))
        active = session
        defer {
            if session.process.isRunning {
                undrained = session
                reapAfterExit(session)
            } else { scheduleCleanup(session.directory) }
        }
        let readiness = await awaitReady(session)
        let ready = readiness == .ready
        if ready {
            do {
                try Task.checkCancellation()
                guard !cancelled else { throw CancellationError() }
                try authorize()
                guard !cancelled, session.process.isRunning, session.directory.isCurrent() else { throw CancellationError() }
            } catch {
                let denial = error
                // Close the authorization channel without sending a permit.
                // The worker must exit without publishing any result.
                try session.permit.close()
                let ended = await awaitExit(session, timeout: 2)
                guard case .exited = ended, await deniedWithoutResult(session) else {
                    throw FileOrganizationError.finder(message: "Denied Finder worker did not prove a clean pre-dispatch exit.", number: nil)
                }
                throw denial
            }
            do {
                permitGranted = true
                try session.permit.write(contentsOf: permitByte)
                try session.permit.close()
            } catch {
                if session.process.isRunning { session.process.terminate() }
                _ = await awaitExit(session, timeout: 1)
                throw FileOrganizationError.finder(message: "Finder worker authorization channel failed; outcome must be verified.", number: nil)
            }
        } else {
            // No authorization is sent if compilation, worker startup or the
            // readiness handshake fails. An error response may already exist.
            try? session.permit.close()
            if readiness == .timedOut, session.process.isRunning { session.process.terminate() }
        }
        let outcome = await awaitExit(session, timeout: ready ? 25 : 1)
        guard case .exited = outcome else {
            throw FileOrganizationError.finder(message: "Finder worker exceeded its deadline; operation outcome must be verified.", number: -1712)
        }
        try Task.checkCancellation()
        guard !cancelled else { throw CancellationError() }
        let response = try await readResponse(session)
        try Task.checkCancellation()
        guard !cancelled else { throw CancellationError() }
        if case let .failed(message, number) = response {
            throw FileOrganizationError.finder(message: message, number: number)
        }
        guard ready else { throw FileOrganizationError.malformedFinderResult }
        return response
    }

    static func observeExit(_ process: Process, onExit: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                DispatchQueue.global(qos: .utility).async {
                    process.waitUntilExit()
                    continuation.resume()
                }
            }
            onExit()
        }
    }

    private static func reapAfterExit(_ session: Session) {
        observeExit(session.process) {
            // A subsequent run may already have retired this exact session.
            guard let current = undrained, current.process === session.process,
                  !current.process.isRunning else { return }
            undrained = nil
            scheduleCleanup(current.directory)
        }
    }

    private nonisolated static func scheduleCleanup(_ directory: FinderWorkerDirectory) {
        queue.async { cleanup(directory) }
    }

    private nonisolated static func deniedWithoutResult(_ session: Session) async -> Bool {
        await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: session.process.terminationReason == .exit &&
                    session.process.terminationStatus == 2 &&
                    session.directory.isCurrent() &&
                    !ManagedStateFile.existsOrUncertain(session.directory.url.appendingPathComponent("result.json")))
            }
        }
    }

    private nonisolated static func readResponse(_ session: Session) async throws -> FinderWorkerResponse {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                continuation.resume(with: Result {
                    guard session.process.terminationReason == .exit, session.process.terminationStatus == 0,
                          session.directory.isCurrent(),
                          let data = try ManagedStateFile.read(session.directory.url.appendingPathComponent("result.json")),
                          session.directory.isCurrent() else {
                        throw FileOrganizationError.finder(message: "Finder worker exited without a valid result.", number: nil)
                    }
                    return try JSONDecoder().decode(FinderWorkerResponse.self, from: data)
                })
            }
        }
    }

    private nonisolated static func cleanup(_ directory: FinderWorkerDirectory) {
        if !directory.cleanup() {
            NSLog("Desktop Zones retained an unexpected or changed Finder worker directory.")
        }
    }

    private nonisolated static func launch(_ request: Request) async throws -> Session {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                let result = Result<Session, Error> {
                    let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().standardizedFileURL
                    let directory = root.appendingPathComponent("DesktopZones-FinderWorker-\(UUID().uuidString)", isDirectory: true)
                    guard mkdir(directory.path, mode_t(S_IRWXU)) == 0 else {
                        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                    }
                    guard let ownedDirectory = FinderWorkerDirectory(directory) else {
                        throw CocoaError(.fileWriteUnknown)
                    }
                    do {
                        try ManagedStateFile.createExclusive(JSONEncoder().encode(request),
                            at: directory.appendingPathComponent("request.json"))
                        let executable = Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])
                        let process = Process()
                        let input = Pipe()
                        let output = Pipe()
                        let permit = input.fileHandleForWriting
                        guard fcntl(permit.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else {
                            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                        }
                        let terminated = DispatchSemaphore(value: 0)
                        process.executableURL = executable
                        process.arguments = ["--desktopzones-finder-worker", directory.path]
                        process.standardInput = input
                        process.standardOutput = output
                        process.standardError = FileHandle.nullDevice
                        process.terminationHandler = { _ in terminated.signal() }
                        guard ownedDirectory.isCurrent() else { throw CocoaError(.fileWriteUnknown) }
                        try process.run()
                        return Session(directory: ownedDirectory, process: process, permit: permit,
                            readiness: output.fileHandleForReading, terminated: terminated)
                    } catch {
                        cleanup(ownedDirectory)
                        throw error
                    }
                }
                continuation.resume(with: result)
            }
        }
    }

    private nonisolated static func awaitReady(_ session: Session) async -> ReadyOutcome {
        await withCheckedContinuation { continuation in
            queue.async {
                var descriptor = pollfd(fd: session.readiness.fileDescriptor,
                    events: Int16(POLLIN | POLLHUP), revents: 0)
                let deadline = DispatchTime.now().uptimeNanoseconds + 10_000_000_000
                var result: Int32 = -1
                while true {
                    let now = DispatchTime.now().uptimeNanoseconds
                    guard now < deadline else {
                        continuation.resume(returning: .timedOut)
                        return
                    }
                    descriptor.revents = 0
                    let milliseconds = Int32((deadline - now + 999_999) / 1_000_000)
                    result = poll(&descriptor, 1, milliseconds)
                    if result < 0 && errno == EINTR { continue }
                    break
                }
                guard result > 0 else {
                    continuation.resume(returning: .timedOut)
                    return
                }
                guard descriptor.revents & Int16(POLLIN) != 0 else {
                    continuation.resume(returning: .ended)
                    return
                }
                let byte = try? session.readiness.read(upToCount: 1)
                continuation.resume(returning: byte == Data([0x52]) ? .ready : .ended)
            }
        }
    }

    private nonisolated static func awaitExit(_ session: Session, timeout: TimeInterval) async -> WaitOutcome {
        await withCheckedContinuation { continuation in
            queue.async {
                if session.terminated.wait(timeout: .now() + timeout) == .success {
                    continuation.resume(returning: .exited)
                    return
                }
                if session.process.isRunning { session.process.terminate() }
                let ended = session.terminated.wait(timeout: .now() + 1) == .success
                continuation.resume(returning: ended ? .timedOut : .undrained)
            }
        }
    }

    static func runIfRequested() -> Int32? {
        let arguments = CommandLine.arguments
        guard arguments.dropFirst().first == argument else { return nil }
        guard arguments.count == 3, let directory = validatedDirectory(arguments[2]) else { return 2 }
        // A surviving helper from a crashed parent must drain before any new
        // instance can inspect or retire the pending transaction.
        guard let lease = SingleInstanceGuard.acquire(identifier: leaseIdentifier) else { return 2 }
        defer { withExtendedLifetime(lease) {} }
        let response: FinderWorkerResponse
        do {
            guard let bytes = try ManagedStateFile.read(directory.appendingPathComponent("request.json")) else {
                return 2
            }
            let request = try JSONDecoder().decode(Request.self, from: bytes)
            guard request.parent > 1, request.parent == getppid(), Thread.isMainThread else { return 2 }
            let parent = request.parent
            let parentMonitor = DispatchSource.makeProcessSource(identifier: parent, eventMask: .exit,
                queue: DispatchQueue.global(qos: .userInitiated))
            parentMonitor.setEventHandler { Darwin._exit(3) }
            parentMonitor.resume()
            defer { parentMonitor.cancel() }
            guard getppid() == parent else { return 2 }
            let script: NSAppleScript?
            let finalScript: NSAppleScript?
            if case let .write(write) = request.operation {
                try write.validate(checkLive: false)
                var errorInfo: NSDictionary?
                guard let compiled = NSAppleScript(source: FileArrangementExecutor.appleScript(items: write.items,
                    expectedURLs: write.expectedURLs, metrics: write.metrics, writeCoordinates: false, settle: false)),
                    compiled.compileAndReturnError(&errorInfo) else {
                    throw scriptError(errorInfo, fallback: "Could not compile Finder operation.")
                }
                script = compiled
                let targets = write.items.map {
                    FileArrangementUndoItem(name: $0.name, originalPosition: $0.targetPosition,
                        targetPosition: $0.targetPosition, identity: $0.identity)
                }
                var finalError: NSDictionary?
                guard let final = NSAppleScript(source: FileArrangementExecutor.appleScript(items: targets,
                    expectedURLs: write.expectedURLs, metrics: write.metrics, writeCoordinates: false, settle: false)),
                    final.compileAndReturnError(&finalError) else {
                    throw scriptError(finalError, fallback: "Could not compile Finder endpoint verification.")
                }
                finalScript = final
            } else { script = nil; finalScript = nil }
            try FileHandle.standardOutput.write(contentsOf: readyByte)
            guard try FileHandle.standardInput.read(upToCount: 1) == permitByte,
                  request.parent == getppid() else { return 2 }
            switch request.operation {
            case .probe:
                response = .probe
            case let .scan(zones, includeSelection, nativeDragCompletion, finderPID):
                guard LayoutValidation.valid(zones), try FinderMembershipService.runningFinderPID() == finderPID else {
                    throw FileOrganizationError.malformedFinderResult
                }
                let snapshot = try FinderMembershipService.readSnapshotInWorker(zones: zones,
                    includeSelection: includeSelection, nativeDragCompletion: nativeDragCompletion)
                guard try FinderMembershipService.runningFinderPID() == finderPID else {
                    throw FileOrganizationError.finder(message: "Finder restarted during scan.", number: nil)
                }
                response = .snapshot(snapshot)
            case let .write(write):
                let deadline = ProcessInfo.processInfo.systemUptime + 15
                let pendingURL = FileArrangementExecutor.defaultUndoURL.deletingLastPathComponent()
                    .appendingPathComponent("file-organization-pending.json")
                let journalVersion = write.journalVersion
                try write.validate()
                guard try ManagedStateFile.ownedVersion(at: pendingURL) == journalVersion,
                      getppid() == parent else { return 2 }
                var errorInfo: NSDictionary?
                guard let descriptor = script?.executeAndReturnError(&errorInfo), errorInfo == nil else {
                    throw scriptError(errorInfo, fallback: "Finder coordinate write failed.")
                }
                guard getppid() == parent else { return 2 }
                // The first script verifies every source without writing.
                _ = try FileArrangementExecutor.decode(descriptor)
                for item in write.items where item.originalPosition != item.targetPosition {
                    guard getppid() == parent, ProcessInfo.processInfo.systemUptime < deadline else {
                        throw FileOrganizationError.invalidUndoSnapshot
                    }
                    guard let url = write.expectedURLs[item.name],
                          let single = NSAppleScript(source: FileArrangementExecutor.appleScript(items: [item],
                              expectedURLs: [item.name: url], metrics: write.metrics, settle: false, verifyCoordinates: false)) else {
                        throw FileOrganizationError.invalidUndoSnapshot
                    }
                    var singleError: NSDictionary?
                    guard single.compileAndReturnError(&singleError) else {
                        throw scriptError(singleError, fallback: "Could not compile Finder item operation.")
                    }
                    // Bind the actual object immediately before dispatch, not
                    // just before the entire multi-item script.
                    try write.validateItem(item, journalVersion: journalVersion)
                    guard getppid() == parent, ProcessInfo.processInfo.systemUptime < deadline else {
                        throw FileOrganizationError.invalidUndoSnapshot
                    }
                    let result = single.executeAndReturnError(&singleError)
                    guard singleError == nil else {
                        throw scriptError(singleError, fallback: "Finder item operation failed.")
                    }
                    try write.validateItem(item, journalVersion: journalVersion)
                    guard try FileArrangementExecutor.decode(result).isEmpty else {
                        throw FileOrganizationError.malformedFinderResult
                    }
                }
                Thread.sleep(forTimeInterval: 0.8)
                var finalError: NSDictionary?
                guard getppid() == parent, ProcessInfo.processInfo.systemUptime < deadline,
                      try ManagedStateFile.ownedVersion(at: pendingURL) == journalVersion,
                      let final = finalScript?.executeAndReturnError(&finalError), finalError == nil else {
                    throw scriptError(finalError, fallback: "Finder endpoint verification failed.")
                }
                try write.validate()
                guard try ManagedStateFile.ownedVersion(at: pendingURL) == journalVersion,
                      ProcessInfo.processInfo.systemUptime <= deadline else {
                    throw FileOrganizationError.invalidUndoSnapshot
                }
                response = .positions(try FileArrangementExecutor.decode(final))
            }
        } catch let FileOrganizationError.finder(message, number) {
            response = .failed(message: message, number: number)
        } catch {
            response = .failed(message: error.localizedDescription, number: nil)
        }
        do {
            try ManagedStateFile.createExclusive(JSONEncoder().encode(response),
                at: directory.appendingPathComponent("result.json"))
            return 0
        } catch { return 2 }
    }

    private static func scriptError(_ info: NSDictionary?, fallback: String) -> FileOrganizationError {
        .finder(message: info?[NSAppleScript.errorMessage] as? String ?? fallback,
            number: info?[NSAppleScript.errorNumber] as? Int)
    }

    private static func validatedDirectory(_ path: String) -> URL? {
        let url = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().standardizedFileURL
        let prefix = "DesktopZones-FinderWorker-"
        guard url.deletingLastPathComponent().path == root.path,
              url.lastPathComponent.hasPrefix(prefix),
              UUID(uuidString: String(url.lastPathComponent.dropFirst(prefix.count))) != nil,
              url.resolvingSymlinksInPath().path == url.path else { return nil }
        var info = stat()
        guard lstat(url.path, &info) == 0, (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR),
              info.st_uid == geteuid(), info.st_mode & mode_t(S_IRWXG | S_IRWXO) == 0 else { return nil }
        return url
    }
}
