import Foundation
import Dispatch
import Darwin

/// A directory-entry signature, not file contents or modification times.
/// Finder's .DS_Store and other hidden metadata are not organization triggers.
struct DesktopDirectoryEntries: Equatable, Sendable {
    struct Entry: Equatable, Sendable {
        let device: Int64
        let inode: UInt64
        let birthSeconds: Int64
        let birthNanoseconds: Int64
        let kind: UInt32
    }

    struct Version: Equatable, Sendable {
        let root: Entry
        let modifiedSeconds: Int64
        let modifiedNanoseconds: Int64
        let changedSeconds: Int64
        let changedNanoseconds: Int64
    }

    let root: Entry
    let entries: [String: Entry]
    let version: Version

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.root == rhs.root && lhs.entries == rhs.entries
    }

    private static func version(_ info: stat) -> Version {
        Version(root: signature(info), modifiedSeconds: Int64(info.st_mtimespec.tv_sec),
            modifiedNanoseconds: Int64(info.st_mtimespec.tv_nsec),
            changedSeconds: Int64(info.st_ctimespec.tv_sec),
            changedNanoseconds: Int64(info.st_ctimespec.tv_nsec))
    }

    static func currentVersion(at url: URL) throws -> Version {
        var info = stat()
        guard lstat(url.path, &info) == 0, (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR) else {
            throw CocoaError(.fileReadUnknown)
        }
        return version(info)
    }

    private static func signature(_ info: stat) -> Entry {
        Entry(device: Int64(info.st_dev), inode: UInt64(info.st_ino),
            birthSeconds: Int64(info.st_birthtimespec.tv_sec),
            birthNanoseconds: Int64(info.st_birthtimespec.tv_nsec),
            kind: UInt32(info.st_mode & mode_t(S_IFMT)))
    }

    static func directoryIdentity(_ fd: Int32) throws -> Entry {
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR) else {
            throw CocoaError(.fileReadUnknown)
        }
        return signature(info)
    }

    static func read(url: URL, expectedRoot: Entry) throws -> Self {
        var before = stat()
        guard lstat(url.path, &before) == 0, signature(before) == expectedRoot else {
            throw CocoaError(.fileReadUnknown)
        }
        var enumerationError: Error?
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants],
            errorHandler: { _, error in enumerationError = error; return false }) else {
            throw CocoaError(.fileReadUnknown)
        }
        var entries: [String: Entry] = [:]
        while let next = enumerator.nextObject() {
            guard entries.count < 4096 else { throw CocoaError(.fileReadTooLarge) }
            guard let child = next as? URL else { throw CocoaError(.fileReadUnknown) }
            var info = stat()
            guard lstat(child.path, &info) == 0,
                  entries.updateValue(signature(info), forKey: child.lastPathComponent) == nil else {
                throw CocoaError(.fileReadUnknown)
            }
        }
        if let enumerationError { throw enumerationError }
        var after = stat()
        guard lstat(url.path, &after) == 0, signature(after) == expectedRoot,
              before.st_mtimespec.tv_sec == after.st_mtimespec.tv_sec,
              before.st_mtimespec.tv_nsec == after.st_mtimespec.tv_nsec,
              before.st_ctimespec.tv_sec == after.st_ctimespec.tv_sec,
              before.st_ctimespec.tv_nsec == after.st_ctimespec.tv_nsec else {
            throw CocoaError(.fileReadUnknown)
        }
        return Self(root: expectedRoot, entries: entries, version: version(after))
    }
}

struct DesktopDropOrigin: Sendable {
    let requested: URL
    let resolved: URL
    let version: DesktopDirectoryEntries.Version

    static func capture(_ requested: URL) throws -> Self {
        guard requested.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
        let resolved = requested.resolvingSymlinksInPath().standardizedFileURL
        let version = try DesktopDirectoryEntries.currentVersion(at: resolved)
        return Self(requested: requested.standardizedFileURL, resolved: resolved, version: version)
    }

