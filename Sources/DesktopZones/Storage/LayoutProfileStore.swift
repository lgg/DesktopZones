import Foundation
import CoreGraphics
import Dispatch

struct LayoutTopology: Codable, Equatable, Sendable {
    struct Screen: Codable, Equatable, Sendable {
        let id: String
        let x: CGFloat
        let y: CGFloat
        let width: CGFloat
        let height: CGFloat
        let scale: CGFloat
    }
    let primaryID: String
    let screens: [Screen]

    init(primaryID: String, screens: [Screen]) {
        self.primaryID = primaryID
        self.screens = screens.sorted { $0.id < $1.id }
    }

    private enum CodingKeys: String, CodingKey { case primaryID, screens }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(primaryID: try values.decode(String.self, forKey: .primaryID),
                  screens: try values.decode([Screen].self, forKey: .screens))
    }

    var displayIDs: Set<String> { Set(screens.map(\.id)) }
    var isValid: Bool {
        !primaryID.isEmpty && displayIDs.contains(primaryID) && !screens.isEmpty &&
        screens.count <= 32 && displayIDs.count == screens.count &&
        screens.allSatisfy { !$0.id.isEmpty && $0.id.count <= 256 && $0.x.isFinite && $0.y.isFinite &&
            abs($0.x) <= 1_000_000 && abs($0.y) <= 1_000_000 &&
            $0.width.isFinite && $0.height.isFinite && $0.width > 0 && $0.height > 0 &&
            $0.width <= 100_000 && $0.height <= 100_000 &&
            $0.scale.isFinite && $0.scale > 0 && $0.scale <= 8 }
    }
}

struct NamedLayoutProfile: Codable, Equatable, Sendable {
    let id: UUID
    let name: String
    let topology: LayoutTopology
    let zones: [Zone]
}

struct LayoutProfileCatalog: Codable, Equatable, Sendable {
    var version = 1
    var profiles: [NamedLayoutProfile] = []
    var automaticIDs: [UUID] = []
}

enum LayoutProfileError: LocalizedError {
    case invalid
    var errorDescription: String? { "Invalid or unavailable layout profile. Current layout was not replaced." }
}

@MainActor
final class LayoutProfileStore {
    private let url: URL
    private(set) var isWriting = false
    private nonisolated static let writeQueue = DispatchQueue(label: "com.steven.DesktopZones.profiles", qos: .utility)

    init(url: URL = LayoutStore.defaultStorageURL.deletingLastPathComponent()
            .appendingPathComponent("layout-profiles.json")) {
        self.url = url
    }

    struct Baseline: Sendable {
        let bytes: Data?
        fileprivate let catalog: LayoutProfileCatalog
        fileprivate let destination: URL
        fileprivate let identity: ManagedStateFile.OwnedFileVersion?
    }

    func captureBaseline() throws -> Baseline {
        try StateIOObservation.measure("profile catalog capture") {
            try Self.capture(at: url.standardizedFileURL)
        }
    }

    private nonisolated static func capture(at destination: URL) throws -> Baseline {
        let identity = ManagedStateFile.existsOrUncertain(destination)
            ? try ManagedStateFile.ownedVersion(at: destination) : nil
        let bytes = try ManagedStateFile.read(destination)
        let baseline = Baseline(bytes: bytes, catalog: try decodeCatalog(bytes),
            destination: destination, identity: identity)
        try requireCurrent(baseline)
        return baseline
    }

    private nonisolated static func requireCurrent(_ baseline: Baseline) throws {
        if let identity = baseline.identity, let bytes = baseline.bytes {
            do {
                try ManagedStateFile.requireOwnedVersion(identity, at: baseline.destination, bytes: bytes)
            } catch {
                throw LayoutProfileError.invalid
            }
        } else {
            guard baseline.identity == nil, baseline.bytes == nil,
                  !ManagedStateFile.existsOrUncertain(baseline.destination) else {
                throw LayoutProfileError.invalid
            }
        }
    }

    private var isReadingBaseline = false

