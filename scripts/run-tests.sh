#!/bin/zsh

set -euo pipefail

script_dir="${0:A:h}"
project_dir="${script_dir:h}"
self_test="$project_dir/.build/desktop-zones-self-test"

mkdir -p "$project_dir/.build"
swiftc \
    -swift-version 6 \
    -parse-as-library \
    "$project_dir/Sources/DesktopZones/Appearance/AppearanceSettings.swift" \
    "$project_dir/Sources/DesktopZones/Appearance/WallpaperGlassParameters.swift" \
    "$project_dir/Sources/DesktopZones/Appearance/WallpaperProvider.swift" \
    "$project_dir/Sources/DesktopZones/Appearance/GlassStyle.swift" \
    "$project_dir/Sources/DesktopZones/App/LoginItemManager.swift" \
    "$project_dir/Sources/DesktopZones/App/SingleInstanceGuard.swift" \
    "$project_dir/Sources/DesktopZones/Models/Zone.swift" \
    "$project_dir/Sources/DesktopZones/Layout/ZoneLayout.swift" \
    "$project_dir/Sources/DesktopZones/Windows/QuickHidePolicy.swift" \
    "$project_dir/Sources/DesktopZones/Windows/NativeQuickHidePolicy.swift" \
    "$project_dir/Sources/DesktopZones/App/GeneralSettings.swift" \
    "$project_dir/Sources/DesktopZones/App/SessionVisibilityState.swift" \
    "$project_dir/Sources/DesktopZones/App/Localization.swift" \
    "$project_dir/Sources/DesktopZones/Storage/LayoutStore.swift" \
    "$project_dir/Sources/DesktopZones/Storage/LayoutProfileStore.swift" \
    "$project_dir/Sources/DesktopZones/FileOrganization/FinderCoordinateMapper.swift" \
    "$project_dir/Sources/DesktopZones/FileOrganization/DesktopDirectoryWatcher.swift" \
    "$project_dir/Sources/DesktopZones/FileOrganization/FileOrganizationSettings.swift" \
    "$project_dir/Sources/DesktopZones/FileOrganization/FileOrganizationCore.swift" \
    "$project_dir/Sources/DesktopZones/FileOrganization/PersistentMembershipStore.swift" \
    "$project_dir/Sources/DesktopZones/FileOrganization/OrganizationRules.swift" \
    "$project_dir/Sources/DesktopZones/FileOrganization/FileArrangementExecutor.swift" \
    "$project_dir/Sources/DesktopZones/FileOrganization/PendingFinderTransaction.swift" \
    "$project_dir/Tests/SelfTest.swift" \
    -o "$self_test"

"$self_test"
