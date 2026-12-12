# Final static audit ledger — 2026-12-01

Branch: develop/macos-fences. Starting revision: fa8868622add5d5820c1a7a44856050fd99a5909. Historical source checkpoint for passes 11–12: 2930c3522ae16b17a4b2448ae6a52cba66d356da. Current source includes the SDK compatibility correction below.

## Current Build 29 disposition

The Build 29 targeted control audit confirmed A02, A14, A16 and A17 production corrections by source inspection. Its sole remaining low-severity finding was a false-positive risk in the retirement fixture. The fixture now requires a unique injected error at the absent post-archive endpoint, both coordinate writes at target positions, the exact published Undo digest/document, preserved archive bytes, and exact recovery of original coordinates and prior Undo/journal state. No production source changed. Static audit cycle closed at owner direction; this is not a new clean repository-wide audit or proof of native behavior. Swift fixture execution and final exact-SHA hosted verification remain pending.
See [Build 29 ledger](audit-ledger-build29.md). The older acceptance counters below are historical and are not represented as a new pair of clean audits. Final hosted and native gates remain open.

## Historical acceptance counters

- Completed repository-wide static component reviews: 12 (9 non-clean, 3 clean at their respective source revisions). Passes 11 and 12 are consecutive clean reviews of the same production/test/script revision.
- Consecutive clean audits at the current source revision: **0 of 2**. Passes 11 and 12 remain historical clean component reviews; the subsequent real SDK compiler diagnostic reopened the gate. Local self-tests and full application compilation passed at 12595a8; native behavior remains unverified.
- Native Quick Hide: blocked on real macOS evidence, not implemented as native visibility control. See quick-hide-native-research.md and native-validation.md.
- No Actions dispatch, release, merge or native experiment performed. Owner completed a passing local self-test and production application build; see SDK follow-ups below. The Actions runs API returned zero runs for the Pass 10 source commit and its first audit checkpoint; earlier verification is recorded under the historical passes. The branch contains no workflow files.

## Pass 1 — completed, non-clean

Inventory obtained from recursive Git tree (63 tracked files, not truncated). Reviewed the production paths, upstream window/appearance/lifecycle/storage code, organization, recovery, scripts, and test source (including the full self-test). Localization catalog and direct literal call sites in 40 other Swift production files have now been cross-checked (194 keys; no duplicate keys or absent literal keys). Historical/current status and native validation documentation reviewed; upstream guide/release claims now explicitly marked historical. Reviewed the modified AppDelegate lifecycle/CLI paths at the post-fix revision. Restored a separate directory-stamp retarget regression alongside the repeated-start regression. Final Swift patches for all three source/test-changing commits were retrieved from GitHub and inspected after publication, including verification of the observer cleanup method and restored independent watcher test. Final inspected revision: 395c576a97fc42bee1c460a8a3919ec5c4ab8492. The pass covers the complete original inventory, with the added audit ledger and changed files rechecked. One full static pass is credited; it is non-clean due to the findings above. Native SDK/behavior remains unverified. Direct clone unavailable because the execution environment cannot resolve github.com; GitHub API source reads used instead. No assertion of successful compilation or tests.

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

The minimum of three repository-wide passes is reached, but all found material defects. Regenerate inventory for pass 7 and repeat until two consecutive clean full passes; reset the clean streak whenever material defects are found or production changes made. No CI/build/test until explicit owner authorization. A clean static pass is not proof of native correctness.

## Pass 2 — completed (non-clean), 2026-12-01

Pinned starting revision: ce43073ff745ae14a5700531acc66480690dbfed. Fresh recursive tree: 64 tracked files, not truncated, no workflow files. Inventory is the full Pass 1 list plus `docs/static-audit-log.md`; no other path changes. Priority: lifecycle cancellation, transaction recovery, persistent state and cross-component interactions. Independently reviewed the complete inventory, including full self-test source, packaging and read-only probe, localization, upstream/historical docs and current acceptance checklist. Reviewed post-change watcher and resize classification against the caller lifecycle and fixtures. Final inspected source revision: e888ea0a7af4008ae7da8704cb2261a651cf4490. The pass is non-clean; clean streak remains zero. Direct clone still unavailable (DNS), so immutable-revision GitHub source reads were used. No SDK or runtime verification.

- Found a queued automatic-organization authorization gap: `cancelPending` cancelled debounce work but did not invalidate a previously captured `Stamp` once the callback had already scheduled its Task. When a manual/modal action or lifecycle change ended with the same geometry and entry set, stale authorization could survive. Bind stamps to the existing debounce/cancellation generation; add a source regression that cancels without changing the directory, and retain the independent entry-change check. No CI/build/test.

- Resize matrix acceptance previously returned success when *every* variant (including Original) was safely blocked, including unverified Finder geometry. Require valid capture/observed metrics, unchanged metrics between scans, and a complete Original plan; only resized variants may report safe zero-write blocks. Add source-only outcome regressions.
- Reject Add Zone menu actions before cancelling deferred operations when an active Finder operation, recovery, modal, queued drop or inactive session prevents adding. A rejected add must not invalidate an unrelated transaction.

Next: independent Pass 3, prioritize cross-file/API and upstream regressions, then repeat whole-repository passes until two consecutive clean passes. The native-hide hardware blocker is unchanged.

