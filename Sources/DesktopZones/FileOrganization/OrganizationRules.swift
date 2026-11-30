import Foundation
import CoreGraphics

enum OrganizationRules {
    static func normalize(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
    }

    static func matches(_ item: FinderDesktopEntry, zone: Zone) -> Bool {
        let rules = Set((zone.extensionRules ?? []).map(normalize))
        let key = item.isFolder ? "<folder>" :
            (normalize(item.nameExtension).isEmpty ? "<none>" : normalize(item.nameExtension))
        return rules.contains(key)
    }

    /// The first configured matching zone wins. Exclusions are global vetoes.
    /// Existing members are never reassigned. Only target zones are reflowed.
    @MainActor
    static func preview(snapshot: FileMembershipSnapshot, zones: [Zone],
                        eligible: (FinderDesktopEntry) -> Bool,
                        groupByType: Bool) throws -> FileArrangementPreview {
        guard snapshot.failures.isEmpty else { throw PersistentMembershipError.conflict(snapshot.failures) }
        let allItems = snapshot.memberships.flatMap(\.items) + snapshot.outsideItems
        guard allItems.allSatisfy({ $0.position.count == 2 }),
              Set(allItems.map(\.name)).count == allItems.count,
              Set(zones.map(\.id)).count == zones.count,
              allItems.count == snapshot.finderItemCount else {
            throw PersistentMembershipError.invalidDocument
        }
        let geometry = zones.map(FileZoneGeometry.init)
        var buckets: [String: [FinderDesktopEntry]] = [:]
        for membership in snapshot.memberships {
            buckets[membership.zone.id, default: []].append(contentsOf: membership.items)
        }
        var touched = Set<String>()
        var remaining: [FinderDesktopEntry] = []
        let excluded = Set(zones.flatMap { $0.excludedNames ?? [] }.map { $0.lowercased() })
        for item in snapshot.outsideItems.sorted(by: { $0.name < $1.name }) {
            guard !excluded.contains(item.name.lowercased()), eligible(item),
                  let target = zones.first(where: { matches(item, zone: $0) }) else {
                remaining.append(item)
                continue
            }
            buckets[target.id, default: []].append(item)
            touched.insert(target.id)
        }
        for g in geometry where !touched.contains(g.id) {
            remaining.append(contentsOf: buckets[g.id] ?? [])
        }
        var issues: [String] = []
        let targets = geometry.filter { touched.contains($0.id) }
        for target in targets {
            if geometry.contains(where: { $0.id != target.id && $0.rect.intersects(target.rect) }) {
                issues.append("Rule target overlaps another zone: \(target.id)")
            }
            if (buckets[target.id] ?? []).contains(where: { excluded.contains($0.name.lowercased()) || !eligible($0) }) {
                issues.append("Rule target contains an excluded or unidentified item: \(target.id)")
            }
            for item in remaining where target.rect.insetBy(dx: -40, dy: -40)
                .contains(CGPoint(x: item.position[0], y: item.position[1])) {
                issues.append("Unassigned icon near rule target: \(item.name)")
            }
        }
        guard issues.isEmpty else { throw PersistentMembershipError.conflict(issues) }
        let targetSnapshot = FileMembershipSnapshot(finderItemCount: snapshot.finderItemCount,
            memberships: targets.map { g in
                ZoneFileMembership(zone: g, items: buckets[g.id] ?? [])
            }, outsideItems: remaining, failures: [])
        return FileArrangementPlanner.plan(targetSnapshot, groupByType: groupByType)
    }
}
