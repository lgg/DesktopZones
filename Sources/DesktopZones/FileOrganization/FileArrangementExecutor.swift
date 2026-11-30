import AppKit
import Foundation

struct FileArrangementUndoItem: Codable, Equatable, Sendable {
    let name: String
    let originalPosition: [Int]
    let targetPosition: [Int]
    var identity: DesktopFileIdentity? = nil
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

    private var pendingURL: URL { undoURL.deletingLastPathComponent().appendingPathComponent("file-organization-pending.json") }
    var hasPendingRecovery: Bool { fileManager.fileExists(atPath: pendingURL.path) }
    var canUndo: Bool { !hasPendingRecovery && fileManager.fileExists(atPath: undoURL.path) }

    private func requireNoPendingRecovery() throws {
        guard !hasPendingRecovery else {
            throw PersistentMembershipError.conflict(["An interrupted Finder operation needs recovery first."])
        }
    }

    private func writePending(_ transaction: PendingFinderTransaction) throws {
        guard transaction.isValid else { throw FileOrganizationError.invalidUndoSnapshot }
        try fileManager.createDirectory(at: pendingURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(transaction).write(to: pendingURL, options: .atomic)
    }

    private func archivePending() throws {
        let archive = pendingURL.deletingLastPathComponent().appendingPathComponent("file-organization-pending.resolved-\(UUID().uuidString).json")
        try fileManager.moveItem(at: pendingURL, to: archive)
    }

    func recoverPending() throws -> FileArrangementExecutionResult {
        guard hasPendingRecovery else { throw FileOrganizationError.noUndoSnapshot }
        let transaction = try JSONDecoder().decode(PendingFinderTransaction.self, from: Data(contentsOf: pendingURL))
        guard transaction.isValid else { throw FileOrganizationError.invalidUndoSnapshot }
        if let provider = topologyProvider {
            guard let current = provider(), current == transaction.document.topology else {
                throw PersistentMembershipError.conflict(["Reconnect the original display configuration before recovery."])
            }
        }
        try verifyIdentities(transaction.document.items)
        let snapshot = try FinderMembershipService().scan(zones: [])
        guard snapshot.failures.isEmpty else { throw FileOrganizationError.unsafePreview(snapshot.failures) }
        let moves = try transaction.recoveryMoves(observed: snapshot.outsideItems)
        let result = moves.isEmpty ? FileArrangementExecutionResult(action: "RECOVER", items: []) :
            try execute(items: moves, action: "RECOVER")
        // A crash after writing a new undo record but before clearing the pending
        // journal must not leave an active undo for an already rolled-back move.
        if transaction.action == "ARRANGE", fileManager.fileExists(atPath: undoURL.path),
           let active = try? JSONDecoder().decode(FileArrangementUndoDocument.self, from: Data(contentsOf: undoURL)),
           active == transaction.document {
            _ = try quarantineUndoSnapshot()
        }
        if transaction.action == "UNDO", !fileManager.fileExists(atPath: undoURL.path) {
            let restored = transaction.document.items.map {
                FileArrangementUndoItem(name: $0.name, originalPosition: $0.targetPosition,
                    targetPosition: $0.originalPosition, identity: $0.identity)
            }
            try saveUndo(FileArrangementUndoDocument(version: transaction.document.version,
                createdAt: transaction.document.createdAt, items: restored, topology: transaction.document.topology))
        }
        try archivePending()
        return result
    }

    func apply(_ preview: FileArrangementPreview) throws -> FileArrangementExecutionResult {
        try requireNoPendingRecovery()
        let topology = topologyProvider?()
        guard topologyProvider == nil || topology != nil else { throw FileOrganizationError.invalidUndoSnapshot }
        guard preview.warnings.isEmpty else {
            throw FileOrganizationError.unsafePreview(preview.warnings)
        }
        let identityStore = PersistentMembershipStore()
        let items = try preview.moves.map {
            FileArrangementUndoItem(
                name: $0.name,
                originalPosition: $0.originalPosition,
                targetPosition: $0.targetPosition,
                identity: try identityStore.identity(for: $0.name)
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
        let document = FileArrangementUndoDocument(
            version: FileArrangementUndoDocument.currentVersion,
            createdAt: ISO8601DateFormatter().string(from: Date()),
            items: items, topology: topology)
        try writePending(PendingFinderTransaction(version: 1, action: "ARRANGE", document: document))
        let result = try execute(items: items, action: "ARRANGE")
        try saveUndo(document)
        try archivePending()
        return result
    }

    func undo() throws -> FileArrangementExecutionResult {
        try requireNoPendingRecovery()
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
        try verifyIdentities(document.items)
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
        let reversed = document.items.map {
            FileArrangementUndoItem(name: $0.name, originalPosition: $0.targetPosition,
                targetPosition: $0.originalPosition, identity: $0.identity)
        }
        let pending = FileArrangementUndoDocument(version: document.version,
            createdAt: ISO8601DateFormatter().string(from: Date()), items: reversed, topology: topologyProvider?())
        try writePending(PendingFinderTransaction(version: 1, action: "UNDO", document: pending))
        let result = try execute(items: reversed, action: "UNDO")
        _ = try quarantineUndoSnapshot()
        try archivePending()
        return result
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

    private func verifyIdentities(_ items: [FileArrangementUndoItem]) throws {
        let identityStore = PersistentMembershipStore()
        for item in items {
            // Legacy undo records have no stable identity and must not change
            // an unrelated same-name file. Require a new verified arrangement.
            guard let identity = item.identity,
                  try identityStore.identity(for: item.name) == identity else {
                throw PersistentMembershipError.conflict(["File identity changed or was not recorded: \(item.name)"])
            }
        }
    }

    private func execute(
        items: [FileArrangementUndoItem],
        action: String
    ) throws -> FileArrangementExecutionResult {
        try verifyIdentities(items)
        let script = NSAppleScript(source: Self.appleScript(items: items))
        var errorInfo: NSDictionary?
        guard let descriptor = script?.executeAndReturnError(&errorInfo) else {
            let message = errorInfo?[NSAppleScript.errorMessage] as? String ?? "Unknown AppleScript error"
            let number = errorInfo?[NSAppleScript.errorNumber] as? Int
            throw FileOrganizationError.finder(message: message, number: number)
        }
        let observed = try Self.decode(descriptor)
        guard observed.count == items.count,
              Set(observed.map(\.name)).count == observed.count,
              items.allSatisfy({ item in observed.contains { $0.name == item.name && $0.position == item.targetPosition } }) else {
            throw FileOrganizationError.malformedFinderResult
        }
        try verifyIdentities(items)
        return FileArrangementExecutionResult(action: action, items: observed)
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
