# DesktopZones — macOS Fences roadmap

Goal: a lightweight native macOS desktop organizer with real Finder icons, reliable double-click Quick Hide, and multiple displays. PecoFence and Stardock Fences are UX references, not source dependencies.

## Execution policy
- On 2026-12-08 the owner authorized integrating the current development source into `main` as an unreleased preview. This is not a native acceptance sign-off or approval to run CI or publish binaries. See [current status](docs/current-status.md).
- Build 37 passed both macOS 15 architectures in [CI 48917735493](https://github.com/lgg/DesktopZones/actions/runs/48917735493) at `77bf1be001741145b87e60922725d06c0ce04a01`: 16 Python tests on ARM64, Swift self-tests on both, line/function/region coverage 45.68% / 51.53% / 46.26%, ZIP/DMG/signature validation and two unexpired artifact sets at verification. Build 38 corrected Q15–Q17; Build 39 added bundle validation identity hardening; Build 40 protects external state endpoints and late directory observations; Build 41 binds identity batches and group publication geometry; Build 42 hardens CLI admission/report publication and removes silent test fixture exits. Build 43 corrects the unavailable acceptance CLI report regression. The requested static audit cycle remains closed. Build 43 CI [48925431474](https://github.com/lgg/DesktopZones/actions/runs/48925431474) passed 19 Python tests but failed Swift compilation on both architectures: escaping closure captures non-escaping readCurrent. Build 44 fixes the declaration without weakening actor isolation or geometry and identity checks. Build 44 passed [CI 48926171265](https://github.com/lgg/DesktopZones/actions/runs/48926171265) at `894984380e4be3a8e4bca0d296abb945365dfc13` on both macOS 15 architectures: 19 Python tests, Swift self-tests, line/function/region coverage 46.52% / 52.49% / 47.25%, no Swift compiler warnings in the job logs, ZIP/DMG/signature checks and both non-expired artifact sets. This verified application source predates the Node.js 24 workflow-only update (`8ed0c520164906cc4fc2f2ce24a29658256e1054`), which was not included in that macOS build run. The verified [v0.7.3 preview release](https://github.com/lgg/DesktopZones/releases/tag/v0.7.3) was published in [promotion run 48927763610](https://github.com/lgg/DesktopZones/actions/runs/48927763610) on 2026-12-12. Its immutable tag points to `894984380e4be3a8e4bca0d296abb945365dfc13` (Build 44). All six assets were validated and uploaded without a new macOS build. The Node.js 24 checkout ran successfully in promotion; the upgraded upload action will run during the next normally required build. Native acceptance is separate. Historical audit details: [static audit ledger](docs/static-audit-log.md).
- Hosted CI compiles and runs self-tests and verifies packaged bundles; real Finder/AX behavior still requires separate native acceptance.
- Preserve upstream attribution.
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
- [x] Conclude the static audit cycle at owner direction after the Build 29 targeted follow-up. Historical review counters remain in the [static audit ledger](docs/static-audit-log.md); native verification and future defect-triggered reviews remain separate.

## Final gate (Build 44 released; native acceptance pending)
- [x] Build 24: successful hosted CI, both architectures, ZIP/DMG artifacts and checksums; historical verified revision only.
- [x] Implement separate promotion workflow and offline regression fixtures (six local Python tests passed).
- [x] Implement A01–A11 and regression fixtures; thirteen offline Python tests passed. See [ledger](docs/audit-ledger-build27.md).
- [x] Implement the nine follow-ups A02, A11–A18, including negative regression sources. Fourteen applicable offline Python tests passed on exact blobs. See [build 28 ledger](docs/audit-ledger-build28.md).
- [x] Implement the four build 28 control-audit follow-ups A02, A14, A16 and A17 at source level; eight offline promotion/reuse Python tests passed. See [build 29 ledger](docs/audit-ledger-build29.md).
- [x] Close the remaining A17 regression-source finding: prove post-archive fault injection and exact recovery endpoints; [closure ledger](docs/audit-ledger-build29.md). No new runtime results.
- [x] Correct Q01 profile catalog identity and add negative regression sources. [Build 30 ledger](docs/code-quality-audit-build30.md).
- [x] Correct Q02–Q04 and add regression sources. [Build 31 ledger](docs/code-quality-audit-build31.md).
- [x] Correct Q05–Q06 and add layout identity regression sources. [Build 32 ledger](docs/code-quality-audit-build32.md).
- [x] Correct Q07–Q09 and add transaction identity regression sources. [Build 33 ledger](docs/code-quality-audit-build33.md).
- [x] Correct Q10–Q11 and add confirmation regression sources. [Build 34 ledger](docs/code-quality-audit-build34.md).
- [x] Correct Q12 and add initial watcher admission regression sources. [Build 35 ledger](docs/code-quality-audit-build35.md).
- [x] Correct Q13–Q14 and add journal/import identity regression sources. [Build 36 ledger](docs/code-quality-audit-build36.md).
- [x] Repair Build 36 CI compilation failure in FinderWorker without relaxing checks.
- [x] Build 37: both architectures passed full Swift regressions, 16 Python tests, shell syntax and package verification ([CI](https://github.com/lgg/DesktopZones/actions/runs/48917735493)).
- [x] Correct Q15–Q17; add late same-byte archive substitution regressions and isolate fixture flags. [Build 38 audit](docs/code-quality-audit-build38.md).
- [x] Bind build/install bundle verification to the directory identity; add substitution regressions (Build 39).
- [x] Protect lock/login endpoints from layout export and revalidate late watcher observations (Build 40).
- [x] Bind identity batches to a single Desktop root and revalidate group geometry after staging (Build 41).
- [x] Close requested static audit cycle: CLI admission, report identity, strict fixture guards (Build 42).
- [x] Preserve a fresh blocked report for a known acceptance command on unsupported builds (Build 43).
- [x] Correct the confirmed Build 43 Swift closure lifetime compilation error (Build 44).
- [x] Verify Build 44 source on both hosted architectures in CI 48926171265; check Swift warnings and new regressions.
- [ ] Observe the Node.js 24 workflow on the next normally required CI; do not repeat already verified application builds solely for workflow maintenance.
- [x] Promote the existing Build 44 verified artifacts without rebuilding: [v0.7.3](https://github.com/lgg/DesktopZones/releases/tag/v0.7.3), all six assets verified, promotion run 48927763610.
- [ ] Configure macOS CI and runner only after code complete; run local/native tests, build, smoke and manual multi-monitor tests.
- [ ] Fix all failures; verify actual Quick Hide behavior and Finder recovery on real Mac.
- [ ] Package ad-hoc-signed preview DMG and ZIP after both hosted builds pass; notarize if credentials become available.
- [ ] Report actual results; never mark unexecuted tests as passed.

## Acceptance
Double-click on empty desktop hides and restores panels and icons without moving files; clicks on icons and other apps remain normal; all connected displays work with independent layouts; unplug/replug does not lose positions; settings and group membership survive restart; failures preserve user data.
