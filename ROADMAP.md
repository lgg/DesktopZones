# DesktopZones — macOS Fences roadmap

Goal: a lightweight native macOS desktop organizer with real Finder icons, reliable double-click Quick Hide, and multiple displays. PecoFence and Stardock Fences are UX references, not source dependencies.

## Execution policy
- On 2026-12-08 the owner authorized integrating the current development source into `main` as an unreleased preview. This is not a native acceptance sign-off or approval to run CI or publish binaries. See [current status](docs/current-status.md).
- On 2026-12-11 the owner lifted the CI freeze for standard GitHub-hosted macOS runners. Consolidate changes before CI; keep native acceptance and redistribution permission separate.
- Hosted CI compiles and runs self-tests and verifies packaged bundles; real Finder/AX behavior still requires separate native acceptance.
- Preserve upstream attribution; upstream currently has no explicit license. Obtain permission or an appropriate upstream license before distributing modified builds or representing the fork as open source. Do not invent a license for upstream code.
- Prefer public macOS APIs; no file deletion/moving by default, no unnecessary permissions, no polling where events suffice. Preserve existing layout and Finder settings; fail safely.

## P0 — Quick Hide and display architecture
- [ ] Double-click empty desktop to hide all zones and desktop icons; repeat to restore. Never trigger on files, windows, menus or edit controls. Optional toggle, menu fallback; explicit permission handling and no interference with ordinary clicks.
- [ ] Restore original Finder visibility on exit, startup recovery and abnormal termination where feasible; avoid altering user-owned settings unexpectedly.
- [ ] Multiple displays: stable IDs, global/local coordinate conversion, per-display overlays and wallpaper cache, Retina scaling, hotplug, sleep/wake, rearrangement and disconnected-display recovery.
- [ ] Backward-compatible layout migration, preserve existing layout, atomic saves and corrupted-file recovery.

## P1 — Desktop organization
- [ ] Named zones, per-zone appearance and collapse/expand, locked/edit mode.
- [ ] Persistent group membership with stable file identity, no file moves by default.
- [ ] Native drag/drop, safe Finder coordinate changes, preview/undo and rollback.
- [ ] Automatic organization rules (opt-in), exclusion rules, deterministic sorting.
- [ ] Named layout profiles, import/export, restore per monitor topology.
- [ ] Settings UI, configurable gestures, keyboard/menu fallback, launch at login.

## P2 — Reliability and polish
- [ ] Finder relaunch, Spaces, Stage Manager, wallpaper changes, Retina/mixed scales, fullscreen and screen lock.
- [ ] Permission denial/revocation, Finder Stacks and Sort By conflicts, inaccessible files, coordinate failures, recovery journal.
- [ ] Event-driven performance, cache limits, no unnecessary background work.
- [ ] Accessibility, keyboard navigation, localization, documentation and test sources.
- [ ] Static audit of every changed path, migration, error handling, memory/lifecycle and race conditions.

## Final gate (CI authorized; distribution and native acceptance pending)
- [ ] Confirm licensing/permission before publishing modified releases.
- [ ] Configure macOS CI and runner only after code complete; run local/native tests, build, smoke and manual multi-monitor tests.
- [ ] Fix all failures; verify actual Quick Hide behavior and Finder recovery on real Mac.
- [ ] Package signed/notarized DMG if credentials available; no releases until approval.
- [ ] Report actual results; never mark unexecuted tests as passed.

## Acceptance
Double-click on empty desktop hides and restores panels and icons without moving files; clicks on icons and other apps remain normal; all connected displays work with independent layouts; unplug/replug does not lose positions; settings and group membership survive restart; failures preserve user data.
