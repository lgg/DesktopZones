import Foundation

@MainActor
final class FileOrganizationSettings {
    static let previewAvailabilityKey = "DesktopZonesFileOrganizationPreview"
    private static let enabledKey = "fileOrganization.v1.enabled"
    private static let groupByTypeKey = "fileOrganization.v2.groupByType"

    let isAvailable: Bool
    private let defaults: UserDefaults

    init(
        bundle: Bundle = .main,
        defaults: UserDefaults = .standard,
        availabilityOverride: Bool? = nil
    ) {
        isAvailable = availabilityOverride ?? (bundle.object(
            forInfoDictionaryKey: Self.previewAvailabilityKey
        ) as? Bool == true)
        self.defaults = defaults
    }

    var isEnabled: Bool {
        get { isAvailable && defaults.bool(forKey: Self.enabledKey) }
        set {
            guard isAvailable else { return }
            defaults.set(newValue, forKey: Self.enabledKey)
        }
    }

    var groupByType: Bool {
        get { isAvailable && defaults.bool(forKey: Self.groupByTypeKey) }
        set {
            guard isAvailable else { return }
            defaults.set(newValue, forKey: Self.groupByTypeKey)
        }
    }
}
