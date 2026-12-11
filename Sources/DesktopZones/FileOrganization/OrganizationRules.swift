import Foundation
import CoreGraphics

enum OrganizationRules {
    static func normalize(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
    }

    static func ruleKey(_ item: FinderDesktopEntry) -> String {
        if item.isFolder { return "<folder>" }
        let normalized = normalize(item.nameExtension)
        return normalized.isEmpty ? "<none>" : normalized
    }

    static func matches(_ item: FinderDesktopEntry, zone: Zone) -> Bool {
        Set((zone.extensionRules ?? []).map(normalize)).contains(ruleKey(item))
    }

    static func firstTargets(zones: [Zone]) -> [String: String] {
        var index: [String: String] = [:]
        for zone in zones where zone.collapsed != true {
            for rule in zone.extensionRules ?? [] {
                let key = normalize(rule)
                if index[key] == nil { index[key] = zone.id }
            }
        }
        return index
    }

    struct Conflicts {
        private(set) var count = 0
        private var examples: [String] = []
        mutating func add(_ message: @autoclosure () -> String) {
            count += 1
            if examples.count < 64 { examples.append(message()) }
        }
        var messages: [String] {
            count > examples.count ? examples + ["Additional conflicts: \(count - examples.count)"] : examples
        }
    }

    static func snapshotMatchesZones(_ snapshot: FileMembershipSnapshot, zones: [Zone]) -> Bool {
        guard snapshot.isComplete, LayoutValidation.valid(zones) else { return false }
        let expected = Dictionary(uniqueKeysWithValues: zones.map { ($0.id, FileZoneGeometry(zone: $0)) })
        let actual = Dictionary(uniqueKeysWithValues: snapshot.memberships.map { ($0.zone.id, $0.zone) })
        return actual == expected
    }

    /// Explicit drag assignment: keep all other groups where they are and
    /// reflow only the receiving zone. Never move or copy the actual file.
    @MainActor
    static func dropPreview(snapshot: FileMembershipSnapshot, zones: [Zone],
                            names: Set<String>, targetID: String,
                            eligible: (FinderDesktopEntry) -> Bool,
                            groupByType: Bool) throws -> FileArrangementPreview {
        guard snapshotMatchesZones(snapshot, zones: zones), !names.isEmpty,
              let target = zones.first(where: { $0.id == targetID && $0.collapsed != true }) else {
            throw PersistentMembershipError.invalidDocument
        }
        let items = snapshot.memberships.flatMap(\.items) + snapshot.outsideItems
        guard items.count == snapshot.finderItemCount,
              Set(items.map(\.name)).count == items.count,
              items.allSatisfy({ $0.position.count == 2 }) else {
            throw PersistentMembershipError.invalidDocument
        }
        let selected = items.filter { names.contains($0.name) }
        guard selected.count == names.count,
              selected.allSatisfy({ $0.isDirectDesktopItem && eligible($0) }) else {
            throw PersistentMembershipError.conflict(["Only identifiable existing Desktop items can be assigned."])
        }
        let targetGeometry = FileZoneGeometry(zone: target)
        guard !zones.filter({ $0.id != targetID }).map(FileZoneGeometry.init)
                .contains(where: { $0.rect.intersects(targetGeometry.rect) }) else {
            throw PersistentMembershipError.conflict(["Receiving zone overlaps another zone."])
        }
        let existing = snapshot.memberships.first(where: { $0.zone.id == targetID })?.items ?? []
        let members = existing.filter { !names.contains($0.name) } + selected.sorted { $0.name < $1.name }
        guard members.allSatisfy({ $0.isDirectDesktopItem && eligible($0) }) else {
            throw PersistentMembershipError.conflict(["Receiving zone contains an unidentified item."])
        }
        let memberNames = Set(members.map(\.name))
        let remaining = items.filter { !memberNames.contains($0.name) }
        guard !remaining.contains(where: {
            (snapshot.iconMetrics ?? .baseline).clearance(around: targetGeometry.rect).contains(CGPoint(x: $0.position[0], y: $0.position[1]))
        }) else {
            throw PersistentMembershipError.conflict(["Unassigned icons are too close to the receiving zone."])
        }
        return FileArrangementPlanner.plan(FileMembershipSnapshot(finderItemCount: items.count,
            memberships: [ZoneFileMembership(zone: targetGeometry, items: members)],
            outsideItems: remaining, failures: [], iconMetrics: snapshot.iconMetrics), groupByType: groupByType)
    }

    /// The first configured matching zone wins. Exclusions are global vetoes.
    /// Existing members are never reassigned. Only target zones are reflowed.
    @MainActor
    static func preview(snapshot: FileMembershipSnapshot, zones: [Zone],
                        eligible: (FinderDesktopEntry) -> Bool,
                        groupByType: Bool,
                        savedAssignments: [String: String] = [:]) throws -> FileArrangementPreview {
        guard snapshotMatchesZones(snapshot, zones: zones) else {
            throw PersistentMembershipError.conflict(snapshot.failures + ["Incomplete or mismatched zone snapshot."])
        }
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
        let firstTarget = firstTargets(zones: zones)
        for item in snapshot.outsideItems.sorted(by: { $0.name < $1.name }) {
            // Rule automation is subordinate to explicitly saved membership,
            // including groups belonging to disconnected or deleted zones.
            guard savedAssignments[item.name] == nil,
                  item.isDirectDesktopItem, !excluded.contains(item.name.lowercased()), eligible(item),
                  let targetID = firstTarget[ruleKey(item)] else {
                remaining.append(item)
                continue
            }
            buckets[targetID, default: []].append(item)
            touched.insert(targetID)
        }
        for g in geometry where !touched.contains(g.id) {
            remaining.append(contentsOf: buckets[g.id] ?? [])
        }
        var issues = Conflicts()
        let targets = geometry.filter { touched.contains($0.id) }
        for target in targets {
            if geometry.contains(where: { $0.id != target.id && $0.rect.intersects(target.rect) }) {
                issues.add("Rule target overlaps another zone: \(target.id)")
            }
            if (buckets[target.id] ?? []).contains(where: {
                !$0.isDirectDesktopItem || excluded.contains($0.name.lowercased()) || !eligible($0) ||
                (savedAssignments[$0.name].map { $0 != target.id } ?? false)
            }) {
                issues.add("Rule target contains an excluded or unidentified item: \(target.id)")
            }
            let clearance = (snapshot.iconMetrics ?? .baseline).clearance(around: target.rect)
            for item in remaining where clearance.contains(CGPoint(x: item.position[0], y: item.position[1])) {
                issues.add("Unassigned icon near rule target: \(item.name)")
            }
        }
        guard issues.count == 0 else { throw PersistentMembershipError.conflict(issues.messages) }
        let targetSnapshot = FileMembershipSnapshot(finderItemCount: snapshot.finderItemCount,
            memberships: targets.map { g in
                ZoneFileMembership(zone: g, items: buckets[g.id] ?? [])
            }, outsideItems: remaining, failures: [], iconMetrics: snapshot.iconMetrics)
        return FileArrangementPlanner.plan(targetSnapshot, groupByType: groupByType)
    }
}