## Pass 3 — completed (non-clean), 2026-12-01

Pinned starting revision: 497858a12ef61209056cc8be5c9203f085aefc43. Recursive tree inventory: 64 tracked files, untruncated, no workflow files; same paths as pass 2. Focus: cross-file invariants, API/build inputs, regression fidelity, display lifecycle and upstream behavior. No builds or tests executed.

- Found a stale opaque collapse cover: the cached static file could still exist unchanged while the selected desktop wallpaper or its presentation options had changed. Require the current display's wallpaper-source identity to match the snapshot at rendering; otherwise fall back to expanded, non-cover presentation. This is a visual-cover correction, not native icon visibility. Added source assertions for current, unknown and changed sources/options.
- Strengthened stale recovery/Undo confirmation regressions. Previous tests used malformed JSON and accepted arbitrary errors, so they could pass without exercising the intended exact-byte confirmation rejection. Use valid byte-distinct records, separate journal and Undo conflicts, inject non-live access, and assert no Finder/identity access and preservation of records.

- Entrypoint lifetime: AppKit's `NSApplication.delegate` is weak ([Apple API](https://developer.apple.com/documentation/appkit/nsapplication/delegate)); a local delegate with no strong use after assignment is not an explicit ARC lifetime guarantee for the run loop. Keep it alive using `withExtendedLifetime` across `application.run()`. Covers inherited startup and ownership of the lock, windows, monitors and menu in optimized builds. Native startup validation still required.

Reviewed all tracked components, including the inherited application entrypoint, AppKit ownership and event monitors, display/window/appearance paths, geometry and Finder planning/transactions, directory and drag observation, persistence, profiles and login service, menus/localization, regression source, packaging scripts and docs. Re-read the published patches and relevant call sites, checked the exact-byte confirmation fixture against executor entry guards, and reviewed the test script source list. Final inspected source revision: `385d1d335b53ce4997ac80237b70499c4f206409`. This pass is non-clean; the minimum pass count is satisfied, but no clean pass is credited. Native SDK and runtime verification remain frozen.

## Pass 4 — completed (non-clean), 2026-12-01

Pinned starting revision: `dc1dc5a1bbc3e41903073f8e4c0f94b49fdf463f`. Fresh recursive tree: 64 tracked files, untruncated, no workflow files; identical paths to pass 3. Cross-component review of all production Swift files focused on state transitions, cancellation, ownership, guarded mutation and callback boundaries. Cross-checked 36 AppDelegate selectors, 194 localization entries, all 25 named self-test entry points, and the 23 production paths in the self-test source list. These are source inspections, not executed tests or SDK validation.

- Found another cancellation-scope defect: manually switching off the Desktop watcher during an unrelated explicit Arrange/Undo/recovery invalidated the entire operation context, potentially interrupting an already-journaled transaction. Stop the watcher and invalidate only an active automatic operation; the watcher's stamp also independently revokes automatic authorization. The directory-invalidation callback remains conservative because a genuine Desktop path change may invalidate other work. Added a native acceptance scenario; no execution.

Reviewed all tracked components from the fresh inventory, including window/view lifecycle, entrypoint, persistence, transaction and coordinate guards, drag and watcher scheduling, localization/menu bindings, package/resources, native probe, packaging, self-test source and historical/current documentation. Cross-checked the newly published cancellation patch against `autoOrganize`'s defer, the single-operation guard, watcher stamp validation, and all operation-generation assignments. Final inspected source revision: `d8b5f91e9d885793d215b13cf77902829fbb5567`. This pass remains non-clean. The clean streak is zero; next pass must start from a fresh inventory. No native build, test, experiment or workflow execution.

## Pass 5 — completed (non-clean), 2026-12-01

Pinned starting revision: `e61d8de98f3000138d442786d0c19a4e79014699`. Fresh untruncated recursive inventory: 64 tracked files, no workflow files. Focus: cross-command admission, asynchronous lifecycle and preview evidence. No build/test/native experiment.

- A blocked Quick Hide hotkey/menu action could still open a modal during an active Finder transaction; stale panel and multi-display actions could cancel it before rejecting the request. Centralize manual admission (visible session, no queued drop, no modal, no active Finder operation) for relevant commands; preserve explicit restore/Cancel and watcher-disable semantics. Recheck the multi-display consent generation and queued login action; align the menu's mode and operation state. Add a pure truth-table source fixture.
- Resize Reflow retargeting previously accepted a same-name changed virtual item, Finder URL/type metadata, and folded-name alias or malformed metric until a later planner. Reject these before retargeting; CLI read-only matrix now captures/verifies actual stable identities across its two scans. Add metadata, ambiguity and metric rejection fixtures. This is not a proof of atomic Finder identity or native behavior.

- The per-item Finder fallback swallowed non-timeout extension-property errors and represented the object as extensionless. That could allow a <none> rule to select an item with unknown metadata. Read extensions only for non-folders; propagate failures to the existing failure rows so the scan cannot authorize a plan. The bulk fallback uses the same loop. Added a descriptor failure fixture; actual Finder property support remains a native gate.
- Guard stale type-grouping/resize commands against the same conflicting context. A cancelled reflow can leave the layout locked while retaining the capture: expose a direct Reflow Icons retry in the existing Lock Layout menu slot when idle.
- Checked Apple's DTS clarification on background NSAppleScript (serialized work is permitted since 10.6; https://developer.apple.com/forums/thread/759287) and the 2026 XProtect first-use issue (https://developer.apple.com/forums/thread/810258). Current background reads use a serial queue and an async continuation rather than blocking the main thread waiting for it. No speculative first-use workaround was added; require native cold-start/permission/latency checks on supported releases.

