import AppKit
import Foundation

struct FileArrangementUndoItem: Codable, Equatable, Sendable {
    let name: String
    let originalPosition: [Int]
    let targetPosition: [Int]
}

struct FileArrangementUndoDocument: Codable, Equatable, Sendable {
    static let currentVersion = 1

    let version: Int
    let createdAt: String
    let items: [FileArrangementUndoItem]
    var topology: LayoutTopology? = nil
}

struct FileArrangementExecutionResult: Equatable, Sendable {
    let action: String
    let items: [FinderDesktopEntry]

    var report: String {
        let rows = items.map {
            "  • \($0.name) @ (\($0.position[0]), \($0.position[1]))"
        }.joined(separator: "\n")
        return "\(action): PASS\nVerified items: \(items.count)\n\n\(rows)"
    }
}

@MainActor
final class FileArrangementExecutor {
    private let fileManager: FileManager
    private let undoURL: URL
    var topologyProvider: (() -> LayoutTopology?)?

    init(
        fileManager: FileManager = .default,
        undoURL: URL = FileArrangementExecutor.defaultUndoURL
    ) {
        self.fileManager = fileManager
        self.undoURL = undoURL
    }

    nonisolated static var defaultUndoURL: URL {
        FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first!
            .appendingPathComponent("DesktopZones", isDirectory: true)
            .appendingPathComponent("file-organization-undo.json")
    }

    var canUndo: Bool { fileManager.fileExists(atPath: undoURL.path) }

    func apply(_ preview: FileArrangementPreview) throws -> FileArrangementExecutionResult {
        let topology = topologyProvider?()
        guard topologyProvider == nil || topology != nil else { throw FileOrganizationError.invalidUndoSnapshot }
        guard preview.warnings.isEmpty else {
            throw FileOrganizationError.unsafePreview(preview.warnings)
        }
        let items = preview.moves.map {
            FileArrangementUndoItem(
                name: $0.name,
                originalPosition: $0.originalPosition,
                targetPosition: $0.targetPosition
            )
        }
        guard !items.isEmpty else { throw FileOrganizationError.noMoves }
        guard Set(items.map(\.name)).count == items.count,
              items.allSatisfy({ !$0.name.isEmpty && $0.originalPosition.count == 2 && $0.targetPosition.count == 2 }) else {
            throw FileOrganizationError.invalidUndoSnapshot
        }
        // Keep the preceding verified undo instead of silently replacing the
        // only recovery snapshot on the next attempted arrangement.
        if fileManager.fileExists(atPath: undoURL.path) {
            let previous = undoURL.deletingLastPathComponent().appendingPathComponent("file-organization-undo.previous-\(UUID().uuidString).json")
            try fileManager.copyItem(at: undoURL, to: previous)
        }
        try saveUndo(FileArrangementUndoDocument(
            version: FileArrangementUndoDocument.currentVersion,
            createdAt: ISO8601DateFormatter().string(from: Date()),
            items: items,
            topology: topology
        ))
        return try execute(items: items, action: "ARRANGE")
    }

    func undo() throws -> FileArrangementExecutionResult {
        guard canUndo else { throw FileOrganizationError.noUndoSnapshot }
        let document = try JSONDecoder().decode(
            FileArrangementUndoDocument.self,
            from: Data(contentsOf: undoURL)
        )
        guard document.version == FileArrangementUndoDocument.currentVersion,
              !document.items.isEmpty,
              document.items.allSatisfy({
                  !$0.name.isEmpty
                      && $0.originalPosition.count == 2
                      && $0.targetPosition.count == 2
        }) else {
            throw FileOrganizationError.invalidUndoSnapshot
        }
        if let provider = topologyProvider {
            guard let topology = provider(),
                  document.topology == topology || (document.topology == nil && topology.screens.count == 1) else {
                throw PersistentMembershipError.conflict(["Undo belongs to another display configuration."])
            }
        }
        let snapshot = try FinderMembershipService().scan(zones: [])
        let issues = Self.undoStaleness(
            document: document,
            observed: snapshot.outsideItems
        )
        guard snapshot.failures.isEmpty else {
            throw FileOrganizationError.unsafePreview(snapshot.failures)
        }
        guard issues.isEmpty else {
            let archive = try? quarantineUndoSnapshot()
            throw FileOrganizationError.staleUndoSnapshot(
                issues: issues,
                archivedPath: archive?.path
            )
        }
        return try execute(
            items: document.items.map {
                FileArrangementUndoItem(
                    name: $0.name,
                    originalPosition: $0.targetPosition,
                    targetPosition: $0.originalPosition
                )
            },
            action: "UNDO"
        )
    }