    func verify() throws {
        guard requested.resolvingSymlinksInPath().standardizedFileURL == resolved,
              try DesktopDirectoryEntries.currentVersion(at: resolved) == version else {
            throw PersistentMembershipError.conflict(["Desktop directory changed during drop verification."])
        }
    }
}

/// Watches directory entries, not individual file contents. No polling.
@MainActor
final class DesktopDirectoryWatcher {
    private var source: DispatchSourceFileSystemObject?
    private var requestedURL: URL?
    private var watchedURL: URL?
    private var baseline: DesktopDirectoryEntries?
    private var entryRevision: UInt64 = 0
    private(set) var isStarting = false
    private var preparationRunning = false
    private var verificationRunning = false
    private var observationRunning = false
    private var observationRequested = false
    private var needsRebaseline = false
    private var deliveryGeneration: Int?
    private nonisolated static let observationQueue = DispatchQueue(label: "com.steven.DesktopZones.directory", qos: .utility)

    struct Stamp: Equatable, Sendable {
        fileprivate let generation: Int
        fileprivate let revision: UInt64
        // Cancellation must also revoke an event already handed to a Task,
        // even if the directory contents and watcher instance are unchanged.
        fileprivate let authorizationGeneration: Int
    }

    var stamp: Stamp? {
        guard running, !isStarting, !needsRebaseline, !observationRequested, !observationRunning, baseline != nil else { return nil }
        return Stamp(generation: generation, revision: entryRevision,
            authorizationGeneration: debounceGeneration)
    }

    private nonisolated static func readCurrent(requestedURL: URL, watchedURL: URL,
                                                 root: DesktopDirectoryEntries.Entry) throws -> DesktopDirectoryEntries {
        guard requestedURL.resolvingSymlinksInPath().standardizedFileURL == watchedURL else {
            throw CocoaError(.fileReadUnknown)
        }
        let current = try DesktopDirectoryEntries.read(url: watchedURL, expectedRoot: root)
        guard requestedURL.resolvingSymlinksInPath().standardizedFileURL == watchedURL else {
            throw CocoaError(.fileReadUnknown)
        }
        return current
    }

    func matches(_ expected: Stamp) -> Bool {
        guard stamp == expected, let requestedURL, let watchedURL, let baseline else { return false }
        return StateIOObservation.measure("desktop root authorization") {
            do {
                guard requestedURL.resolvingSymlinksInPath().standardizedFileURL == watchedURL else {
                    invalidate()
                    return false
                }
                // Compare the root revision without enumerating its entries.
                let current = try DesktopDirectoryEntries.currentVersion(at: watchedURL)
                guard current.root == baseline.root else { invalidate(); return false }
                return current == baseline.version
            } catch { invalidate(); return false }
        }
    }

    func matchesFull(_ expected: Stamp) async -> Bool {
        guard !verificationRunning, stamp == expected, let requestedURL, let watchedURL, let baseline else { return false }
        verificationRunning = true
        defer { verificationRunning = false }
        let result = await Self.readAsync(requestedURL: requestedURL, watchedURL: watchedURL, root: baseline.root)
        guard stamp == expected, !Task.isCancelled else { return false }
        switch result {
        case let .success(current):
            return current == baseline && current.version == baseline.version && matches(expected)
        case .failure:
            invalidate()
            return false
        }
    }

    private nonisolated static func readAsync(requestedURL: URL, watchedURL: URL,
        root: DesktopDirectoryEntries.Entry) async -> Result<DesktopDirectoryEntries, Error> {
        await withCheckedContinuation { continuation in
            observationQueue.async {
                continuation.resume(returning: Result {
                    try Self.readCurrent(requestedURL: requestedURL, watchedURL: watchedURL, root: root)
                })
            }
        }
    }
    private var pending: DispatchWorkItem?
    private var generation = 0
    private var debounceGeneration = 0
    var onChange: (() -> Void)?
    // Deterministic observation/publication boundary for regression tests.
    var onObservationRead: (() -> Void)?
    var onInvalidated: (() -> Void)?
    var canSchedule: (() -> Bool)?
    var running: Bool { source != nil }