- After tracing modal entry rather than only final confirmation, invalidate pending background authorization before the admitted reset/profile/import/export dialogs and Finder-integration toggle. Previously a callback already dispatched before a dialog could survive cancellation of that dialog if it ran afterward. Native-drag and auto-organization opt-in dialogs also invalidate prior work and require the same lifecycle generation before enabling. The new admission check prevents these cancellations from touching an already-active explicit operation.
- Normalize folder extensions on decoding: the bulk read can return an extension for a folder, whereas the per-item fallback skips it. Without normalization an ordinary switch between read paths could look like object replacement. Added equivalent descriptor fixtures.

Reviewed all production areas against the pinned tree, with deeper checks on admission, menu enablement, deferred work, scan/identity evidence, persistence and recovery, native-hide boundaries and resize completion. Checked the packaging/test harness inputs, documentation claims and diagnostic probe; checked all 36 menu selector names, both reused retry localization keys, 25 named self-test entry points and 23 production paths in the self-test compilation list. Regression fixtures and published patches were inspected as source, not executed. This is a repository-wide non-clean review, not an exhaustive fresh line-by-line reread of every historical document or a verified SDK/behavior audit. Final inspected source revision: `73ce2d00eb7f2aa1227b765af15a5818626270d4`. The three source commits returned zero Actions runs. No workflow files in the tree. Clean streak remains zero; the next independent full pass must inspect the new baseline. Native Quick Hide remains blocked on real macOS evidence.

## Pass 6 — completed (non-clean), 2026-12-01

Pinned starting revision: `c0b6afb7b7e5d32d0c4b7742e167d84695beb3c1`. Fresh untruncated recursive inventory: 64 tracked files, unchanged path set, no workflow files. Reviewed roadmap and issue #1 before work. Focus on lifecycle interleavings not covered by the previous menu admission changes.

- A slow legacy login-item update could overlap an independently started Finder transaction or native drag and subsequently display a failure modal during that operation. Treat the login update as exclusive for new manual mutation/organization admission, native drag, explicit drop, automatic sorting and profile restore. Revoke already-dispatched work at login entry, check its captured generation before starting, cancel edit gestures, and revisit deferred topology restoration on idle. Explicit Cancel/Restore and disabling watchers remain available. Source truth table expanded to 32 cases; no execution.
- Stale Archive/Recover commands could clear a queued explicit drop even when no recovery was pending. Reject before invalidating anything. Finder integration consent and cancel-reflow consent now reject intervening lifecycle invalidation, rather than commit after the session changed and returned. Editor mutation also refuses modal conflicts. Source consent predicate fixtures added.

- Extend lifecycle generation binding to reset, layout import/export, save/restore/remove profile, General Settings and delayed desktop-hit diagnostics. Reject stale actions after a transient display/Space/session change; cancel edit gestures at dialog entry. Quick Hide failure and shortcut/gesture prompts also revoke dispatched background authorization before opening modals. Editor rename/transfer/configure/collapse confirmation now checks its own interaction generation (invalidated by screen/session/mode transitions), not just an equal zone value.
- Legacy Undo without saved metrics adopted a changed view-options tuple between its first scan and second preflight. Bind the first live metrics explicitly, even for group-only Undo; an isolated async regression checks two scans, exact original group/Undo bytes and no pending journal. Refuse virtual Finder members during Resize Reflow capture before entering edit mode. No test execution.

- New ARRANGE previously validated only destination display bounds, including an explicit drop or saved-group restore whose source anchor was outside every connected display. Such a transaction could create an Undo that its own target guard refuses. Require a valid original anchor as well for new ARRANGE; leave legacy Undo/recovery able to rescue an offscreen source to a valid endpoint. Added focused source regressions. Native coordinate conventions remain an acceptance gate.

- General Settings no longer opens nested warning modals before completing the rest of the admitted settings changes; accumulate warnings and display only after settings have been applied, with the original context still current. Align menu availability with the common command gate during login/Finder/modal/queued-drop conflicts; leave explicit cancellation, restoration and already-running watcher stop actions accessible. These are source-level UI changes, requiring native AppKit acceptance.

Reviewed repository-wide production components (including upstream), with targeted inspection of all changed patches, lifecycle and operation authorization, coordinate/identity evidence, persistence and recovery, editor/rendering and native-hide boundaries. Retrieved all 64 tracked files at the pinned baseline/final source revisions; checked literal localization references across all 41 production Swift files (194 translation keys, no duplicate keys or absent literal keys), all 36 menu selector names, 26 named self-test entry points and 23 existing harness source paths. Historical documentation and the test harness were cross-checked at component/claim and relevant fixture level, not exhaustively reread line by line. No SDK or runtime validation. Final source revision: `2010f039c52a4ce96c0a21b71a4abc19feed3475`. Actions runs API: zero for each of the four source commits; no workflow files. Six non-clean passes, zero consecutive clean passes; an independent clean pass is not credited. Native Quick Hide remains blocked on real macOS evidence, without adding speculative native writes.

