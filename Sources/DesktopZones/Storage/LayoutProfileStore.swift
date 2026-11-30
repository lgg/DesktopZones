import Foundation
import CoreGraphics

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

    var displayIDs: Set<String> { Set(screens.map(\.id)) }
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

    init(url: URL = LayoutStore.defaultStorageURL.deletingLastPathComponent()
            .appendingPathComponent("layout-profiles.json")) {
        self.url = url
    }

    func load() throws -> LayoutProfileCatalog {
        guard FileManager.default.fileExists(atPath: url.path) else { return LayoutProfileCatalog() }
        let catalog = try JSONDecoder().decode(LayoutProfileCatalog.self, from: Data(contentsOf: url))
        guard catalog.version == 1, Set(catalog.profiles.map(\.id)).count == catalog.profiles.count,
              Set(catalog.automaticIDs).count == catalog.automaticIDs.count,
              catalog.automaticIDs.allSatisfy({ id in catalog.profiles.contains { $0.id == id } }) else {
            throw LayoutProfileError.invalid
        }
        let defaults = catalog.profiles.filter { catalog.automaticIDs.contains($0.id) }
        for (index, profile) in defaults.enumerated() {
            guard !defaults.dropFirst(index + 1).contains(where: { $0.topology == profile.topology }) else {
                throw LayoutProfileError.invalid
            }
        }
        return catalog
    }

    func matching(_ topology: LayoutTopology) throws -> [NamedLayoutProfile] {
        try load().profiles.filter { $0.topology == topology }
    }

    func save(name: String, topology: LayoutTopology, zones: [Zone], automatic: Bool) throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 100 else { throw LayoutProfileError.invalid }
        var catalog = try load()
        let existing = catalog.profiles.first { $0.name == name && $0.topology == topology }
        let profile = NamedLayoutProfile(id: existing?.id ?? UUID(), name: name,
            topology: topology, zones: zones.filter { $0.displayID.map(topology.displayIDs.contains) == true })
        catalog.profiles.removeAll { $0.id == profile.id }
        catalog.profiles.append(profile)
        if automatic {
            let peers = Set(catalog.profiles.filter { $0.topology == topology }.map(\.id))
            catalog.automaticIDs.removeAll { peers.contains($0) }
            catalog.automaticIDs.append(profile.id)
        } else {
            catalog.automaticIDs.removeAll { $0 == profile.id }
        }
        try write(catalog)
    }

    func automatic(for topology: LayoutTopology) throws -> NamedLayoutProfile? {
        let catalog = try load()
        return catalog.profiles.first { $0.topology == topology && catalog.automaticIDs.contains($0.id) }
    }

    func remove(id: UUID) throws {
        var catalog = try load()
        catalog.profiles.removeAll { $0.id == id }
        catalog.automaticIDs.removeAll { $0 == id }
        try write(catalog)
    }

    private func write(_ catalog: LayoutProfileCatalog) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(catalog).write(to: url, options: .atomic)
    }

    static func merged(profile: NamedLayoutProfile, topology: LayoutTopology, current: [Zone]) throws -> [Zone] {
        guard profile.topology == topology,
              profile.zones.allSatisfy({ $0.displayID.map(topology.displayIDs.contains) == true }),
              Set(profile.zones.map(\.id)).count == profile.zones.count else { throw LayoutProfileError.invalid }
        let restoredIDs = Set(profile.zones.map(\.id))
        return current.filter {
            !restoredIDs.contains($0.id) && $0.displayID.map { !topology.displayIDs.contains($0) } == true
        } + profile.zones
    }
}
