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

    let root: Entry
    let entries: [String: Entry]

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
        let children = try FileManager.default.contentsOfDirectory(at: url,
            includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        guard children.count <= 4096 else { throw CocoaError(.fileReadTooLarge) }
        var entries: [String: Entry] = [:]
        for child in children {
            var info = stat()
            guard lstat(child.path, &info) == 0,
                  entries.updateValue(signature(info), forKey: child.lastPathComponent) == nil else {
                throw CocoaError(.fileReadUnknown)
            }
        }
        var after = stat()
        guard lstat(url.path, &after) == 0, signature(after) == expectedRoot,
              before.st_mtimespec.tv_sec == after.st_mtimespec.tv_sec,
              before.st_mtimespec.tv_nsec == after.st_mtimespec.tv_nsec,
              before.st_ctimespec.tv_sec == after.st_ctimespec.tv_sec,
              before.st_ctimespec.tv_nsec == after.st_ctimespec.tv_nsec else {
            throw CocoaError(.fileReadUnknown)
        }
        return Self(root: expectedRoot, entries: entries)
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
    private var observationRunning = false
    private var observationRequested = false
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
        guard running, baseline != nil else { return nil }
        return Stamp(generation: generation, revision: entryRevision,
            authorizationGeneration: debounceGeneration)
    }

    /// Revalidate the original Desktop path rather than only the directory
    /// descriptor. A symlink retarget can leave the old directory alive.
    private func readCurrent() throws -> DesktopDirectoryEntries {
        guard let requestedURL, let watchedURL, let baseline else {
            throw CocoaError(.fileReadUnknown)
        }
        return try Self.readCurrent(requestedURL: requestedURL, watchedURL: watchedURL, root: baseline.root)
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

    /// A background arrangement is authorized only for the entry set that
    /// triggered it. No deferred event is replayed after an invalidation.
    func matches(_ expected: Stamp) -> Bool {
        guard stamp == expected else { return false }
        do { return try readCurrent() == baseline }
        catch { invalidate(); return false }
    }
    private var pending: DispatchWorkItem?
    private var generation = 0
    private var debounceGeneration = 0
    var onChange: (() -> Void)?
    var onInvalidated: (() -> Void)?
    var canSchedule: (() -> Bool)?
    var running: Bool { source != nil }

    @discardableResult
    func start(url: URL) -> Bool {
        guard url.isFileURL else { return false }
        if source != nil {
            // An existing descriptor is not authorization for a different
            // requested path, nor for a replaced/retargeted Desktop directory.
            guard requestedURL == url.standardizedFileURL else { return false }
            do { _ = try readCurrent(); return true }
            catch { invalidate(); return false }
        }
        let resolved = url.resolvingSymlinksInPath().standardizedFileURL
        let fd = open(resolved.path, O_EVTONLY | O_CLOEXEC | O_NOFOLLOW)
        guard fd >= 0 else { return false }
        let watch = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd,
            eventMask: [.write, .rename, .delete, .revoke], queue: .main)
        generation += 1
        let token = generation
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
        requestedURL = url.standardizedFileURL
        watchedURL = resolved
        entryRevision &+= 1
        // Resume before reading the baseline so an entry change cannot fall
        // into a gap between enumeration and registration.
        watch.resume()
        do {
            let root = try DesktopDirectoryEntries.directoryIdentity(fd)
            baseline = try DesktopDirectoryEntries.read(url: resolved, expectedRoot: root)
            guard try readCurrent() == baseline else { throw CocoaError(.fileReadUnknown) }
        } catch {
            stop()
            return false
        }
        return true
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
        guard observationRequested, !observationRunning, running,
              let requestedURL, let watchedURL, let baseline else { return }
        observationRequested = false
        observationRunning = true
        let token = generation
        let root = baseline.root
        Task { @MainActor [weak self] in
            let result: Result<DesktopDirectoryEntries, Error> = await withCheckedContinuation { continuation in
                Self.observationQueue.async {
                    continuation.resume(returning: Result {
                        try Self.readCurrent(requestedURL: requestedURL, watchedURL: watchedURL, root: root)
                    })
                }
            }
            guard let self else { return }
            self.observationRunning = false
            defer { self.scheduleObservation() }
            guard self.generation == token, self.running else { return }
            // An event delivered during the read requires a fresh observation;
            // only one worker is active and only the latest request is retained.
            guard !self.observationRequested else { return }
            switch result {
            case .failure:
                self.invalidate()
            case let .success(current):
                if current != self.baseline {
                    self.baseline = current
                    self.entryRevision &+= 1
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
    }

    func stop() {
        observationRequested = false
        generation += 1
        cancelPending()
        source?.cancel()
        source = nil
        requestedURL = nil
        watchedURL = nil
        baseline = nil
    }
}