## Pass 7 — completed (non-clean), 2026-12-01

Pinned starting revision: `5eb5608fd16975d878ac029f43ddc6ce01b1ccfa`. Fresh untruncated inventory: 64 tracked files, no workflows. Read AGENTS, ROADMAP and issue #1 before auditing. Independently traced callback ownership and the previous command-admission changes.

- A failing desktop watcher could invalidate unrelated manual Finder operations or group publication; use the same operation-scoped automatic cancellation already used by the watcher Stop action. Allow deferred profile restoration to be reconsidered after a login update in builds without the optional Finder controller (nil is not busy or pending recovery).
- A stale Resize Reflow cancellation/error dialog could reactivate edit mode in another Space/session after an asynchronous or modal context change. Check the original operation and geometry context before entering editing again, while preserving the captured session.
- Zone drag/resize gestures could start while mutations were blocked and later resume from stale geometry when a login/Finder operation drained. Bind interaction start and continuation to the current canvas/zone and common mutation gate, cancel denied gestures, and do not flush a cancelled resize on its late mouse-up. Frozen native regression scenarios added; no execution.

- Topology changes arriving during a manual modal or hidden desktop could be consumed by the delayed refresh while automatic restore was blocked, then never reconsidered on dismissal/restoration. Reuse one automatic-profile admission policy for scheduling and actual restore; reconsider on manual-dialog completion, Quick Hide restore and login completion. No polling added. The optional-controller case is included in a 288-case pure policy source truth table. Recheck editor admission on mouse-up as well as start/continuation, so a late release cannot flush during a conflicting operation. No test execution.

- Rechecking the new deferred restore path revealed a precedence conflict: an explicit successful profile restore, import or reset must not be immediately overwritten by the deferred automatic profile for the same topology. Mark only a successfully applied explicit layout change as handled, with the live rendered topology still matching. Cancelled or failed changes do not consume the automatic restore. Added frozen acceptance scenarios; simplified optional-flag fixture declarations for unambiguous Swift source syntax.

Rechecked all 64 tracked files at the final source revision with matching Git blob identities, compared the tracked path set against main (including original upstream components), and inspected admission/callback ownership, Finder transaction and recovery paths, native drag, rendering, state storage and packaging safety. Cross-checked the 194 literal localization keys against all 41 production Swift files, all 36 menu selectors, 26 named self-test entry points and 23 harness source paths. Checked direct system-preference mutation and file-mutation call sites; production filesystem mutation remains confined to app-owned state and the managed login plist. No native preference setter or Finder relaunch was introduced. The new truth-table fixture has 288 combinations, not executed. This is repository-wide component and source-consistency review with targeted detailed tracing; not a new exhaustive line-by-line reread of the full historical documentation and all test cases, nor a Swift SDK/runtime verification. Final inspected source revision: `5f0026199b6a00cdc6cd58c62c70d74cd5094c5e`. Zero Actions runs for all three source-changing commits. Seven non-clean passes; clean streak zero. The native hide hardware gate is unchanged. The next independent review starts at this baseline.

## Pass 8 — completed (non-clean), 2026-12-01

Pinned starting revision: `bd79cc16eefe56a73e560927c5de9ce05d77dd3e`. Fresh untruncated inventory: 64 tracked files, no workflows. Read AGENTS, ROADMAP and issue #1. Independent focus on reversibility, partial recovery and explicit-drop identity boundaries.

- Partial recovery previously sent only unrestored members to the executor. The executor then treated already-restored journal members as unrelated obstacles, rejecting even an original overlap between two recorded members that ordinary Undo permits. Include all recorded members in the verification set, with unchanged entries never written. Preserve unrelated-target protection for actual moves; unchanged recovery entries need no new destination clearance. Reject new arrangements with a source footprint blocked by an unrelated icon, since they would create an immediately unusable Undo. Source fixtures exercise partial recovery, unrelated obstruction, no-op verification and source overlap. No coordinate writes or tests executed.
- The accepted pasteboard drop identity was checked before the asynchronous Finder scan but the expanded preview could recapture a different same-name identity. Require the expanded plan's identity map to include the exact accepted identities before displaying the confirmation, even when group membership is already unchanged. Add subset/missing/replacement source regressions.

- Mirror the source-footprint reversibility guard in the shared preview planner. This keeps preview-only/CLI results, manual confirmation and automatic-rule planning aligned with the executor, instead of advertising a plan that the preflight cannot authorize. Add a synthetic source-overlap preview regression, with an unobstructed planned destination. This is intentionally conservative: an originally overlapping unrelated icon may need manual repositioning before arrangement. No execution.

