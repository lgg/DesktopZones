import AppKit
import Foundation
import Darwin
import Dispatch

enum StateIOObservation {
    // Emit only slow boundaries; no paths, contents, polling or new workers.
    static func measure<T>(_ operation: String, _ body: () throws -> T) rethrows -> T {
        let start = DispatchTime.now().uptimeNanoseconds
        defer {
            let elapsed = DispatchTime.now().uptimeNanoseconds - start
            if elapsed >= 16_000_000 {
                NSLog("Desktop Zones slow state boundary %@: %.2f ms", operation, Double(elapsed) / 1_000_000)
            }
        }
        return try body()
    }
}

/// App-owned state must be a regular file. Missing is distinct from an
/// unreadable path or dangling symlink; neither may be silently overwritten.
enum ManagedStateFile {
    static func existsOrUncertain(_ url: URL) -> Bool {
        var info = stat()
        if lstat(url.path, &info) == 0 { return true }
        return errno != ENOENT
    }

    private static let maximumBytes = 64 * 1024 * 1024

    // A readable import need not be owned by this process or have only one
    // link. Keep this identity type separate from owned mutation endpoints.
    struct ReadSnapshot: Equatable, Sendable {
        let source: URL
        let bytes: Data
        fileprivate let identity: StagedIdentity

        func requireCurrent() throws {
            guard try ManagedStateFile.captureReadable(at: source) == self else {
                throw CocoaError(.fileReadUnknown)
            }
        }
    }

    static func captureReadable(at url: URL) throws -> ReadSnapshot? {
        try readVersioned(url, requireOwner: false)
    }

    static func read(_ url: URL, requireOwner: Bool = true) throws -> Data? {
        try readVersioned(url, requireOwner: requireOwner)?.bytes
    }

