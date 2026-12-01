# Final static audit ledger — 2026-12-01

Branch: develop/macos-fences. Starting revision: fa8868622add5d5820c1a7a44856050fd99a5909. Source checkpoint: de6c54e1f302ea9d5735cd38541b4950c24fc9f5.

## Acceptance counters

- Complete final repository-wide audits: 0 (first pass in progress; not counted).
- Consecutive clean full audits: 0.
- Native Quick Hide: blocked on real macOS evidence, not implemented as native visibility control. See quick-hide-native-research.md and native-validation.md.
- No build, test, native experiment, release, merge, or Actions dispatch performed. The Actions runs API returned zero runs for both source commits below. The branch contains no workflow files.

## Pass 1 — in progress, non-clean

Inventory obtained from recursive Git tree (63 tracked files, not truncated). Reviewed the production paths, upstream window/appearance/lifecycle/storage code, organization, recovery, scripts, and test source (including the full self-test). Localization catalog and direct literal call sites in 40 other Swift production files have now been cross-checked (194 keys; no duplicate keys or absent literal keys). Historical/current status and native validation documentation reviewed; upstream guide/release claims now explicitly marked historical. Reviewed the modified AppDelegate lifecycle/CLI paths at the post-fix revision. Restored a separate directory-stamp retarget regression alongside the repeated-start regression. No full pass credited until the final per-file recheck is recorded; no clean pass credited. Direct clone unavailable because the execution environment cannot resolve github.com; GitHub API source reads used instead. No assertion of successful compilation or tests.

| Finding | Resolution |
|---|---|
| Incomplete AX ancestry could be accepted via CG desktop layer fallback; known non-desktop window subroles needed explicit rejection. | 739f00e51c1a502787503ce71b315f5c5fb10de4: fail closed; explicit ancestry boundary classification; test fixtures. |
| Active Desktop directory watcher could report success for a different or retargeted path. | Same commit: validate requested path and live directory identity on repeated start; regression fixtures. |
| CLI acceptance bypassed lifecycle invalidation, including session/display/Space/Finder changes and quit while command drains. | de6c54e1f302ea9d5735cd38541b4950c24fc9f5: observe lifecycle and bind authorization to generation/topology; native validation scenarios. |
| Manual native-hide recovery confirmation could become stale if Finder, displays or session changed. | Same commit: revalidate authorization before archiving journal; regression fixture. |
| Redundant save after synchronous layout reset could erase the reset error before reporting. | Same commit: remove redundant flush; persistence regression assertion. |

The probe now reports AXHidden and AXMinimized settable status on the Finder hit (read-only; not proof of actual icon visibility). Research compared Finder CreateDesktop, WindowManager preferences, Apple APIs and Mica/QuietDesk/Swwwitch/Hammerspoon alternatives. No unverified mutation introduced. Real-Mac acceptance must distinguish genuine hiding, a system cover, and Show Desktop reveal; verify all displays and restoration before enabling a native backend.

## Full tracked inventory at source checkpoint

```
.gitignore
AGENTS.md
Package.swift
README.md
RELEASE_NOTES.md
ROADMAP.md
Resources/AppIcon.svg
Resources/Info.plist
Sources/DesktopZones/App/AppDelegate.swift
Sources/DesktopZones/App/DesktopZonesMain.swift
Sources/DesktopZones/App/GeneralSettings.swift
Sources/DesktopZones/App/Localization.swift
Sources/DesktopZones/App/LoginItemManager.swift
Sources/DesktopZones/App/SessionVisibilityState.swift
Sources/DesktopZones/App/SingleInstanceGuard.swift
Sources/DesktopZones/Appearance/AppearancePanelController.swift
Sources/DesktopZones/Appearance/AppearanceSettings.swift
Sources/DesktopZones/Appearance/GlassStyle.swift
Sources/DesktopZones/Appearance/WallpaperGlassParameters.swift
Sources/DesktopZones/Appearance/WallpaperProvider.swift
Sources/DesktopZones/FileOrganization/DesktopDirectoryWatcher.swift
Sources/DesktopZones/FileOrganization/DesktopDragObserver.swift
Sources/DesktopZones/FileOrganization/FileArrangementExecutor.swift
Sources/DesktopZones/FileOrganization/FileOrganizationController.swift
Sources/DesktopZones/FileOrganization/FileOrganizationCore.swift
Sources/DesktopZones/FileOrganization/FileOrganizationSettings.swift
Sources/DesktopZones/FileOrganization/FinderCoordinateMapper.swift
Sources/DesktopZones/FileOrganization/OrganizationRules.swift
Sources/DesktopZones/FileOrganization/PendingFinderTransaction.swift
Sources/DesktopZones/FileOrganization/PersistentMembershipStore.swift
Sources/DesktopZones/Layout/ZoneLayout.swift
Sources/DesktopZones/MenuBar/MenuBarManager.swift
Sources/DesktopZones/Models/Zone.swift
Sources/DesktopZones/Storage/LayoutProfileStore.swift
Sources/DesktopZones/Storage/LayoutStore.swift
Sources/DesktopZones/Views/CollapsedZoneView.swift
Sources/DesktopZones/Views/LockedZoneDropView.swift
Sources/DesktopZones/Views/OverlayCanvasView.swift
Sources/DesktopZones/Views/ResizeHandleView.swift
Sources/DesktopZones/Views/WallpaperGlassView.swift
Sources/DesktopZones/Views/ZoneView.swift
Sources/DesktopZones/Windows/DesktopOverlayWindow.swift
Sources/DesktopZones/Windows/DisplayIdentity.swift
Sources/DesktopZones/Windows/FinderDesktopHit.swift
Sources/DesktopZones/Windows/NativeQuickHidePolicy.swift
Sources/DesktopZones/Windows/OverlayCoordinator.swift
Sources/DesktopZones/Windows/QuickHideController.swift
Sources/DesktopZones/Windows/QuickHideHotKey.swift
Sources/DesktopZones/Windows/QuickHidePolicy.swift
Tests/SelfTest.swift
USER_GUIDE.ru.md
USER_GUIDE.zh-CN.md
docs/code-phase-handoff.md
docs/current-status.md
docs/implementation-status.md
docs/native-validation.md
docs/quick-hide-native-research.md
scripts/build-app.sh
scripts/build-icon.sh
scripts/install-app.sh
scripts/probe-native-quick-hide.swift
scripts/run-tests.sh
scripts/verify-release.sh
```

## Next steps

Finish pass 1 by verifying the exact post-fix source diff and recording any outstanding per-file checks. Record exact checked revision and remaining native-only limitations. Then regenerate inventory and perform independent full passes 2 and 3, prioritizing concurrency/recovery and upstream/API/regression concerns respectively; reset the clean streak whenever material defects are found or production changes made. Continue until two consecutive clean full passes, minimum three full passes. No CI/build/test until explicit owner authorization. A clean static pass is not proof of native correctness.