Reviewed the whole tracked inventory at component level, with detailed independent tracing of layout migration/persistence, preview and identity capture, ARRANGE/UNDO/recovery endpoints and journal verification, native drag, watcher scheduling, editor/rendering and the inactive native-hide model. Retrieved all 64 tracked files at the final source revision with matching blob identities; all 41 production Swift files cross-checked against 194 localization keys (no duplicate/absent literals), all 36 menu selectors, 26 named test entry points and 23 existing harness source paths. Rechecked published patches and existing fixture geometry against the added reversibility rule. Historical documentation and the complete 2,729-line self-test were not reread exhaustively line by line; no compilation, test execution or native verification. The two source commits returned zero Actions runs, and the tree has no workflows. Final source revision: `219f504f929578c1bd0eca6564c4c78d88e8737f`. Eight non-clean passes; clean streak zero. True native Quick Hide remains blocked on hardware evidence. The next independent pass must inspect this baseline.

## Pass 9 — completed (clean static component review), 2026-12-01

Pinned starting revision: `4d1a883509cb693dc4b18a8f95f9d0d55437acbe`. Fresh untruncated inventory: 64 tracked files. All production/test/script blobs are unchanged from the final inspected source revision in Pass 8; only the audit/status documentation changed. No workflows.

Independent focus: regression-source consistency, input and persistence contracts, cross-component ownership, permissions and release boundaries. Read the entire 2,729-line SelfTest source in sequential line ranges, including every named test and the inline main fixtures. Inspected the new partial-recovery, original-footprint, accepted-drop identity and prior legacy-Undo/cancellation cases against planner/executor and journal contracts. Traced ARRANGE, UNDO and RECOVER publication and exact endpoint verification; reviewed managed-state read/replace/archive, group and profile persistence, layout migration, command/lifecycle and watcher/gesture ownership, display geometry, editor/view interaction and rendering budgets, preference and login controls, menu/localization, entrypoint, manifest/resources, packaging and self-test harness, diagnostic probe and all documentation at component level. The native-hide model remains unconnected to a system preference writer. No new actionable source defect identified in this review; no production, script or test changes. This is a whole-inventory component-level static review with a full sequential reread of the self-test, not a fresh exhaustive line-by-line reread of every unchanged production file or historical document. No compiler, native SDK, AppleScript execution or runtime verification. Clean streak: one of two; a second independent clean review is still required. Native Quick Hide remains blocked on hardware evidence.

## Pass 10 — in progress, non-clean checkpoint, 2026-12-01

Pinned starting revision: `b10aec62798ee8bacc09a51173d94d4214bc23d2`. Fresh recursive inventory: 64 tracked files; all 37 main-branch paths retained; no workflow files. Read AGENTS, ROADMAP, issue #1 and prior audit/status records. Independent native visibility research corroborates Show Desktop/Mission Control reveal and Finder restart limitations; file metadata mutations are not a desktop-only solution. No production native writer added.

- Native drag provenance: a supplied AX title that could not be resolved to any current Finder item was silently treated as absent, permitting geometry-only matching. Require an exact resolved title when one was supplied. Three new source assertions cover unresolved title, matching title, and refusal of completion with unresolved provenance. Finder versions that expose shortened display names may conservatively refuse automatic tracking; explicit drop remains available. Native acceptance must check hidden extensions, display names and renames. Source revision: `6eea6bcd97b0cb2e5865b995bfa0dc6e995fd1e1`. Actions runs at that revision: zero.

This checkpoint is not a completed full audit. The prior nine component-level reviews remain historical evidence, not nine fresh exhaustive line-by-line audits. The new production change resets the consecutive clean count to **zero**. Continue the independent full inventory review, including the remaining controller/executor/core paths, inherited UI/rendering, all test sources and documentation. No compilation, test execution, native experiments, release or merge. Native Quick Hide remains hardware-blocked.

### Pass 10 continuation checkpoint

Rechecked all 41 production Swift blobs at `c665f1b8672f2a7af0e2a0485457dc5bdb5553c9` against the fresh recursive tree; the 194 literal localization keys are unique and no direct literal call is missing a translation. Re-read the remaining executor, organization controller, persistent membership and Finder core paths, application lifecycle/admission and menu state, overlay rendering and wallpaper glass; examined the 23 harness inputs and all 26 named test entry points; sequentially reviewed SelfTest lines 1–1400, including the new drag regressions and asynchronous recovery fixtures. The remaining test source and historical documentation need full independent reread before claiming completion. No further production defect confirmed in this continuation. No source was compiled or executed. A single bulk connector read exceeded its tool-call cap; split reads were used for the 41 Swift files. Direct checkout was unavailable due to DNS. Preserve this checkpoint rather than claim a clean or completed audit. Next: finish the test ranges 1401–2737, remaining independent file/document review, and then start the next full pass after resolving any findings.

### Pass 10 — completion (non-clean), 2026-12-01

Resumed at `3144f927370a6bf6a826c9af5ab100d86953ac55`. Reconfirmed the untruncated 64-file inventory, all original upstream paths, AGENTS and issue #1. Sequentially reviewed the remaining SelfTest lines 1401–2737, completing the full baseline test-source reread; re-read state storage/profile/backup paths, login/single-instance and lifecycle, display/rendering and editor callbacks, watcher/drag, Finder controller/executor, native hide evidence and transaction model, package resources, scripts, current and historical docs at component level. The preceding continuation records the 41 matching production blobs and localization audit. No second speculative native backend introduced.

