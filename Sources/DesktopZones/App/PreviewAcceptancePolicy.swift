import Foundation
import Darwin

enum PreviewAcceptancePolicy {
    enum Command: String, CaseIterable {
        case scan = "--preview-scan-and-quit"
        case plan = "--preview-plan-and-quit"
        case arrange = "--preview-arrange-and-quit"
        case undo = "--preview-undo-and-quit"
        case resize = "--preview-resize-matrix-and-quit"

        var reportName: String {
            switch self {
            case .scan: return "scan-report.txt"
            case .plan: return "plan-report.txt"
            case .arrange: return "arrange-report.txt"
            case .undo: return "undo-report.txt"
            case .resize: return "resize-matrix-report.txt"
            }
        }
    }

    enum Admission: Equatable {
        case normal, invalid, command(Command)
    }

    static func admission(arguments: [String]) -> Admission {
        let permit = "--allow-finder-coordinate-writes"
        let reserved = arguments.dropFirst().filter { $0.hasPrefix("--preview-") || $0 == permit }
        guard !reserved.isEmpty else { return .normal }
        let commands = reserved.filter { $0 != permit }
        guard commands.count == 1, let raw = commands.first,
              let command = Command(rawValue: raw),
              reserved.filter({ $0 == permit }).count <= 1 else { return .invalid }
        if reserved.contains(permit), command != .arrange && command != .undo { return .invalid }
        return .command(command)
    }

    enum StartupDecision: Equatable {
        case normal, invalid, unavailable(Command), run(Command)
    }

    static let unavailableReport = "BLOCKED: Finder integration is unavailable in this build"

    static func startup(arguments: [String], finderAvailable: Bool) -> StartupDecision {
        switch admission(arguments: arguments) {
        case .normal: return .normal
        case .invalid: return .invalid
        case .command(let command):
            return finderAvailable ? .run(command) : .unavailable(command)
        }
    }

    private struct DirectoryIdentity: Equatable {
        let device: dev_t
        let inode: ino_t
        let owner: uid_t
        let mode: mode_t
    }

    private static func directoryIdentity(_ directory: URL) throws -> DirectoryIdentity {
        var info = stat()
        guard lstat(directory.path, &info) == 0,
              (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR),
              info.st_uid == geteuid(),
              (info.st_mode & mode_t(S_IWGRP | S_IWOTH)) == 0 else {
            throw CocoaError(.fileWriteNoPermission)
        }
        return DirectoryIdentity(device: info.st_dev, inode: info.st_ino, owner: info.st_uid, mode: info.st_mode)
    }

    /// The output contains real file names. Reject an aliased report directory
    /// and bind the replacement to the exact admitted endpoint, not just bytes.
    /// This is not an OS-level compare-and-swap against unrelated writers.
    static func writeReport(_ bytes: Data, command: Command, directory: URL,
                            beforePublication: () throws -> Void = {}) throws {
        guard directory.isFileURL else { throw CocoaError(.fileWriteUnsupportedScheme) }
        let requested = directory.standardizedFileURL
        let parent = requested.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
        let resolved = parent.appendingPathComponent(requested.lastPathComponent, isDirectory: true)
        try FileManager.default.createDirectory(at: resolved, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        let identity = try directoryIdentity(resolved)
        func requireDirectory() throws {
            guard requested.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL == parent,
                  try directoryIdentity(resolved) == identity else { throw CocoaError(.fileWriteUnknown) }
        }
        try requireDirectory()
        let destination = resolved.appendingPathComponent(command.reportName)
        let baseline = try ManagedStateFile.captureEndpoint(at: destination)
        let prepared = try ManagedStateFile.prepareExclusive(bytes, at: destination)
        defer { ManagedStateFile.discardPrepared(prepared) }
        try beforePublication()
        try ManagedStateFile.publishReplacement(prepared, expected: baseline.bytes) {
            try requireDirectory()
            try baseline.requireCurrent(at: destination)
        }
        try requireDirectory()
        try ManagedStateFile.verifyExclusive(prepared)
    }
}