    private static func readVersioned(_ url: URL, requireOwner: Bool) throws -> ReadSnapshot? {
        guard url.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
        let fd = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        if fd < 0 {
            let code = errno
            if code == ENOENT, !existsOrUncertain(url) { return nil }
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var before = stat()
        guard fstat(fd, &before) == 0,
              (before.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
              (!requireOwner || before.st_uid == geteuid()), before.st_size >= 0,
              before.st_size <= maximumBytes else { throw CocoaError(.fileReadNoPermission) }
        var bytes = Data()
        while let chunk = try handle.read(upToCount: min(64 * 1024, maximumBytes + 1 - bytes.count)), !chunk.isEmpty {
            bytes.append(chunk)
            guard bytes.count <= maximumBytes else { throw CocoaError(.fileReadTooLarge) }
        }
        var after = stat()
        var path = stat()
        guard fstat(fd, &after) == 0, lstat(url.path, &path) == 0,
              sameVersion(before, after), sameVersion(after, path),
              Int64(bytes.count) == after.st_size else { throw CocoaError(.fileReadUnknown) }
        return ReadSnapshot(source: url.standardizedFileURL, bytes: bytes, identity: StagedIdentity(after))
    }

    private static func sameVersion(_ a: stat, _ b: stat) -> Bool {
        StagedIdentity(a) == StagedIdentity(b)
    }

    /// Byte comparison protects against known independent modifications. For
    /// absent files use exclusive creation; existing-file replacement is not
    /// an OS-level compare-and-swap.
    static func replace(_ bytes: Data, at url: URL, expected: Data?) throws {
        guard url.isFileURL, bytes.count <= maximumBytes, try read(url) == expected else {
            throw CocoaError(.fileWriteUnknown)
        }
        let prepared = try prepareExclusive(bytes, at: url)
        defer { discardPrepared(prepared) }
        try publishReplacement(prepared, expected: expected)
        try verifyExclusive(prepared)
    }

    /// Identity of a private staging file before its atomic publication.
    fileprivate struct StagedIdentity: Codable, Equatable, Sendable {
        let device: Int64
        let inode: UInt64
        let size: Int64
        let mode: UInt32
        let owner: UInt32
        let links: UInt64
        let modifiedSeconds: Int64
        let modifiedNanoseconds: Int64
        let changedSeconds: Int64
        let changedNanoseconds: Int64
        let birthSeconds: Int64
        let birthNanoseconds: Int64

        init(_ info: stat) {
            device = Int64(info.st_dev)
            inode = UInt64(info.st_ino)
            size = Int64(info.st_size)
            mode = UInt32(info.st_mode)
            owner = UInt32(info.st_uid)
            links = UInt64(info.st_nlink)
            modifiedSeconds = Int64(info.st_mtimespec.tv_sec)
            modifiedNanoseconds = Int64(info.st_mtimespec.tv_nsec)
            changedSeconds = Int64(info.st_ctimespec.tv_sec)
            changedNanoseconds = Int64(info.st_ctimespec.tv_nsec)
            birthSeconds = Int64(info.st_birthtimespec.tv_sec)
            birthNanoseconds = Int64(info.st_birthtimespec.tv_nsec)
        }
    }

    struct PreparedExclusive: Sendable {
        fileprivate let staged: URL
        fileprivate let destination: URL
        fileprivate let identity: StagedIdentity
        let bytes: Data
    }

    private static func stillOwnsStage(_ prepared: PreparedExclusive) -> Bool {
        var info = stat()
        return lstat(prepared.staged.path, &info) == 0 && StagedIdentity(info) == prepared.identity
    }

    static func prepareExclusive(_ bytes: Data, at url: URL) throws -> PreparedExclusive {
        guard url.isFileURL, bytes.count <= maximumBytes else { throw CocoaError(.fileWriteUnknown) }
        let (temp, identity) = try stage(bytes, beside: url)
        let prepared = PreparedExclusive(staged: temp, destination: url, identity: identity, bytes: bytes)
        guard stillOwnsStage(prepared) else { throw CocoaError(.fileWriteUnknown) }
        return prepared
    }

    /// Publish without overwriting an existing endpoint. The sibling staging
    /// name disappears on successful exclusive rename.
    static func publishExclusive(_ prepared: PreparedExclusive) throws {
        guard stillOwnsStage(prepared) else { throw CocoaError(.fileWriteUnknown) }
        guard renamex_np(prepared.staged.path, prepared.destination.path, UInt32(RENAME_EXCL)) == 0 else {
            let code = errno
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
    }

    static func publishReplacement(_ prepared: PreparedExclusive, expected: Data?,
                                   validateDestination: () throws -> Void = {}) throws {
        guard try read(prepared.destination) == expected else { throw CocoaError(.fileWriteUnknown) }
        try validateDestination()
        if expected == nil {
            try publishExclusive(prepared)
        } else {
            guard stillOwnsStage(prepared) else { throw CocoaError(.fileWriteUnknown) }
            guard Darwin.rename(prepared.staged.path, prepared.destination.path) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
        }
    }

    private static let stagingQueue = DispatchQueue(label: "com.steven.DesktopZones.state-staging", qos: .userInitiated)

    static func prepareReplacementAsync(_ bytes: Data, at url: URL, expected: Data?) async throws -> PreparedExclusive {
        try Task.checkCancellation()
        return try await withCheckedThrowingContinuation { continuation in
            stagingQueue.async {
                continuation.resume(with: Result {
                    guard try read(url) == expected else { throw CocoaError(.fileWriteUnknown) }
                    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                    return try prepareExclusive(bytes, at: url)
                })
            }
        }
    }

    struct OwnedFileVersion: Codable, Equatable, Sendable {
        fileprivate let identity: StagedIdentity
    }

    static func ownedVersion(at url: URL) throws -> OwnedFileVersion {
        var info = stat()
        guard lstat(url.path, &info) == 0,
              (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
              info.st_uid == geteuid(), info.st_nlink == 1 else {
            throw CocoaError(.fileReadNoPermission)
        }
        return OwnedFileVersion(identity: StagedIdentity(info))
    }

    static func requireOwnedVersion(_ version: OwnedFileVersion, at url: URL, bytes: Data) throws {
        guard try ownedVersion(at: url) == version, try read(url) == bytes,
              try ownedVersion(at: url) == version else { throw CocoaError(.fileWriteUnknown) }
    }

    /// A missing endpoint is an explicit version, not a wildcard.
    static func requireEndpointVersion(_ version: OwnedFileVersion?, at url: URL, bytes: Data?) throws {
        if let version, let bytes {
            try requireOwnedVersion(version, at: url, bytes: bytes)
        } else {
            guard version == nil, bytes == nil, !existsOrUncertain(url) else {
                throw CocoaError(.fileWriteUnknown)
            }
        }
    }

    static func captureEndpointVersion(at url: URL, expected: Data?) throws -> OwnedFileVersion? {
        let version = existsOrUncertain(url) ? try ownedVersion(at: url) : nil
        try requireEndpointVersion(version, at: url, bytes: expected)
        return version
    }

    struct EndpointSnapshot: Equatable, Sendable {
        let destination: URL
        let bytes: Data?
        let version: OwnedFileVersion?

        func requireCurrent(at url: URL) throws {
            guard destination == url.standardizedFileURL else { throw CocoaError(.fileWriteUnknown) }
            try ManagedStateFile.requireEndpointVersion(version, at: url, bytes: bytes)
        }
    }

    static func captureEndpoint(at url: URL) throws -> EndpointSnapshot {
        let destination = url.standardizedFileURL
        let version = existsOrUncertain(destination) ? try ownedVersion(at: destination) : nil
        let bytes = try read(destination)
        // read() checks the opened descriptor and its path. Compare the
        // initial identity once more without reading the full payload again.
        if let version, bytes != nil {
            guard try ownedVersion(at: destination) == version else { throw CocoaError(.fileReadUnknown) }
        } else {
            guard version == nil, bytes == nil, !existsOrUncertain(destination) else {
                throw CocoaError(.fileReadUnknown)
            }
        }
        return EndpointSnapshot(destination: destination, bytes: bytes, version: version)
    }

    static func unlinkOwned(_ version: OwnedFileVersion, at url: URL, bytes: Data) throws {
        try requireOwnedVersion(version, at: url, bytes: bytes)
        guard Darwin.unlink(url.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        guard !existsOrUncertain(url) else { throw CocoaError(.fileWriteUnknown) }
    }

    @discardableResult
    static func verifyExclusive(_ prepared: PreparedExclusive) throws -> OwnedFileVersion {
        let version = try ownedVersion(at: prepared.destination)
        try requireMovedIdentity(prepared.identity, version.identity)
        try requireOwnedVersion(version, at: prepared.destination, bytes: prepared.bytes)
        return version
    }

    private static func requireMovedIdentity(_ expected: StagedIdentity, _ actual: StagedIdentity) throws {
        // Rename may change ctime, but not the staged inode or its data/mtime.
        guard actual.device == expected.device, actual.inode == expected.inode,
              actual.size == expected.size, actual.mode == expected.mode,
              actual.owner == expected.owner, actual.links == expected.links,
              actual.modifiedSeconds == expected.modifiedSeconds,
              actual.modifiedNanoseconds == expected.modifiedNanoseconds,
              actual.birthSeconds == expected.birthSeconds,
              actual.birthNanoseconds == expected.birthNanoseconds else {
            throw CocoaError(.fileWriteUnknown)
        }
    }

    // Before sending an external mutation, flush the file and its directory.
    // Unsupported filesystems fail closed; this is not a hardware guarantee.
    static func synchronizeEndpoint(_ url: URL, expected: Data?) throws {
        try StateIOObservation.measure("transaction durability") {
            try flushEndpoint(url, expected: expected)
        }
    }

    private static func flushEndpoint(_ url: URL, expected: Data?) throws {
        let directory = url.deletingLastPathComponent()
        let fd = Darwin.open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { Darwin.close(fd) }
        guard try read(url) == expected else { throw CocoaError(.fileWriteUnknown) }
        // Also persist the state directory's own entry when newly created.
        let parent = Darwin.open(directory.deletingLastPathComponent().path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard parent >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { Darwin.close(parent) }
        guard fsync(parent) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        if let expected {
            let version = try ownedVersion(at: url)
            let file = Darwin.open(url.path, O_RDWR | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
            guard file >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            defer { Darwin.close(file) }
            var info = stat()
            guard fstat(file, &info) == 0, StagedIdentity(info) == version.identity else {
                throw CocoaError(.fileWriteUnknown)
            }
            guard fsync(file) == 0, fsync(fd) == 0, fcntl(file, F_FULLFSYNC) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            try requireOwnedVersion(version, at: url, bytes: expected)
        } else {
            guard fsync(fd) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            guard !existsOrUncertain(url) else { throw CocoaError(.fileWriteUnknown) }
        }
        var opened = stat(), current = stat()
        guard fstat(fd, &opened) == 0, lstat(directory.path, &current) == 0,
              opened.st_dev == current.st_dev, opened.st_ino == current.st_ino else {
            throw CocoaError(.fileWriteUnknown)
        }
    }

    static func discardPrepared(_ prepared: PreparedExclusive) {
        guard existsOrUncertain(prepared.staged) else { return }
        guard stillOwnsStage(prepared) else {
            NSLog("Desktop Zones retained a staging path that changed after preparation.")
            return
        }
        // Never recursively delete an unexpectedly replaced staging path.
        if Darwin.unlink(prepared.staged.path) != 0, errno != ENOENT {
            NSLog("Desktop Zones retained a staging file after cleanup failed: %d", errno)
        }
    }

    static func createExclusive(_ bytes: Data, at url: URL) throws {
        let prepared = try prepareExclusive(bytes, at: url)
        defer { discardPrepared(prepared) }
        try publishExclusive(prepared)
        try verifyExclusive(prepared)
    }

    /// Move an exact app-owned endpoint to a fresh sibling archive. The
    /// postcondition covers both the preserved bytes and source absence.
    /// This is not a filesystem CAS against a non-cooperating process.
    static func archive(_ url: URL, to destination: URL, expected: Data,
                        validateSource: () throws -> Void = {}) throws {
        guard url.isFileURL, destination.isFileURL,
              url.standardizedFileURL.deletingLastPathComponent() == destination.standardizedFileURL.deletingLastPathComponent(),
              url.standardizedFileURL != destination.standardizedFileURL,
              !existsOrUncertain(destination) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let source = try ownedVersion(at: url)
        try requireOwnedVersion(source, at: url, bytes: expected)
        try validateSource()
        guard try ownedVersion(at: url) == source else { throw CocoaError(.fileWriteUnknown) }
        // The exclusive Darwin rename is atomic within this directory and
        // cannot overwrite a destination created after the preflight check.
        guard renamex_np(url.path, destination.path, UInt32(RENAME_EXCL)) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        // Do not discard the archive if verification fails: it may contain
        // an independent edit and is needed for manual reconciliation.
        let moved = try ownedVersion(at: destination)
        try requireMovedIdentity(source.identity, moved.identity)
        try requireOwnedVersion(moved, at: destination, bytes: expected)
        guard !existsOrUncertain(url) else { throw CocoaError(.fileWriteUnknown) }
    }

    private static func stage(_ bytes: Data, beside url: URL) throws -> (URL, StagedIdentity) {
        let temp = url.deletingLastPathComponent().appendingPathComponent(".state-\(UUID().uuidString).tmp")
        let fd = Darwin.open(temp.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, mode_t(S_IRUSR | S_IWUSR))
        guard fd >= 0 else {
            let code = errno
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var created = stat()
        guard fstat(fd, &created) == 0 else {
            let code = errno
            try? handle.close()
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
        do {
            try handle.write(contentsOf: bytes)
            try handle.synchronize()
            var info = stat()
            guard fstat(fd, &info) == 0, (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
                  info.st_uid == geteuid(), info.st_nlink == 1, info.st_size == Int64(bytes.count) else {
                throw CocoaError(.fileWriteUnknown)
            }
            let identity = StagedIdentity(info)
            try handle.close()
            return (temp, identity)
        } catch {
            try? handle.close()
            var current = stat()
            if lstat(temp.path, &current) == 0,
               current.st_dev == created.st_dev, current.st_ino == created.st_ino,
               current.st_uid == geteuid(), (current.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
               current.st_nlink == 1 {
                if Darwin.unlink(temp.path) != 0, errno != ENOENT {
                    NSLog("Desktop Zones retained an incomplete staging file: %d", errno)
                }
            }
            throw error
        }
    }
}

enum RoutineBackupStore {
    static let slotCount = 8

    private struct Slot {
        let url: URL
        let expected: Data?
        let identity: ManagedStateFile.StagedIdentity?
    }

    private static func identity(at url: URL) throws -> ManagedStateFile.StagedIdentity? {
        var info = stat()
        if lstat(url.path, &info) != 0 {
            guard errno == ENOENT else { throw CocoaError(.fileReadNoPermission) }
            return nil
        }
        guard (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
              info.st_uid == geteuid(), info.st_nlink == 1 else {
            throw CocoaError(.fileWriteNoPermission)
        }
        return ManagedStateFile.StagedIdentity(info)
    }

    private static func requireCurrent(_ slot: Slot) throws {
        guard try identity(at: slot.url) == slot.identity else {
            throw CocoaError(.fileWriteUnknown)
        }
    }

    private static func requireMoved(_ slot: Slot, to destination: URL) throws -> Slot {
        guard let original = slot.identity, let moved = try identity(at: destination),
              original.device == moved.device, original.inode == moved.inode,
              original.size == moved.size, original.mode == moved.mode,
              original.owner == moved.owner, original.links == moved.links,
              original.modifiedSeconds == moved.modifiedSeconds,
              original.modifiedNanoseconds == moved.modifiedNanoseconds,
              original.birthSeconds == moved.birthSeconds,
              original.birthNanoseconds == moved.birthNanoseconds else {
            throw CocoaError(.fileWriteUnknown)
        }
        let result = Slot(url: destination, expected: slot.expected, identity: moved)
        try requireCurrent(result)
        return result
    }

    private static func select(directory: URL, prefix: String, validate: (Data) throws -> Void) throws -> Slot {
        guard directory.isFileURL, !prefix.isEmpty, !prefix.contains("/") else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        var candidates: [(url: URL, identity: ManagedStateFile.StagedIdentity)] = []
        for index in 0..<slotCount {
            let url = directory.appendingPathComponent("\(prefix)slot-\(index).json")
            guard let current = try identity(at: url) else {
                return Slot(url: url, expected: nil, identity: nil)
            }
            candidates.append((url, current))
        }
        candidates.sort {
            if $0.identity.modifiedSeconds != $1.identity.modifiedSeconds {
                return $0.identity.modifiedSeconds < $1.identity.modifiedSeconds
            }
            if $0.identity.modifiedNanoseconds != $1.identity.modifiedNanoseconds {
                return $0.identity.modifiedNanoseconds < $1.identity.modifiedNanoseconds
            }
            return $0.url.lastPathComponent < $1.url.lastPathComponent
        }
        for candidate in candidates {
            do {
                guard let bytes = try ManagedStateFile.read(candidate.url) else {
                    throw CocoaError(.fileReadUnknown)
                }
                try validate(bytes)
                let slot = Slot(url: candidate.url, expected: bytes, identity: candidate.identity)
                try requireCurrent(slot)
                return slot
            } catch {
                NSLog("Desktop Zones retained an invalid backup slot %@: %@", candidate.url.lastPathComponent, error.localizedDescription)
            }
        }
        throw CocoaError(.fileWriteNoPermission)
    }

    static func requireAvailable(directory: URL, prefix: String, validate: (Data) throws -> Void) throws {
        let slot = try select(directory: directory, prefix: prefix, validate: validate)
        try requireCurrent(slot)
    }

    @discardableResult
    static func save(_ bytes: Data, directory: URL, prefix: String,
                     validate: (Data) throws -> Void) throws -> URL {
        try validate(bytes)
        let slot = try select(directory: directory, prefix: prefix, validate: validate)
        let prepared = try ManagedStateFile.prepareExclusive(bytes, at: slot.url)
        defer { ManagedStateFile.discardPrepared(prepared) }
        try requireCurrent(slot)
        try ManagedStateFile.publishReplacement(prepared, expected: slot.expected) {
            try requireCurrent(slot)
        }
        try ManagedStateFile.verifyExclusive(prepared)
        return slot.url
    }

    static func archive(_ source: URL, expected: Data, prefix: String,
                        validateSource: () throws -> Void = {},
                        validate: (Data) throws -> Void) throws {
        guard let sourceIdentity = try identity(at: source) else { throw CocoaError(.fileReadUnknown) }
        let active = Slot(url: source, expected: expected, identity: sourceIdentity)
        try validateSource()
        try validate(expected)
        try requireCurrent(active)
        let directory = source.deletingLastPathComponent()
        let slot = try select(directory: directory, prefix: prefix, validate: validate)
        guard slot.url.standardizedFileURL != source.standardizedFileURL else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        try requireCurrent(active)
        var displaced: Slot?
        if let old = slot.expected {
            let temporary = directory.appendingPathComponent(".routine-rotation-\(UUID().uuidString).tmp")
            try requireCurrent(slot)
            try ManagedStateFile.archive(slot.url, to: temporary, expected: old) {
                try requireCurrent(slot)
            }
            displaced = try requireMoved(slot, to: temporary)
        }
        do {
            try requireCurrent(active)
            try ManagedStateFile.archive(source, to: slot.url, expected: expected) {
                try validateSource()
                try requireCurrent(active)
            }
            _ = try requireMoved(active, to: slot.url)
        } catch {
            if let displaced, let old = displaced.expected, !ManagedStateFile.existsOrUncertain(slot.url) {
                do {
                    try requireCurrent(displaced)
                    try ManagedStateFile.archive(displaced.url, to: slot.url, expected: old) {
                        try requireCurrent(displaced)
                    }
                    _ = try requireMoved(displaced, to: slot.url)
                } catch { NSLog("Desktop Zones retained displaced backup after failed archive: %@", error.localizedDescription) }
            }
            throw error
        }
        if let displaced {
            do {
                try requireCurrent(displaced)
                guard try ManagedStateFile.read(displaced.url) == displaced.expected else {
                    throw CocoaError(.fileWriteUnknown)
                }
                try requireCurrent(displaced)
                guard Darwin.unlink(displaced.url.path) == 0 else {
                    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                }
            } catch {
                NSLog("Desktop Zones retained displaced backup after cleanup failure: %@", error.localizedDescription)
            }
        }
    }

    static func validateLayout(_ bytes: Data) throws {
        let document = try JSONDecoder().decode(LayoutDocument.self, from: bytes)
        guard document.version == LayoutDocument.currentVersion, LayoutValidation.valid(document.zones) else {
            throw CocoaError(.fileReadCorruptFile)
        }
    }

    static func validateUndo(_ bytes: Data) throws {
        let document = try JSONDecoder().decode(FileArrangementUndoDocument.self, from: bytes)
        guard document.isValidForWrites else { throw CocoaError(.fileReadCorruptFile) }
    }

    static func validateJournal(_ bytes: Data) throws {
        let document = try JSONDecoder().decode(PendingFinderTransaction.self, from: bytes)
        guard document.isValid else { throw CocoaError(.fileReadCorruptFile) }
    }
}

@MainActor
final class LayoutStore {
    private(set) var zones: [Zone]
    private(set) var nextOffset = 0

    private let storageURL: URL
    private let readOnly: Bool
    private var viewport: CGSize
    private var displayViewports: [String: CGSize] = [:]
    private var primaryDisplayID: String?
    private var saveTimer: Timer?
    private var saveGeneration: UInt64 = 0
    private var saveInFlight = false
    private(set) var isReplacing = false
    private(set) var isExporting = false
    private(set) var isReadingImport = false
    private var queuedSaveGeneration: UInt64?
    private nonisolated static let saveQueue = DispatchQueue(label: "com.steven.DesktopZones.layout-save", qos: .utility)
    private(set) var writesBlocked = false
    private(set) var lastPersistenceError: String?
    private(set) var loadedValidDocument = false
    private var lastSavedData: Data?
    private var lastSavedVersion: ManagedStateFile.OwnedFileVersion?

    init(storageURL: URL = LayoutStore.defaultStorageURL, viewport: CGSize, readOnly: Bool = false) {
        self.storageURL = storageURL
        self.readOnly = readOnly
        self.writesBlocked = readOnly
        self.viewport = viewport
        self.zones = Self.freshDefaults(in: viewport)
        load()
    }

    nonisolated static var defaultStorageURL: URL {
        let applicationSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support", isDirectory: true)
        return applicationSupport
            .appendingPathComponent("DesktopZones", isDirectory: true)
            .appendingPathComponent("layout.json", isDirectory: false)
    }

    func addZone(on displayID: String? = nil) {
        guard !writesBlocked, !isReplacing, zones.count < 512 else { return }
        if let displayID, displayViewports[displayID] == nil { return }
        let target = displayID ?? primaryDisplayID
        let size = target.flatMap { displayViewports[$0] } ?? viewport
        let result = ZoneLayout.newZone(existing: zones, in: size, offsetIndex: nextOffset)
        var zone = result.0
        zone.displayID = target
        let candidate = zones + [zone]
        guard LayoutValidation.valid(candidate) else { lastPersistenceError = "Invalid zone geometry."; return }
        zones = candidate
        nextOffset = result.1
        scheduleSave()
    }

    func reset(validateContext: @MainActor () throws -> Void = {}) async throws {
        guard !writesBlocked, !isReplacing else { throw LayoutError.invalidDocument }
        let candidate = ZoneLayout.defaultZones(in: viewport).map { original in
            var zone = original
            zone.displayID = primaryDisplayID
            zone.id = "zone-" + UUID().uuidString.lowercased()
            return zone
        }
        try await replaceLayout(candidate, reason: "reset", validateContext: validateContext)
    }

    func delete(id: String) {
        guard !writesBlocked, !isReplacing else { return }
        guard zones.contains(where: { $0.id == id }) else { return }
        zones.removeAll { $0.id == id }
        scheduleSave()
    }

    func move(id: String, x: CGFloat, y: CGFloat) {
        guard x.isFinite, y.isFinite else { return }
        update(id: id, transform: { zone in
            let size = viewportFor(zone)
            return ZoneLayout.move(ZoneLayout.clamp(zone, to: size), toX: x, y: y, in: size)
        })
    }

    func resize(id: String, width: CGFloat, height: CGFloat) {
        guard width.isFinite, height.isFinite else { return }
        update(id: id, transform: { zone in
            let size = viewportFor(zone)
            return ZoneLayout.resize(ZoneLayout.clamp(zone, to: size), width: width, height: height, in: size)
        })
    }

    // Persist display assignment once; disconnected zones remain in storage untouched.
    func updateDisplays(_ sizes: [String: CGSize], primary: String) {
        guard let size = sizes[primary], !primary.isEmpty,
              sizes.allSatisfy({ !$0.key.isEmpty && $0.value.width.isFinite && $0.value.height.isFinite &&
                  $0.value.width > 0 && $0.value.height > 0 }) else { return }
        displayViewports = sizes
        primaryDisplayID = primary
        viewport = size
        var changed = false
        if !writesBlocked, zones.contains(where: { $0.displayID == nil }), lastSavedData != nil {
            do {
                try verifyDiskBaseline()
                try backupCurrent(reason: "display-migration")
            }
            catch { writesBlocked = true; lastPersistenceError = error.localizedDescription }
        }
        for index in zones.indices where zones[index].displayID == nil {
            zones[index].displayID = primary
            changed = true
        }
        if changed { scheduleSave() }
    }

    func zones(on displayID: String) -> [Zone] {
        guard let size = displayViewports[displayID] else { return [] }
        return zones.filter { $0.displayID == displayID }.map { ZoneLayout.clamp($0, to: size) }
    }

    func rename(id: String, name: String?) {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        update(id: id, transform: { original in
            var zone = original
            zone.name = trimmed.flatMap { $0.isEmpty ? nil : String($0.prefix(256)) }
            return zone
        })
    }

    func setCollapsed(id: String, collapsed: Bool) {
        update(id: id, transform: { original in
            var zone = original
            zone.collapsed = collapsed ? true : nil
            return zone
        })
    }

    @discardableResult
    func configure(id: String, transparency: Double?, extensions: [String], exclusions: [String]) -> Bool {
        guard transparency.map({ $0.isFinite && (0...1).contains($0) }) ?? true else {
            lastPersistenceError = "Invalid zone transparency."
            return false
        }
        return update(id: id) { original in
            var zone = original
            zone.transparencyOverride = transparency.map { min(max($0, 0), 1) }
            zone.extensionRules = extensions.isEmpty ? nil : extensions
            zone.excludedNames = exclusions.isEmpty ? nil : exclusions
            return zone
        }
    }

    @discardableResult
    func transfer(id: String, to displayID: String) -> Bool {
        guard !writesBlocked, !isReplacing, let size = displayViewports[displayID],
              let index = zones.firstIndex(where: { $0.id == id }) else { return false }
        var zone = zones[index]
        zone.displayID = displayID
        var candidate = zones
        candidate[index] = ZoneLayout.clamp(zone, to: size)
        guard LayoutValidation.valid(candidate) else { lastPersistenceError = "Invalid zone geometry."; return false }
        if candidate != zones {
            zones = candidate
            scheduleSave()
        }
        return true
    }

    /// The same portable document is used for named snapshots and import/export.
    enum ExportConsentError: LocalizedError {
        case destinationChanged
        var errorDescription: String? { "Export destination changed after confirmation. No export was published." }
    }

    struct ExportBaseline: Sendable {
        fileprivate let destination: URL
        fileprivate let bytes: Data?
        fileprivate let identity: ManagedStateFile.OwnedFileVersion?
        var replacesExisting: Bool { identity != nil }
    }

    func captureExportBaseline(to url: URL) throws -> ExportBaseline {
        guard url.isFileURL, !isManagedStateURL(url) else { throw LayoutError.invalidDocument }
        let destination = url.deletingLastPathComponent().resolvingSymlinksInPath()
            .appendingPathComponent(url.lastPathComponent).standardizedFileURL
        guard !isManagedStateURL(destination) else { throw LayoutError.invalidDocument }
        let identity = ManagedStateFile.existsOrUncertain(destination) ? try ManagedStateFile.ownedVersion(at: destination) : nil
        let bytes = try ManagedStateFile.read(destination)
        let result = ExportBaseline(destination: destination, bytes: bytes, identity: identity)
        try Self.requireExportBaseline(result)
        return result
    }

    private nonisolated static func requireExportBaseline(_ baseline: ExportBaseline) throws {
        if let identity = baseline.identity, let bytes = baseline.bytes {
            do { try ManagedStateFile.requireOwnedVersion(identity, at: baseline.destination, bytes: bytes) }
            catch { throw ExportConsentError.destinationChanged }
        } else {
            guard baseline.identity == nil, baseline.bytes == nil,
                  !ManagedStateFile.existsOrUncertain(baseline.destination) else { throw ExportConsentError.destinationChanged }
        }
    }

    func exportLayout(to url: URL, expected: ExportBaseline? = nil,
                      validateContext: @MainActor () throws -> Void = {}) async throws {
        guard url.isFileURL, !isExporting, !isReplacing, !isManagedStateURL(url) else {
            throw LayoutError.invalidDocument
        }
        try Task.checkCancellation()
        try validateContext()
        let destination = url.deletingLastPathComponent().resolvingSymlinksInPath()
            .appendingPathComponent(url.lastPathComponent).standardizedFileURL
        guard !isManagedStateURL(destination) else { throw LayoutError.invalidDocument }
        let baseline = try expected ?? captureExportBaseline(to: url)
        guard baseline.destination == destination else { throw ExportConsentError.destinationChanged }
        try Self.requireExportBaseline(baseline)
        let snapshot = zones
        isExporting = true
        defer { isExporting = false }
        let result: ExportPreparation = try await withCheckedThrowingContinuation { continuation in
            Self.saveQueue.async {
                continuation.resume(with: Result {
                    try Self.requireExportBaseline(baseline)
                    let prepared = try ManagedStateFile.prepareExclusive(Self.encode(snapshot), at: destination)
                    return ExportPreparation(prepared: prepared, expected: baseline.bytes)
                })
            }
        }
        defer { ManagedStateFile.discardPrepared(result.prepared) }
        try Task.checkCancellation()
        try validateContext()
        guard snapshot == zones, !isReplacing,
              !isManagedStateURL(url), !isManagedStateURL(destination),
              url.deletingLastPathComponent().resolvingSymlinksInPath()
                .appendingPathComponent(url.lastPathComponent).standardizedFileURL == destination else {
            throw LayoutError.invalidDocument
        }
        try ManagedStateFile.publishReplacement(result.prepared, expected: result.expected) {
            try Self.requireExportBaseline(baseline)
        }
        try ManagedStateFile.verifyExclusive(result.prepared)
    }

    private struct ExportPreparation: Sendable {
        let prepared: ManagedStateFile.PreparedExclusive
        let expected: Data?
    }

    enum ImportConsentError: LocalizedError {
        case sourceChanged
        var errorDescription: String? { "Import source changed after confirmation. No layout was imported." }
    }

    struct ImportSnapshot: Sendable {
        fileprivate let input: ManagedStateFile.ReadSnapshot
        fileprivate let requested: URL
        fileprivate let destination: URL
        fileprivate let document: LayoutDocument
    }

    func readImportData(from url: URL) async throws -> ImportSnapshot {
        guard url.isFileURL, !writesBlocked, !isReplacing, !isReadingImport else {
            throw LayoutError.invalidDocument
        }
        try Task.checkCancellation()
        let destination = storageURL
        isReadingImport = true
        defer { isReadingImport = false }
        let result: ImportSnapshot = try await withCheckedThrowingContinuation { continuation in
            Self.saveQueue.async {
                continuation.resume(with: Result {
                    let source = url.resolvingSymlinksInPath().standardizedFileURL
                    guard source.path.caseInsensitiveCompare(destination.resolvingSymlinksInPath().standardizedFileURL.path) != .orderedSame,
                          let input = try ManagedStateFile.captureReadable(at: source) else {
                        throw LayoutError.invalidDocument
                    }
                    let document = try JSONDecoder().decode(LayoutDocument.self, from: input.bytes)
                    guard document.version == LayoutDocument.currentVersion, LayoutValidation.valid(document.zones) else {
                        throw LayoutError.invalidDocument
                    }
                    return ImportSnapshot(input: input, requested: url.standardizedFileURL,
                        destination: destination.standardizedFileURL, document: document)
                })
            }
        }
        try Task.checkCancellation()
        guard !writesBlocked, !isReplacing else { throw LayoutError.invalidDocument }
        return result
    }

    func importLayout(from url: URL, expected: ImportSnapshot? = nil,
                      validateContext: @MainActor () throws -> Void = {}) async throws {
        guard !writesBlocked, !isReplacing else { throw LayoutError.invalidDocument }
        try validateContext()
        let original = zones
        let originalPrimary = primaryDisplayID
        let input: ImportSnapshot
        if let expected { input = expected }
        else { input = try await readImportData(from: url) }
        guard !writesBlocked, !isReplacing, original == zones, originalPrimary == primaryDisplayID,
              input.requested == url.standardizedFileURL,
              input.destination == storageURL.standardizedFileURL else { throw CancellationError() }
        var imported = input.document.zones
        for index in imported.indices where imported[index].displayID == nil {
            imported[index].displayID = primaryDisplayID
        }
        try await replaceLayout(imported, reason: "import", validateContext: {
            try validateContext()
            guard url.resolvingSymlinksInPath().standardizedFileURL == input.input.source,
                  input.input.source.path.caseInsensitiveCompare(self.storageURL.resolvingSymlinksInPath().standardizedFileURL.path) != .orderedSame else {
                throw ImportConsentError.sourceChanged
            }
            do { try input.input.requireCurrent() }
            catch { throw ImportConsentError.sourceChanged }
        })
    }

    func restoreProfile(_ profile: NamedLayoutProfile, topology: LayoutTopology,
                        validateContext: @MainActor () throws -> Void = {}) async throws {
        guard !writesBlocked, !isReplacing else { throw LayoutProfileError.invalid }
        let merged = try LayoutProfileStore.merged(profile: profile, topology: topology, current: zones)
        try await replaceLayout(merged, reason: "profile", validateContext: validateContext)
    }

    private func replaceLayout(_ candidate: [Zone], reason: String,
                               validateContext: @MainActor () throws -> Void) async throws {
        guard !writesBlocked, !isReplacing, LayoutValidation.valid(candidate) else { throw LayoutError.invalidDocument }
        try Task.checkCancellation()
        try validateContext()
        try verifyDiskBaseline()
        if candidate == zones {
            guard confirmPersistedLayout() else { throw LayoutError.externalChange }
            return
        }
        discardScheduledSave()
        let generation = saveGeneration
        let previous = zones
        let previousViewport = viewport
        let previousDisplays = displayViewports
        let previousPrimary = primaryDisplayID
        let expected = lastSavedData
        let expectedVersion = lastSavedVersion
        let destination = storageURL
        isReplacing = true
        var committed = false
        defer {
            isReplacing = false
            // A failed replacement must not discard an earlier unsaved edit.
            if !committed, !writesBlocked, hasUnsavedChanges { scheduleSave() }
        }
        do {
            let prepared: ManagedStateFile.PreparedExclusive = try await withCheckedThrowingContinuation { continuation in
                Self.saveQueue.async {
                    continuation.resume(with: Result {
                        try Self.requireDiskVersion(at: destination, bytes: expected, version: expectedVersion)
                        let directory = destination.deletingLastPathComponent()
                        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                        let replacement = try Self.encode(candidate)
                        try RoutineBackupStore.save(Self.encode(previous), directory: directory,
                            prefix: "layout.before-\(reason)-", validate: RoutineBackupStore.validateLayout)
                        return try ManagedStateFile.prepareExclusive(replacement, at: destination)
                    })
                }
            }
            defer { ManagedStateFile.discardPrepared(prepared) }
            try Task.checkCancellation()
            guard saveGeneration == generation, zones == previous, viewport == previousViewport,
                  displayViewports == previousDisplays, primaryDisplayID == previousPrimary,
                  lastSavedData == expected, lastSavedVersion == expectedVersion, !writesBlocked else { throw CancellationError() }
            try validateContext()
            guard saveGeneration == generation, zones == previous, viewport == previousViewport,
                  displayViewports == previousDisplays, primaryDisplayID == previousPrimary,
                  lastSavedData == expected, lastSavedVersion == expectedVersion, !writesBlocked else { throw CancellationError() }
            try verifyDiskBaseline()
            try ManagedStateFile.publishReplacement(prepared, expected: expected) {
                try self.verifyDiskBaseline()
            }
            let publishedVersion = try ManagedStateFile.verifyExclusive(prepared)
            lastSavedData = prepared.bytes
            lastSavedVersion = publishedVersion
            zones = candidate
            nextOffset = 0
            lastPersistenceError = nil
            committed = true
        } catch {
            // If publication or an independent edit made the old baseline
            // uncertain, fail closed instead of retrying against stale bytes.
            do { try verifyDiskBaseline() } catch { throw error }
            if !(error is CancellationError) { lastPersistenceError = error.localizedDescription }
            throw error
        }
    }

    private func encodedLayout(_ zones: [Zone]) throws -> Data {
        try Self.encode(zones)
    }

    private nonisolated static func encode(_ zones: [Zone]) throws -> Data {
        guard LayoutValidation.valid(zones) else { throw LayoutError.invalidDocument }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(LayoutDocument(version: LayoutDocument.currentVersion, zones: zones))
    }

    private func viewportFor(_ zone: Zone) -> CGSize {
        zone.displayID.flatMap { displayViewports[$0] } ?? viewport
    }

    func updateViewport(_ size: CGSize) {
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else { return }
        viewport = size
        let updated = zones.map { $0.displayID == nil ? ZoneLayout.clamp($0, to: size) : $0 }
        guard updated != zones else { return }
        zones = updated
        scheduleSave()
    }

    func discardScheduledSave() {
        saveGeneration &+= 1
        queuedSaveGeneration = nil
        saveTimer?.invalidate()
        saveTimer = nil
    }

    func flushSave() {
        guard !isReplacing else { return }
        discardScheduledSave()
        save()
    }

    @discardableResult
    private func update(id: String, transform: (Zone) -> Zone) -> Bool {
        guard !writesBlocked, !isReplacing, let index = zones.firstIndex(where: { $0.id == id }) else {
            if lastPersistenceError == nil { lastPersistenceError = "Layout is read-only or the zone is unavailable." }
            return false
        }
        var candidate = zones
        candidate[index] = transform(zones[index])
        guard LayoutValidation.valid(candidate) else { lastPersistenceError = "Invalid zone settings."; return false }
        if candidate != zones {
            zones = candidate
            scheduleSave()
        }
        return true
    }

    private func scheduleSave() {
        discardScheduledSave()
        guard !writesBlocked else { return }
        let generation = saveGeneration
        saveTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.saveGeneration == generation else { return }
                self.saveTimer = nil
                await self.saveInBackground(generation: generation)
            }
        }
    }

    private struct BackgroundSave: Sendable {
        let bytes: Data
        let prepared: ManagedStateFile.PreparedExclusive?
    }

    private nonisolated static func prepareSave(zones: [Zone], url: URL, expected: Data?,
                                               expectedVersion: ManagedStateFile.OwnedFileVersion?) async throws -> BackgroundSave {
        try await withCheckedThrowingContinuation { continuation in
            saveQueue.async {
                continuation.resume(with: Result {
                    let bytes = try Self.encode(zones)
                    try Self.requireDiskVersion(at: url, bytes: expected, version: expectedVersion)
                    guard bytes != expected else { return BackgroundSave(bytes: bytes, prepared: nil) }
                    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                    let prepared = try ManagedStateFile.prepareExclusive(bytes, at: url)
                    return BackgroundSave(bytes: bytes, prepared: prepared)
                })
            }
        }
    }

    private func saveInBackground(generation: UInt64, onPrepared: @MainActor () -> Void = {}) async {
        guard generation == saveGeneration, !writesBlocked, !isReplacing else { return }
        guard !saveInFlight else { queuedSaveGeneration = generation; return }
        saveInFlight = true
        defer {
            saveInFlight = false
            if let queued = queuedSaveGeneration {
                queuedSaveGeneration = nil
                Task { @MainActor [weak self] in
                    await self?.saveInBackground(generation: queued)
                }
            }
        }
        let snapshot = zones
        let expected = lastSavedData
        let expectedVersion = lastSavedVersion
        do {
            let result = try await Self.prepareSave(zones: snapshot, url: storageURL,
                expected: expected, expectedVersion: expectedVersion)
            defer { if let prepared = result.prepared { ManagedStateFile.discardPrepared(prepared) } }
            onPrepared()
            // Staging has no effect on the active layout. A newer edit,
            // explicit flush, reset, import or quit invalidates this generation.
            guard generation == saveGeneration, !writesBlocked, !isReplacing, !Task.isCancelled,
                  zones == snapshot, lastSavedData == expected, lastSavedVersion == expectedVersion else { return }
            try verifyDiskBaseline()
            if let prepared = result.prepared {
                try ManagedStateFile.publishReplacement(prepared, expected: expected) {
                    try self.verifyDiskBaseline()
                }
                let publishedVersion = try ManagedStateFile.verifyExclusive(prepared)
                lastSavedData = result.bytes
                lastSavedVersion = publishedVersion
            }
            lastPersistenceError = nil
        } catch {
            guard generation == saveGeneration, !Task.isCancelled else { return }
            do { try verifyDiskBaseline() } catch { return }
            lastPersistenceError = error.localizedDescription
            NSLog("Desktop Zones background layout save failed: %@", error.localizedDescription)
        }
    }

    // Explicit flushes remain synchronous for quit and Finder authorization.
    // The observer also permits deterministic regression tests at the
    // preparation/publication boundary; it cannot bypass generation checks.
    func savePendingInBackground(onPrepared: @MainActor () -> Void = {}) async {
        guard !writesBlocked, !isReplacing, !saveInFlight else { return }
        discardScheduledSave()
        await saveInBackground(generation: saveGeneration, onPrepared: onPrepared)
    }

    private func load() {
        do {
            let version = ManagedStateFile.existsOrUncertain(storageURL)
                ? try ManagedStateFile.ownedVersion(at: storageURL) : nil
            let bytes = try ManagedStateFile.read(storageURL)
            try Self.requireDiskVersion(at: storageURL, bytes: bytes, version: version)
            guard let data = bytes else { save(); return }
            lastSavedData = data
            lastSavedVersion = version
            struct Header: Decodable { let version: Int }
            let header = try JSONDecoder().decode(Header.self, from: data)
            guard header.version == LayoutDocument.currentVersion else {
                // A future-format layout is not corrupt. Never replace it with a default.
                writesBlocked = true
                lastPersistenceError = "Unsupported layout version. Original file preserved."
                return
            }
            let document = try JSONDecoder().decode(LayoutDocument.self, from: data)
            guard LayoutValidation.valid(document.zones) else { throw LayoutError.invalidDocument }
            zones = document.zones.map { $0.displayID == nil ? ZoneLayout.clamp($0, to: viewport) : $0 }
            lastSavedData = data
            loadedValidDocument = true
        } catch {
            NSLog("Desktop Zones could not load layout: \(error.localizedDescription)")
            writesBlocked = readOnly || lastSavedData == nil || !backupInvalidLayout()
            if writesBlocked { lastPersistenceError = error.localizedDescription }
            zones = Self.freshDefaults(in: viewport)
            save()
        }
    }

    private func save(encoded: Data? = nil) {
        guard !writesBlocked else { return }
        do {
            let data = try encoded ?? encodedLayout(zones)
            try verifyDiskBaseline()
            if data != lastSavedData {
                try FileManager.default.createDirectory(at: storageURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true)
                let prepared = try ManagedStateFile.prepareExclusive(data, at: storageURL)
                defer { ManagedStateFile.discardPrepared(prepared) }
                try ManagedStateFile.publishReplacement(prepared, expected: lastSavedData) {
                    try self.verifyDiskBaseline()
                }
                let publishedVersion = try ManagedStateFile.verifyExclusive(prepared)
                lastSavedData = data
                lastSavedVersion = publishedVersion
            }
            lastPersistenceError = nil
        } catch {
            // Publication may have reached disk before verification failed.
            // Revalidate the retained baseline before allowing another write.
            do { try verifyDiskBaseline() } catch { return }
            lastPersistenceError = error.localizedDescription
            NSLog("Desktop Zones could not save layout: \(error.localizedDescription)")
        }
    }

    private func isManagedStateURL(_ url: URL) -> Bool {
        // Resolve the parent independently: a leaf symlink (including a
        // dangling one) must not hide a protected filename under a directory alias.
        func aliases(_ path: URL) -> [URL] {
            [path.standardizedFileURL, path.resolvingSymlinksInPath().standardizedFileURL,
             path.deletingLastPathComponent().resolvingSymlinksInPath()
                .appendingPathComponent(path.lastPathComponent).standardizedFileURL]
        }
        let targets = aliases(url)
        let livePaths = aliases(storageURL)
        // A layout export must not replace the inode carrying either flock,
        // or the app's legacy login registration, even through a parent alias.
        let protectedEndpoints = [
            SingleInstanceGuard.lockURL(identifier: SingleInstanceGuard.applicationIdentifier),
            SingleInstanceGuard.lockURL(identifier: SingleInstanceGuard.finderWorkerIdentifier),
            FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
                .appendingPathComponent("\(LoginItemManager.legacyLabel).plist")
        ].flatMap(aliases)
        if targets.contains(where: { target in
            protectedEndpoints.contains { target.path.caseInsensitiveCompare($0.path) == .orderedSame }
        }) { return true }
        // Check the lexical path as well as symlink destinations. A managed
        // filename must remain protected even if it is itself a symlink.
        for target in targets {
            for live in livePaths {
                if target.path.caseInsensitiveCompare(live.path) == .orderedSame { return true }
                guard target.deletingLastPathComponent().path.caseInsensitiveCompare(live.deletingLastPathComponent().path) == .orderedSame else { continue }
                let name = target.lastPathComponent.lowercased()
                if name == "layout-profiles.json" || name.hasPrefix("layout-profiles.previous-") ||
                    name.hasPrefix("layout.before-") || name.hasPrefix("layout.corrupt-") ||
                    name.hasPrefix("persistent-membership") || name.hasPrefix("file-organization-") ||
                    name.hasPrefix("native-hide-") || name.hasPrefix(".state-") || name.hasPrefix(".routine-rotation-") { return true }
            }
        }
        return false
    }

    /// Coordinate writes must not rely on an unsaved in-memory layout.
    /// Flush the debounced edit, then require exact persisted bytes.
    func confirmPersistedLayout() -> Bool {
        guard !writesBlocked, !isReplacing else { return false }
        do {
            let encoded = try encodedLayout(zones)
            if encoded == lastSavedData {
                discardScheduledSave()
                try verifyDiskBaseline()
                lastPersistenceError = nil
                return true
            }
            discardScheduledSave()
            save(encoded: encoded)
            // save() verifies the replacement bytes before reporting success.
            return lastPersistenceError == nil && !writesBlocked && lastSavedData == encoded
        } catch {
            lastPersistenceError = error.localizedDescription
            return false
        }
    }

    /// CLI acceptance runs with layout writes disabled. Before permitting
    /// any Finder mutation, require an already-migrated on-disk document
    /// and verify that the exact original bytes are still present.
    func confirmInspectionBaseline() -> Bool {
        guard readOnly, loadedValidDocument, let lastSavedData,
              let document = try? JSONDecoder().decode(LayoutDocument.self, from: lastSavedData),
              document.version == LayoutDocument.currentVersion,
              LayoutValidation.valid(document.zones),
              document.zones.allSatisfy({ $0.displayID != nil }),
              document.zones == zones else { return false }
        do {
            try Self.requireDiskVersion(at: storageURL, bytes: lastSavedData, version: lastSavedVersion)
            return true
        } catch { return false }
    }

    var hasUnsavedChanges: Bool {
        guard !readOnly else { return false }
        guard let bytes = try? encodedLayout(zones) else { return true }
        return bytes != lastSavedData
    }

    func confirmDiskBaseline() -> Bool {
        guard !writesBlocked, !isReplacing else { return false }
        do { try verifyDiskBaseline(); return true }
        catch { return false }
    }

    private nonisolated static func requireDiskVersion(at url: URL, bytes: Data?,
                                                       version: ManagedStateFile.OwnedFileVersion?) throws {
        do { try ManagedStateFile.requireEndpointVersion(version, at: url, bytes: bytes) }
        catch { throw LayoutError.externalChange }
    }

    private func verifyDiskBaseline() throws {
        // Identity plus bytes detects independently replaced files, not just
        // different JSON. The final rename is not an OS-level compare-and-swap.
        do {
            try Self.requireDiskVersion(at: storageURL, bytes: lastSavedData, version: lastSavedVersion)
        } catch {
            writesBlocked = true
            lastPersistenceError = error.localizedDescription
            throw error
        }
    }

    private func backupInvalidLayout() -> Bool {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        let uniqueSuffix = UUID().uuidString.prefix(8)
        let filename = "layout.corrupt-\(formatter.string(from: Date()))-\(uniqueSuffix).json"
        let backupURL = storageURL.deletingLastPathComponent()
            .appendingPathComponent(filename)
        do {
            guard let baseline = lastSavedData else { return false }
            try Self.requireDiskVersion(at: storageURL, bytes: baseline, version: lastSavedVersion)
            try ManagedStateFile.createExclusive(baseline, at: backupURL)
            NSLog("Desktop Zones backed up invalid layout to \(backupURL.path)")
            return true
        } catch {
            NSLog("Desktop Zones could not back up invalid layout; writes disabled: \(error.localizedDescription)")
            return false
        }
    }

    private static func freshDefaults(in viewport: CGSize) -> [Zone] {
        ZoneLayout.defaultZones(in: viewport).map { original in
            var zone = original
            zone.id = "zone-" + UUID().uuidString.lowercased()
            return zone
        }
    }

    private func backupCurrent(reason: String) throws {
        let directory = storageURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data: Data
        if reason == "display-migration", let lastSavedData { data = lastSavedData }
        else { data = try encodedLayout(zones) }
        try RoutineBackupStore.save(data, directory: directory,
            prefix: "layout.before-\(reason)-", validate: RoutineBackupStore.validateLayout)
    }

    private enum LayoutError: LocalizedError {
        case invalidDocument, externalChange
        var errorDescription: String? {
            switch self {
            case .invalidDocument: "Invalid layout document or protected state path."
            case .externalChange: "Layout changed on disk; automatic writes disabled. Restart to reload."
            }
        }
    }
}
