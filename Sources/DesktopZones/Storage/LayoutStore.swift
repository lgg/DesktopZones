import AppKit
import Foundation

@MainActor
final class LayoutStore {
    private(set) var zones: [Zone]
    private(set) var nextOffset = 0

    private let storageURL: URL
    private var viewport: CGSize
    private var saveTimer: Timer?

    init(storageURL: URL = LayoutStore.defaultStorageURL, viewport: CGSize) {
        self.storageURL = storageURL
        self.viewport = viewport
        self.zones = ZoneLayout.defaultZones(in: viewport)
        load()
    }

    nonisolated static var defaultStorageURL: URL {
        let applicationSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first!
        return applicationSupport
            .appendingPathComponent("DesktopZones", isDirectory: true)
            .appendingPathComponent("layout.json", isDirectory: false)
    }

    func addZone() {
        let result = ZoneLayout.newZone(existing: zones, in: viewport, offsetIndex: nextOffset)
        zones.append(result.0)
        nextOffset = result.1
        scheduleSave()
    }

    func reset() {
        zones = ZoneLayout.defaultZones(in: viewport)
        nextOffset = 0
        scheduleSave()
    }

    func delete(id: String) {
        zones.removeAll { $0.id == id }
        scheduleSave()
    }

    func move(id: String, x: CGFloat, y: CGFloat) {
        update(id: id) { ZoneLayout.move($0, toX: x, y: y, in: viewport) }
        scheduleSave()
    }

    func resize(id: String, width: CGFloat, height: CGFloat) {
        update(id: id) { ZoneLayout.resize($0, width: width, height: height, in: viewport) }
        scheduleSave()
    }

    func updateViewport(_ size: CGSize) {
        viewport = size
        zones = zones.map { ZoneLayout.clamp($0, to: size) }
        scheduleSave()
    }

    func flushSave() {
        saveTimer?.invalidate()
        saveTimer = nil
        save()
    }

    private func update(id: String, transform: (Zone) -> Zone) {
        guard let index = zones.firstIndex(where: { $0.id == id }) else { return }
        zones[index] = transform(zones[index])
    }

    private func scheduleSave() {
        saveTimer?.invalidate()
        saveTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.saveTimer = nil
                self?.save()
            }
        }
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: storageURL.path) else {
            save()
            return
        }

        do {
            let data = try Data(contentsOf: storageURL)
            let document = try JSONDecoder().decode(LayoutDocument.self, from: data)
            guard document.version == LayoutDocument.currentVersion,
                  Self.isValid(document.zones) else {
                throw LayoutError.invalidDocument
            }
            zones = document.zones.map { ZoneLayout.clamp($0, to: viewport) }
            save()
        } catch {
            NSLog("Desktop Zones could not load layout: \(error.localizedDescription)")
            backupInvalidLayout()
            zones = ZoneLayout.defaultZones(in: viewport)
            save()
        }
    }

    private func save() {
        do {
            let directory = storageURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
            let document = LayoutDocument(
                version: LayoutDocument.currentVersion,
                zones: zones
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(document).write(to: storageURL, options: .atomic)
        } catch {
            NSLog("Desktop Zones could not save layout: \(error.localizedDescription)")
        }
    }

    private func backupInvalidLayout() {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        let uniqueSuffix = UUID().uuidString.prefix(8)
        let filename = "layout.corrupt-\(formatter.string(from: Date()))-\(uniqueSuffix).json"
        let backupURL = storageURL.deletingLastPathComponent()
            .appendingPathComponent(filename)
        do {
            try FileManager.default.copyItem(at: storageURL, to: backupURL)
            NSLog("Desktop Zones backed up invalid layout to \(backupURL.path)")
        } catch {
            NSLog("Desktop Zones could not back up invalid layout: \(error.localizedDescription)")
        }
    }

    private static func isValid(_ zones: [Zone]) -> Bool {
        let ids = zones.map(\.id)
        guard Set(ids).count == ids.count else { return false }
        return zones.allSatisfy {
            !$0.id.isEmpty
                && $0.x.isFinite
                && $0.y.isFinite
                && $0.width.isFinite && $0.width > 0
                && $0.height.isFinite && $0.height > 0
                && $0.borderRadius.isFinite && $0.borderRadius >= 0
                && $0.opacity.isFinite && (0...1).contains($0.opacity)
        }
    }

    private enum LayoutError: Error {
        case invalidDocument
    }
}