- Legacy login-agent recovery: a failed bootstrap or an interruption after bootout could strand the owned plist, with subsequent disable attempts always failing because the service was already unloaded. The removal path now accepts a narrowly corroborated missing-service result (ESRCH/113 from bootout, successful read-only GUI domain query, 113 from the exact service query), rejects unknown failure and signal termination, rechecks exact original bytes, and verifies absence after cleanup. The numeric statuses are empirical, not a public API contract; unexpected results retain the original plist for review. Apple documents that legacy ServiceManagement status describes authorization rather than proof of a loaded service ([Apple migration guide](https://developer.apple.com/documentation/servicemanagement/updating-helper-executables-from-earlier-versions-of-macos)); the missing-service status behavior is corroborated by [launchctl reference examples](https://thrysoee.dk/launchctl/) and [reported bootout behavior](https://github.com/headroomlabs-ai/headroom/issues/1289). The existing mutation remains restricted to an explicitly disabled, exact owned plist; no new native-hide writer or elevated command. Added 15 pure policy case instances (1 success, 2 × 5 status combinations, 4 unrelated failure statuses) and a frozen hardware scenario. Source commit `2930c3522ae16b17a4b2448ae6a52cba66d356da`; retrieved published patch and verified zero Actions runs for it.

The full inventory/component review spanning the two checkpoints is complete and non-clean; ten such historical and current reviews are recorded, and the clean streak remains zero. This is a static component audit with full sequential reread of the baseline SelfTest, not a claim that every historical documentation line or every unchanged production line was independently reread in each prior review. No build, test, native experiment, release or merge. Start the next independent review at the final source revision, prioritize cross-component permissions, event ownership and recovery/rollback, and repeat until two genuinely clean repository-wide audits. Native Quick Hide remains blocked on hardware evidence.

## Pass 11 — completed (clean static component review), 2026-12-01

Pinned starting revision: `767b08c2dc4fa5efc3608b4a6c382e211acefc5e`; production/test/script content is identical to source checkpoint `2930c3522ae16b17a4b2448ae6a52cba66d356da`. Fresh recursive Git inventory: 64 tracked files, not truncated, 41 production Swift files and no workflow files. Retrieved all 64 tracked blobs in batches and compared the reported blob identities with the tree (64/64 matched). A larger batch exceeded the connector's per-call limit; smaller batches completed.

Independent focus: event ownership, external mutations and interruption/recovery contracts. Examined mutation, lifecycle, modal, asynchronous, observer, cancellation and ownership-sensitive call sites across the inventory, then traced the applicable source paths: AppDelegate admission and queued drops, directory generation/stamp and drag task cancellation, menu and canvas/window ownership, visual cover and gesture restoration, display geometry, renderer and appearance settings, managed state and profile endpoints, Finder preview/Undo/recovery, identity and rule guards, launch agent fallback and single-instance ownership, native-hide diagnostic-only boundary, packaging scripts and test harness. Rechecked the new launch-agent policy and existing regressions; no unrelated login error is reclassified as successful cleanup. No production, test or script changes; no new actionable source defect identified. This is a whole-inventory component-level review with targeted source rereads, not a fresh exhaustive sequential reread of the 2,756-line self-test or every historical documentation line. No compilation or execution. Actions runs at the source commit and Pass 10 completion commit were zero. First clean pass of the required two at this source checkpoint; native Quick Hide remains hardware-blocked.


## Pass 12 — clean — independent static interface, compatibility and regression review

- Reviewed starting commit `d6666212b56612505fae3368351dcf67f6b73d06`; unchanged production/test/script checkpoint `2930c3522ae16b17a4b2448ae6a52cba66d356da`. Fresh recursive inventory: 64 tracked files, 41 production Swift files, no workflow files. All 64 blobs retrieved and matched against the pinned tree. Only documentation differs from the source checkpoint.
- Independently checked package and deployment declarations, application entrypoint, resources, build/install/release/test scripts, 194 distinct localization keys and literal production localization calls, all 36 menu selectors against declared methods, all 26 named test entrypoints and the 23 production Swift inputs in the self-test harness. Rechecked the 15 legacy login-item policy cases (source only). The self-test contains 2,756 lines; no coverage or passing-test claim is made.
- Traced controller admission and cancellation, native drag and explicit drops, rule planning, resize/reflow, scan gate, URL and identity evidence, membership publication, executor pre/postflight, journal and Undo/recovery, display and window ownership, Finder hit-testing, wallpaper/overlay rendering and native-hide diagnostics against their callers and regression scenarios. Reviewed user guides, roadmap, and historical/current documentation. This was an independent whole-inventory component review with targeted source rereads, not a fresh exhaustive line-by-line reread of every unchanged file or historic document.
- No new confirmed material defect; no production, test or script changes. Pass 12 is clean for the static component-review gate. Together with Pass 11, this establishes the required two consecutive clean component reviews at the same source revision. It does not establish zero defects or native compatibility.
- Native Quick Hide remains explicitly hardware-blocked; no cover is represented as true hiding. The next discriminator is real-Mac evidence per the frozen native-validation plan. No additional speculative native backend is justified by the present evidence.
- Actions runs at reviewed documentation commit: 0. No build, compiler, test, native experiment, workflow dispatch, release or merge performed. Keep all execution frozen pending explicit owner authorization.

## SDK validation follow-up — 2026-12-01

Owner-reported local self-test compilation on arm64 macOS 26.6.2 (25G83), Apple Swift 6.3.3, failed at FileArrangementExecutor.swift:733: the direct NSAppleScript.executeAndReturnError result is nonoptional in this SDK. Self-tests did not execute. Reviewed all 44 tracked Swift files for NSAppleScript execution call sites; the two production invocations now use optional receiver chaining and explicitly require an empty error pointer (nil dictionary) before decoding. The write path clears the prior compilation error pointer before execution. Existing authorization, journaling and decoding checks are preserved. Recompilation is required; no passing result claimed. Historical clean streak reset. No GitHub Actions run requested.

## Local self-test follow-up — 2026-12-01

Owner reran revision 1685bc83f1ce7497a122f7f3a6269667d215fe1d on arm64 macOS 26.6.2 / Swift 6.3.3. Swift self-test compilation succeeded with two captured-variable warnings; execution stopped at the Finder membership scan AppleScript compilation assertion. Actual AppleScript compiler message was not emitted by the previous harness. Temporary layout corruption/external-change messages preceded the failure and are expected fixture scenarios. Updated the harness to compile all five script variants before other tests, print every compiler error dictionary and numbered synthetic source, include the production guarded writer with URL and metrics checks, and retain multi-item writer compilation. Transaction fixture mutable state now has explicit MainActor isolation instead of captured mutable locals. No Finder AppleScript execution is added, no production syntax workaround guessed, and no passing result claimed. Await owner rerun; Actions remain unused.

## AppleScript compiler correction — 2026-12-01

Owner reran revision 828dc1f46b2d62f7f66672b64f1d7218539b7150. No Swift warning appeared in the supplied output. The unguarded arrangement script compiled; the membership, selection, drag-completion and guarded arrangement variants failed with AppleScript -2741 at the obsolete `expansion` consideration. The UTF-16 error range in the membership script identifies that exact token. Removed only this unsupported consideration in all five source templates (four read comparisons and one generated writer URL guard); retain case, diacriticals, hyphens, punctuation and white space per Apple's [current archived language guide](https://developer.apple.com/library/archive/documentation/AppleScript/Conceptual/AppleScriptLangGuide/reference/ASLR_control_statements.html). All existing identity, timeout, journal and postflight safeguards remain unchanged. Added source regression checks alongside the five-variant compile preflight. This is a targeted correction; compilation of the corrected revision and full app build are not yet verified. No GitHub Actions requested.

## Full application compilation follow-up — 2026-12-01

Owner-provided terminal output at d9509477af865f1deb479b911fb00eae4a131a56 on arm64 macOS 26.6.2 / Swift 6.3.3: all five AppleScript preflight variants and the multi-item arrangement check passed; the complete harness printed Desktop Zones self-test passed. No Swift warning appeared in the supplied output. The subsequent production build failed with eight reported diagnostics: one type-check complexity error in the diagnostic display summary, three implicit-self capture errors in CLI write-context validation, and four actor isolation errors in the explicit drop planner and its eligibility closure. Split the diagnostic array from the per-display formatting and use typed intermediate values; explicitly capture self for the CLI authorization closure; mark the nested asynchronous drop planner @MainActor and explicitly qualify its accesses. Do not remove any identity, context or topology check. No production native experiments or CI runs; full app compilation and test rerun remain outstanding. The 23-source harness does not compile these UI/controller sources, so passing self-tests alone cannot establish whole-app compilation.

## First successful local production build — 2026-12-01

Owner-provided terminal transcript confirms revision 12595a8904be499b51ffb2854299b351c106b6a2 on arm64 macOS 26.6.2 (25G83), Apple Swift 6.3.3: all five AppleScript preflight variants and the multi-item arrangement compilation passed; complete harness printed Desktop Zones self-test passed. The expected synthetic corrupt-layout and external-change guard messages did not fail the suite. Production build linked DesktopZones and completed in 24.66 seconds; build-app.sh completed signing and verification, returning .build/app-bundle/Desktop Zones.app. No warnings or errors appear in the supplied run. This is owner-reported local evidence for the pinned revision, not a coverage measurement or proof of native Finder execution, app launch, compatibility with other OS versions, or readiness for release. No CI, native visibility experiment or merge requested. The static audit streak remains 0/2.

## First real UI feedback — 2026-12-01

Owner reported on the successful local build at 12595a8: menu Quick Hide works, double-click on the visible cover restores, but double-click on the visible desktop does not hide even with the gesture enabled. Zone panels were not draggable; edit-mode status was not confirmed. Targeted review found that the asynchronous global NSEvent monitor incorrectly required the current pressedMouseButtons left bit to match each delivered down/up event; Apple's [pressedMouseButtons documentation](https://developer.apple.com/documentation/appkit/nsevent/pressedmousebuttons) explicitly states the snapshot is independent of delivered events and unsuitable for tracking. Source commit 07e8f3de24ec759ba429790fbcc347010dd599a6 tracks delivered left events, allows either current left bit at intermediate steps, rejects modifiers/non-left events and held non-left buttons, preserves the complete two-click state machine, per-event Finder empty-hit checks and requires no buttons held before toggling. The Finder AX fallback also now accepts an ambiguous AXWindow with nil/AXUnknown subrole only when the exact Finder desktop-icon window layer is independently verified and ordinary-window/icon ancestry is absent. Known standard windows, app-wide hits and icon roles remain rejected. Added policy/queued-event regression sources and privacy-preserving last second press/release diagnostics in the existing Diagnostics dialog. Root cause of the owner's exact hardware failure remains unconfirmed; corrected source has not been compiled or run. Existing visual cover remains unchanged; no native hide writer. Zone editing issue remains unconfirmed and unchanged. No CI or native test triggered.

## Build 30 targeted code-quality follow-up

Build 30 addresses code-quality finding Q01: bind named layout profile catalog consent to the exact owned file version as well as serialized bytes, across synchronous/asynchronous capture, no-op verification, staging and final publication. Same-byte replacement and replacement during the final context callback now fail closed; existing backups and assertions are retained. The Swift regression source exercises stale no-op, stale removal and late replacement and verifies preservation of the independent file. No native test, build, hosted CI or release executed; final verification must use the exact Build 30 revision.

## Build 31 targeted code-quality follow-up

Build 31 corrects Q02 (watcher restart revalidates the live alias/root/version after asynchronous observation; same-root drift schedules a fresh observation, not stale success; no stamps during active observations), Q03 (Quick Hide independently bounds full-resolution native cover surfaces before wallpaper decoding), and Q04 (permanently discarded overlay/cover windows close through one shared retirement path, including rejected cover preparation). New Swift regression sources cover restart-time mutation/alias retargeting and native cover budget boundaries. WindowServer memory reclamation and runtime lifecycle checks remain native acceptance tasks. No CI, build or release was started.

## Build 32 targeted code-quality follow-up

Build 32 corrects Q05: the main layout baseline retains the exact owned file version and bytes from initial read through synchronous save, background save, layout replacement, corrupt backup and read-only Finder admission. Same-byte independent replacements fail closed; verified publication supplies the new identity. Q06 checks the original manual-consent generation before a queued export task may open an overwrite confirmation, and consolidates profile save/removal error handling into the existing layout error reporter. New regression sources exercise four layout identity paths. Native execution and final CI remain pending; no OS-level compare-and-swap is claimed.

## Build 33 targeted transaction code-quality follow-up

Build 33 corrects Q07: prepared group transitions retain owned endpoint identity through staging, worker authorization, publication and removal. Q08 binds active Undo identity from transaction entry through replacement/quarantine/completion and captures recovery journal identity before asynchronous work. Q09 verifies committed Undo/group identities before and after durability synchronization and during journal archive; a late mismatch retains or re-establishes the journal. Swift regression sources cover same-byte group replacement/removal, Undo substitution and group substitution during flush. No native test, build, hosted CI or release executed. Cross-process confirmation before transaction entry still uses existing byte-based APIs; no filesystem CAS is claimed.

## Build 34 targeted confirmation code-quality follow-up

Build 34 corrects Q10: standalone group capture, rule planning, explicit drops and native drag baselines retain the endpoint path, owned version and exact bytes from confirmation through publication (including no-op checks). Q11 binds interactive Undo, recovery and archive confirmations to exact Undo/journal identities and, when applicable, the current group endpoint. Shared endpoint capture reads the payload once and checks identity around it; existing publication checks remain. New regression sources cover stale and late group replacements, wrong-store absence, stale Undo/recovery/archive consent. No native test, build, hosted CI or release executed; no OS-level compare-and-swap is claimed. Byte-based executor APIs remain for direct programmatic operations/tests; interactive production entry points use typed confirmations.

## Build 35 final targeted watcher follow-up

Build 35 closes Q12: initial and repeated watcher startup share live alias/root/revision validation after asynchronous reads. Initial drift, cancellation, revocation or read failure stops the unadmitted watch; repeated same-root drift schedules observation without falsely reporting success, including when a fresh read differs from the installed baseline. Prior Q01–Q11 source corrections retained. New Swift fixtures inject revision/alias/root substitution, cancellation, revocation and failure before initial baseline publication, then verify explicit fresh startup. No hosted CI, native tests, build or release executed.

## Build 36 cross-component follow-up

Build 36 corrects Q13: the manual Native Hide recovery journal retains its exact owned endpoint identity from creation/read through user confirmation and final archive validation. A same-byte replacement (including one injected during final validation) is preserved instead of archived; the current preference/context is rechecked at the archive boundary. Synthetic transition-model fixtures cannot authorize live retirement. Existing native backend remains diagnostic-only; no system preference writes enabled. Added stale/late substitution regressions and explicit fresh-confirmation success. No native test, build, hosted CI or release executed.

Q14 (Low): imported layout source snapshots now retain the descriptor-verified file identity and bytes, and reject same-byte source replacement before or during layout staging. The source remains read-only and may be foreign-owned or hard-linked; owned destination rules are unchanged. Stable read comparison reuses the full identity (including birth time). Regression sources cover stale/late replacement and successful fresh hard-linked input.

Offline verification on Linux: `python3 test-install-state.py -v` — 7 passed, 1 Darwin-exclusive rename fixture skipped. Both copied files verified against exact Git blob IDs (`0606dc54b37647b8defba92fb9f1457f35aad043`, `2351a03a14fd500aac73cc333b7dc6d6bd9c2dd7`). This does not execute the new Swift fixtures or prove macOS behavior.