    func captureBaselineAsync() async throws -> Baseline {
        guard !isReadingBaseline else { throw LayoutProfileError.invalid }
        isReadingBaseline = true
        defer { isReadingBaseline = false }
        try Task.checkCancellation()
        let destination = url.standardizedFileURL
        let baseline: Baseline = try await withCheckedThrowingContinuation { continuation in
            Self.writeQueue.async {
                continuation.resume(with: Result {
                    try Self.capture(at: destination)
                })
            }
        }
        try Task.checkCancellation()
        return baseline
    }

    func requireBaseline(_ baseline: Baseline) throws {
        guard baseline.destination == url.standardizedFileURL else { throw LayoutProfileError.invalid }
        try StateIOObservation.measure("profile catalog validation") { try Self.requireCurrent(baseline) }
    }

    func load() throws -> LayoutProfileCatalog {
        try Self.decodeCatalog(stateBytes())
    }

    private func stateBytes() throws -> Data? {
        try StateIOObservation.measure("profile catalog read") { try ManagedStateFile.read(url) }
    }

    private nonisolated static func decodeCatalog(_ bytes: Data?) throws -> LayoutProfileCatalog {
        guard let bytes else { return LayoutProfileCatalog() }
        let catalog = try JSONDecoder().decode(LayoutProfileCatalog.self, from: bytes)
        guard catalog.version == 1, catalog.profiles.count <= 256,
              catalog.profiles.allSatisfy({ Self.valid($0) }),
              Set(catalog.profiles.map(\.id)).count == catalog.profiles.count,
              Set(catalog.automaticIDs).count == catalog.automaticIDs.count,
              catalog.automaticIDs.allSatisfy({ id in catalog.profiles.contains { $0.id == id } }) else {
            throw LayoutProfileError.invalid
        }
        for (index, profile) in catalog.profiles.enumerated() {
            guard !catalog.profiles.dropFirst(index + 1).contains(where: {
                $0.name == profile.name && $0.topology == profile.topology
            }) else { throw LayoutProfileError.invalid }
        }
        let defaults = catalog.profiles.filter { catalog.automaticIDs.contains($0.id) }
        for (index, profile) in defaults.enumerated() {
            guard !defaults.dropFirst(index + 1).contains(where: { $0.topology == profile.topology }) else {
                throw LayoutProfileError.invalid
            }
        }
        return catalog
    }

    func matching(_ topology: LayoutTopology, baseline: Baseline? = nil) throws -> [NamedLayoutProfile] {
        let catalog: LayoutProfileCatalog
        if let baseline {
            guard baseline.destination == url.standardizedFileURL else { throw LayoutProfileError.invalid }
            catalog = baseline.catalog
        } else { catalog = try load() }
        return catalog.profiles.filter { $0.topology == topology }
    }

    func save(name: String, topology: LayoutTopology, zones: [Zone], automatic: Bool,
              expected: Baseline? = nil, validateContext: @MainActor () throws -> Void = {}) async throws {
        guard !isWriting else { throw LayoutProfileError.invalid }
        isWriting = true
        defer { isWriting = false }
        try Task.checkCancellation()
        try validateContext()
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 100, topology.isValid, LayoutValidation.valid(zones) else { throw LayoutProfileError.invalid }
        let captured: Baseline
        if let expected {
            guard expected.destination == url.standardizedFileURL else { throw LayoutProfileError.invalid }
            captured = expected
        } else { captured = try await captureBaselineAsync() }
        let original = captured.catalog
        var catalog = original
        let existing = catalog.profiles.first { $0.name == name && $0.topology == topology }
        let profile = NamedLayoutProfile(id: existing?.id ?? UUID(), name: name,
            topology: topology, zones: zones.filter { $0.displayID.map(topology.displayIDs.contains) == true })
        guard existing != nil || catalog.profiles.count < 256 else { throw LayoutProfileError.invalid }
        if let index = catalog.profiles.firstIndex(where: { $0.id == profile.id }) {
            catalog.profiles[index] = profile
        } else { catalog.profiles.append(profile) }
        if automatic {
            if !catalog.automaticIDs.contains(profile.id) {
                let peers = Set(catalog.profiles.filter { $0.topology == topology }.map(\.id))
                catalog.automaticIDs.removeAll { peers.contains($0) }
                catalog.automaticIDs.append(profile.id)
            }
        } else {
            catalog.automaticIDs.removeAll { $0 == profile.id }
        }
        if catalog != original {
            try await write(catalog, replacing: captured, validateContext: validateContext)
        } else {
            try Task.checkCancellation()
            try validateContext()
            try requireBaseline(captured)
        }
    }