    static func undoStaleness(
        document: FileArrangementUndoDocument,
        observed: [FinderDesktopEntry]
    ) -> [String] {
        var positionsByName: [String: [Int]] = [:]
        for item in observed {
            positionsByName[item.name] = item.position
        }
        return document.items.compactMap { item in
            guard let position = positionsByName[item.name] else {
                return "\(item.name) is missing or unreadable"
            }
            guard position == item.targetPosition else {
                return "\(item.name) moved after the arrangement"
            }
            return nil
        }
    }

    private func saveUndo(_ document: FileArrangementUndoDocument) throws {
        try fileManager.createDirectory(
            at: undoURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(document).write(to: undoURL, options: .atomic)
    }

    private func quarantineUndoSnapshot() throws -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        let archiveURL = undoURL.deletingLastPathComponent().appendingPathComponent(
            "file-organization-undo.stale-\(formatter.string(from: Date())).json"
        )
        try fileManager.moveItem(at: undoURL, to: archiveURL)
        return archiveURL
    }

    private func execute(
        items: [FileArrangementUndoItem],
        action: String
    ) throws -> FileArrangementExecutionResult {
        let script = NSAppleScript(source: Self.appleScript(items: items))
        var errorInfo: NSDictionary?
        guard let descriptor = script?.executeAndReturnError(&errorInfo) else {
            let message = errorInfo?[NSAppleScript.errorMessage] as? String ?? "Unknown AppleScript error"
            let number = errorInfo?[NSAppleScript.errorNumber] as? Int
            throw FileOrganizationError.finder(message: message, number: number)
        }
        return FileArrangementExecutionResult(
            action: action,
            items: try Self.decode(descriptor)
        )
    }

    static func appleScript(items: [FileArrangementUndoItem]) -> String {
        let preflight = items.map {
            """
            set observedOriginalPosition to desktop position of item \(quote($0.name)) of desktop
                if observedOriginalPosition is not equal to {\($0.originalPosition[0]), \($0.originalPosition[1])} then error "Finder positions changed after the preview. No positions were changed." number 7202
            """
        }.joined(separator: "\n        ")
        let writes = items.map {
            "set desktop position of item \(quote($0.name)) of desktop to {\($0.targetPosition[0]), \($0.targetPosition[1])}"
        }.joined(separator: "\n        ")
        let checks = items.map {
            """
            set observedPosition to desktop position of item \(quote($0.name)) of desktop
                    if observedPosition is not equal to {\($0.targetPosition[0]), \($0.targetPosition[1])} then error "Finder did not keep a planned desktop position." number 7201
                    set end of observedRows to {\(quote($0.name)), observedPosition}
            """
        }.joined(separator: "\n        ")
        let rollback = items.map {
            "set desktop position of item \(quote($0.name)) of desktop to {\($0.originalPosition[0]), \($0.originalPosition[1])}"
        }.joined(separator: "\n            ")
        return """
        tell application "Finder"
            \(preflight)
            try
                \(writes)
                delay 0.8
                set observedRows to {}
                \(checks)
            on error errorMessage number errorNumber
                try
                    \(rollback)
                end try
                error errorMessage number errorNumber
            end try
            return observedRows
        end tell
        """
    }

    static func quote(_ value: String) -> String {
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }

    static func decode(_ descriptor: NSAppleEventDescriptor) throws -> [FinderDesktopEntry] {
        guard descriptor.descriptorType == typeAEList else {
            throw FileOrganizationError.malformedFinderResult
        }
        var items: [FinderDesktopEntry] = []
        guard descriptor.numberOfItems > 0 else { return items }
        for index in 1...descriptor.numberOfItems {
            guard let row = descriptor.atIndex(index), row.numberOfItems == 2,
                  let name = row.atIndex(1)?.stringValue,
                  let point = row.atIndex(2), point.numberOfItems == 2,
                  let x = point.atIndex(1), let y = point.atIndex(2) else {
                throw FileOrganizationError.malformedFinderResult
            }
            items.append(FinderDesktopEntry(
                name: name,
                position: [Int(x.int32Value), Int(y.int32Value)]
            ))
        }
        return items
    }
}