    private struct PreparedWatch: Sendable {
        let resolved: URL
        let fd: Int32
        let root: DesktopDirectoryEntries.Entry
    }

    private nonisolated static func prepare(_ url: URL) async -> PreparedWatch? {
        await withCheckedContinuation { continuation in
            observationQueue.async {
                let resolved = url.resolvingSymlinksInPath().standardizedFileURL
                let fd = open(resolved.path, O_EVTONLY | O_CLOEXEC | O_NOFOLLOW)
                guard fd >= 0 else { continuation.resume(returning: nil); return }
                do {
                    let root = try DesktopDirectoryEntries.directoryIdentity(fd)
                    continuation.resume(returning: PreparedWatch(resolved: resolved, fd: fd, root: root))
                } catch {
                    _ = close(fd)
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    /// A read may have completed before its main-actor continuation runs.
    /// A changed alias or root cannot be reused; revision drift on the same
    /// root is distinct so an existing watch can request a fresh observation.
    private static func readEndpointIsCurrent(_ observed: DesktopDirectoryEntries,
                                              requested: URL, watched: URL) throws -> Bool {
        guard requested.resolvingSymlinksInPath().standardizedFileURL == watched else {
            throw CocoaError(.fileReadUnknown)
        }
        let current = try DesktopDirectoryEntries.currentVersion(at: watched)
        guard current.root == observed.root else { throw CocoaError(.fileReadUnknown) }
        return current == observed.version
    }

    @discardableResult
    func start(url: URL, onStarting: @MainActor () -> Void = {},
               onInitialRead: @MainActor () throws -> Void = {},
               onRestartRead: @MainActor () throws -> Void = {}) async -> Bool {
        guard url.isFileURL, !isStarting, !preparationRunning else { return false }
        preparationRunning = true
        defer { preparationRunning = false }
        let requested = url.standardizedFileURL
        if source != nil {
            guard requestedURL == requested, let watchedURL, let baseline else { return false }
            let token = generation
            let authorization = debounceGeneration
            let result = await Self.readAsync(requestedURL: requested, watchedURL: watchedURL, root: baseline.root)
            do {
                try onRestartRead()
                let observed = try result.get()
                guard generation == token, running, authorization == debounceGeneration,
                      !Task.isCancelled else { return false }
                // An existing watch can reobserve a newer revision; do not
                // report success while its installed baseline is stale.
                guard try Self.readEndpointIsCurrent(observed, requested: requested, watched: watchedURL),
                      self.baseline?.version == observed.version else {
                    observeEntries(token: token)
                    return false
                }
                return true
            } catch {
                guard generation == token, running, authorization == debounceGeneration,
                      !Task.isCancelled else { return false }
                invalidate()
                return false
            }
        }
        generation += 1
        let token = generation
        let authorization = debounceGeneration
        isStarting = true
        onStarting()
        defer { if generation == token { isStarting = false } }
        guard let prepared = await Self.prepare(requested) else { return false }
        guard generation == token, debounceGeneration == authorization, !Task.isCancelled else {
            _ = close(prepared.fd)
            return false
        }
        let fd = prepared.fd
        let watch = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd,
            eventMask: [.write, .rename, .delete, .revoke], queue: .main)
        watch.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.generation == token, let current = self.source else { return }
                if !current.data.intersection([.rename, .delete, .revoke]).isEmpty {
                    self.invalidate()
                } else {
                    self.observeEntries(token: token)
                }
            }
        }
        watch.setCancelHandler { _ = close(fd) }
        source = watch
        requestedURL = requested
        watchedURL = prepared.resolved
        baseline = nil
        entryRevision &+= 1
        watch.resume()
        // Register before the first enumeration. The descriptor's root identity
        // and the original requested path are checked during the full read.
        let result = await Self.readAsync(requestedURL: requested, watchedURL: prepared.resolved,
            root: prepared.root)
        guard generation == token else { return false }
        do {
            let current = try result.get()
            try onInitialRead()
            guard generation == token else { return false }
            guard debounceGeneration == authorization, !Task.isCancelled,
                  try Self.readEndpointIsCurrent(current, requested: requested, watched: prepared.resolved) else {
                // Initial admission has no previously authorized baseline.
                // Refuse rather than leave a partially initialized watch.
                stop()
                return false
            }
            baseline = current
            isStarting = false
            scheduleObservation()
            return true
        } catch {
            // A revoked startup must not retire a different generation.
            if generation == token { stop() }
            return false
        }
    }

    private func invalidate() {
        stop()
        onInvalidated?()
    }

    private func observeEntries(token: Int) {
        guard generation == token, running else { return }
        observationRequested = true
        scheduleObservation()
    }

    private func scheduleObservation() {
        guard observationRequested, !observationRunning, !isStarting, running,
              let requestedURL, let watchedURL, let baseline else { return }
        observationRequested = false
        observationRunning = true
        let token = generation
        let authorization = debounceGeneration
        let rebaseline = needsRebaseline
        let root = baseline.root
        Task { @MainActor [weak self] in
            let result = await Self.readAsync(requestedURL: requestedURL, watchedURL: watchedURL, root: root)
            guard let self else { return }
            if self.generation == token, self.running,
               authorization == self.debounceGeneration, !self.observationRequested {
                self.onObservationRead?()
            }
            self.observationRunning = false
            defer { self.scheduleObservation() }
            guard self.generation == token, self.running,
                  authorization == self.debounceGeneration else { return }
            // An event delivered during the read requires a fresh observation;
            // only one worker is active and only the latest request is retained.
            guard !self.observationRequested else { return }
            switch result {
            case .failure:
                self.invalidate()
            case let .success(current):
                do {
                    guard try Self.readEndpointIsCurrent(current, requested: requestedURL, watched: watchedURL) else {
                        // Same root, newer revision: retain the pending
                        // rebaseline/delivery intent and read again.
                        self.observationRequested = true
                        return
                    }
                } catch {
                    self.invalidate()
                    return
                }
                let changed = current != self.baseline
                self.baseline = current
                if changed { self.entryRevision &+= 1 }
                guard authorization == self.debounceGeneration else { return }
                if rebaseline {
                    self.needsRebaseline = false
                    return
                }
                if changed {
                    self.deliveryGeneration = nil
                    guard self.canSchedule?() != false else { self.cancelPending(); return }
                    self.debounce(token: token)
                } else if self.deliveryGeneration == self.debounceGeneration {
                    self.deliveryGeneration = nil
                    if self.canSchedule?() != false { self.onChange?() }
                }
            }
        }
    }

    private func debounce(token: Int) {
        deliveryGeneration = nil
        pending?.cancel()
        debounceGeneration += 1
        let debounceToken = debounceGeneration
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.generation == token, self.debounceGeneration == debounceToken else { return }
                self.pending = nil
                guard self.canSchedule?() != false else { return }
                self.deliveryGeneration = debounceToken
                self.observeEntries(token: token)
            }
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    func cancelPending() {
        deliveryGeneration = nil
        debounceGeneration += 1
        pending?.cancel()
        pending = nil
        // A filesystem notification may already be queued on the main run loop.
        // Refresh the baseline even when no delivered event is currently pending.
        if running, !isStarting, baseline != nil {
            needsRebaseline = true
            observationRequested = true
            scheduleObservation()
        } else {
            observationRequested = false
        }
    }

    func stop() {
        isStarting = false
        observationRequested = false
        generation += 1
        source?.cancel()
        source = nil
        needsRebaseline = false
        cancelPending()
        requestedURL = nil
        watchedURL = nil
        baseline = nil
    }
}