    func automatic(for topology: LayoutTopology, baseline: Baseline? = nil) throws -> NamedLayoutProfile? {
        let catalog: LayoutProfileCatalog
        if let baseline {
            guard baseline.destination == url.standardizedFileURL else { throw LayoutProfileError.invalid }
            catalog = baseline.catalog
        } else { catalog = try load() }
        return catalog.profiles.first { $0.topology == topology && catalog.automaticIDs.contains($0.id) }
    }

    func remove(id: UUID, expected: NamedLayoutProfile? = nil, expectedCatalog: Baseline? = nil,
                validateContext: @MainActor () throws -> Void = {}) async throws {
        guard !isWriting else { throw LayoutProfileError.invalid }
        isWriting = true
        defer { isWriting = false }
        try Task.checkCancellation()
        try validateContext()
        let captured: Baseline
        if let expectedCatalog {
            guard expectedCatalog.destination == url.standardizedFileURL else { throw LayoutProfileError.invalid }
            captured = expectedCatalog
        } else { captured = try await captureBaselineAsync() }
        let original = captured.catalog
        var catalog = original
        if let expected, catalog.profiles.first(where: { $0.id == id }) != expected { throw LayoutProfileError.invalid }
        catalog.profiles.removeAll { $0.id == id }
        catalog.automaticIDs.removeAll { $0 == id }
        if catalog != original {
            try await write(catalog, replacing: captured, validateContext: validateContext)
        } else {
            try Task.checkCancellation()
            try validateContext()
            try requireBaseline(captured)
        }
    }

    private func write(_ catalog: LayoutProfileCatalog, replacing baseline: Baseline,
                       validateContext: @MainActor () throws -> Void) async throws {
        let destination = url.standardizedFileURL
        guard baseline.destination == destination else { throw LayoutProfileError.invalid }
        let prepared: ManagedStateFile.PreparedExclusive = try await withCheckedThrowingContinuation { continuation in
            Self.writeQueue.async {
                continuation.resume(with: Result {
                    let directory = destination.deletingLastPathComponent()
                    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                    try Self.requireCurrent(baseline)
                    let encoder = JSONEncoder()
                    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                    let bytes = try encoder.encode(catalog)
                    _ = try Self.decodeCatalog(bytes)
                    if let bytes = baseline.bytes {
                        try RoutineBackupStore.save(bytes, directory: directory,
                            prefix: "layout-profiles.previous-") { _ = try Self.decodeCatalog($0) }
                    }
                    return try ManagedStateFile.prepareExclusive(bytes, at: destination)
                })
            }
        }
        defer { ManagedStateFile.discardPrepared(prepared) }
        try Task.checkCancellation()
        try validateContext()
        try ManagedStateFile.publishReplacement(prepared, expected: baseline.bytes) {
            try Self.requireCurrent(baseline)
        }
        try ManagedStateFile.verifyExclusive(prepared)
    }

    private nonisolated static func valid(_ profile: NamedLayoutProfile) -> Bool {
        !profile.name.isEmpty && profile.name.count <= 100 && profile.topology.isValid &&
        LayoutValidation.valid(profile.zones) && profile.zones.allSatisfy { $0.displayID.map(profile.topology.displayIDs.contains) == true }
    }

    static func merged(profile: NamedLayoutProfile, topology: LayoutTopology, current: [Zone]) throws -> [Zone] {
        guard profile.topology == topology, valid(profile), LayoutValidation.valid(current) else { throw LayoutProfileError.invalid }
        let disconnected = current.filter { $0.displayID.map { !topology.displayIDs.contains($0) } ?? true }
        let restoredIDs = Set(profile.zones.map(\.id))
        // A zone may have been transferred since the profile was saved. Refuse
        // a conflict instead of deleting a disconnected display's zone.
        guard !disconnected.contains(where: { restoredIDs.contains($0.id) }) else { throw LayoutProfileError.invalid }
        let merged = disconnected + profile.zones
        guard LayoutValidation.valid(merged) else { throw LayoutProfileError.invalid }
        return merged
    }
}
