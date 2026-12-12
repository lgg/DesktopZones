import Darwin
import Foundation

final class SingleInstanceGuard {
    static let applicationIdentifier = "com.steven.DesktopZones"
    static let finderWorkerIdentifier = "com.steven.DesktopZones.finder-worker"

    static func lockURL(identifier: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("\(identifier).instance.lock")
    }

    private let descriptor: Int32

    private init(descriptor: Int32) {
        self.descriptor = descriptor
    }

    static func acquire(identifier: String) -> SingleInstanceGuard? {
        guard !identifier.isEmpty, identifier.utf8.count <= 200,
              identifier.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) ||
                  (97...122).contains($0) || $0 == 45 || $0 == 46 || $0 == 95 }) else { return nil }
        let lockURL = Self.lockURL(identifier: identifier)
        let descriptor = Darwin.open(
            lockURL.path,
            O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW,
            S_IRUSR | S_IWUSR
        )
        guard descriptor >= 0 else { return nil }
        var info = stat()
        guard fstat(descriptor, &info) == 0,
              (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
              info.st_uid == geteuid(), info.st_nlink == 1,
              info.st_mode & mode_t(S_IRWXG | S_IRWXO) == 0,
              flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            Darwin.close(descriptor)
            return nil
        }
        // A path replaced between open and acquisition cannot establish
        // exclusivity for other instances opening the replacement.
        var current = stat()
        guard lstat(lockURL.path, &current) == 0,
              current.st_dev == info.st_dev, current.st_ino == info.st_ino,
              current.st_nlink == 1, current.st_uid == geteuid(),
              (current.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) else {
            flock(descriptor, LOCK_UN)
            Darwin.close(descriptor)
            return nil
        }
        return SingleInstanceGuard(descriptor: descriptor)
    }

    deinit {
        flock(descriptor, LOCK_UN)
        Darwin.close(descriptor)
    }
}
