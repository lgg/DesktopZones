# Native validation checklist (frozen)

**Local compilation and self-tests are owner-authorized; native behavior experiments require separate approval.** Self-tests and production build with ad-hoc signing and bundle verification passed at 12595a8 on arm64 macOS 26.6.2 / Swift 6.3.3. Native manual checks remain unexecuted.

## Build and static review gate
- [ ] Review entire changed Swift tree against Swift 6.1 and actual macOS SDK; AppKit, Carbon, AX, CoreGraphics and AppleScript API signatures and actor isolation.
- [ ] Verify shell test source list and package/bundle configuration. Check source tests and build with the intended macOS runner only after approval.
- [x] Run self-tests and build on the first local target: arm64 macOS 26.6.2 / Swift 6.3.3. At 12595a8, all six AppleScript compilation checks, the complete self-test, production linking and signed-bundle verification passed. Repeat for subsequent source changes and other supported targets.
- Preserve upstream attribution and accurate licensing statements; the separate release-confirmation checkbox was removed by the current owner release policy.

## Real hardware
- [ ] Fresh install, prior 0.7 migration, unsupported future layout, corrupt JSON, storage permission failure, import invalid profile, reset and restart; external file replacement while running must preserve external bytes, no-op arrangement must retain prior Undo, layout export must refuse managed state paths.
- [ ] Primary display; external display left/right/above/below; mixed Retina scales; mirrored displays; docking, disconnect/reconnect, change main display, screen rotation and resolution change.
- [ ] Quick Hide: double-click empty desktop and restore on all screens; icon double-click, Finder window, other apps, menu bar, Dock, modified clicks, triple click, drag, edit mode, modal dialogs. Confirm no false triggers or lost input.
- [ ] Accessibility denied/revoked, shortcut conflict/held key, solid fallback off/on, static JPG/PNG/HEIC, changing and dynamic wallpapers. Measure cover memory and latency; document actual visual limitations.
- [ ] Spaces, Mission Control, full-screen apps, Stage Manager, lock/unlock, screen sleep, system sleep, fast user switching, Finder restart, application crash.
- [ ] Collapse and expand zones, overlapping or clipped zones, drag/resize/rename, transparency, keyboard navigation, Russian and English layout. Optional locked-mode drop strips: default off, visible only in eligible geometry, existing Desktop items only, copy drag semantics, no actual file copy/move, cancel or reject after topology change, ordinary icon clicks remain functional outside the strips.
- [ ] Finder Automation permission denied/revoked; Stacks, sort and snap-to-grid; preview no writes; apply with unrelated files near targets; stale preview, duplicate names, renamed/replaced files, virtual drive icons; saved-group restore and native drag tracking.
- [ ] Experimental multi-display Finder: verify global logical coordinate convention before applying writes, use harmless disposable test files; undo after topology change must refuse.
- [ ] Restore when all recorded icons were already at their original endpoints, when only some were moved, and when unrelated active Undo was externally substituted; verify no premature journal clearing. Reject long-held, interleaved right-button and out-of-order gestures.
- [ ] Kill app during a coordinate transaction; journal retained; recover known endpoints, refuse user-moved/occupied targets, archive only with explicit approval; verify no files moved/copied/deleted.
- [ ] Auto-sort event bursts, cancellation, pause during edit/sleep/Quick Hide, invalid directory, no background CPU polling; verify prior Undo and backup retention.
- [ ] Measure idle CPU/RAM, drag latency, multi-display cache size, repeated Quick Hide and lifecycle memory stability.
- [ ] Check no private data in shared reports/screenshots or repository. Keep real file names and paths local.

## Additional acceptance cases
- [ ] Replace the saved group, Undo or pending journal externally while confirmation is open; reject the stale confirmation without changing the new record. Explicit capture preserves disconnected/missing assignments.
- [ ] Start a drag or switch Spaces while a background rescan is queued; stale work is canceled, not replayed. Verify Finder restart, timeout and denied Automation abort safely; no total latency claim until measured.
- [ ] Invoke acceptance CLI directly as an executable: exit 0 only for successful commands, 1 on execution/report failure, 2 on blocked preconditions. Verify a busy instance and incomplete Finder responses return nonzero. Reports contain local file names; do not publish them without review.

## Acceptance
Record OS version, display geometry (no UUID), expected/observed behavior, pass/fail and reproducible steps. Do not label an unexecuted check passed.

## Native drag / Quick Hide additional acceptance
- Verify native drag observation across the entire expanded zone (not just the strip), including multiple selected files/folders/aliases, Escape, drop onto folder, modifier-copy and unchanged coordinates. Verify unrelated saved assignments remain unchanged and collapsed/overlapping destinations do not write membership. Measure the main-thread latency of the before/after Finder scans and event timing; do not enable by default if the baseline is stale or interferes with Finder.
- Use the read-only [native Quick Hide probe](quick-hide-native-research.md#read-only-probe) to establish whether a no-cover mechanism can safely hide and restore items, including dynamic wallpaper and Show Desktop. No system preference mutation is implemented by this branch.
- For explicit drop strips, confirm persisted group membership across restart, including already-positioned icons and group-file changes while the preview is open. Verify combined Undo, group-only Undo, recovery after coordinate writes but before group write, recovery after group write but before journal archival, originally absent group state and external group edits blocking combined recovery. Check cover double-click interruption and Accessibility revocation.

- Test legacy/SMAppService upgrade paths, foreign or damaged launch agent plists, failed bootstrap/bootout and duplicate registration prevention. Test unreadable and symlinked state, exclusive pending publication and interrupted journal creation; do not manually delete uncertain recovery records.

- Test clean staged build, signature verification, upgrade with existing backup, invalid bundle identity, running app refusal, failed staged copy and rollback after replacement interruption. No installer/build script was executed during the source phase.

- Check that Finder exposes the actual desktop selection before and after the baseline scan. Confirm multiple selected icons update their groups, and unselected icons that change position independently cause no membership write.

- Test rapid enable/disable of drag tracking, option/control modifier changes mid-drag, missing mouse-up, stale input and long drags. Verify newly written managed state permissions and recovery under interrupted filesystem publication.

- Verify group-only changes when no coordinate write is needed; test a concurrent external icon move/add/remove during an arrangement and ensure the journal is retained, no automatic unrelated rollback occurs, and recovery reports the conflict. Test symlink and mounted-volume icons as unmovable obstacles.

- Verify icon sizes (small through largest supported), text sizes and item-info labels against the estimated footprint; side labels and non-free arrangement must fail closed. Changing view options after preview or before Undo must retain the journal and refuse incompatible writes. Check actual metrics AppleScript descriptors and native anchor calibration.

- Confirm source-icon anchor matching and endpoint tolerance on real hardware, including mixed-scale/offset screens, quick mouse release, overlapping icon images, selection changes and Stacks. If the asynchronous baseline scan does not finish before release, drag tracking must skip membership persistence without interfering with Finder.

- Verify automatic/manual rules leave saved members of disconnected/deleted zones untouched; conflicting members in a rule target block reflow. Expand populated collapsed zones before arranging. Confirm selected-icon displacements for multi-selection drags and refusal if layout/group data changes during preflight.

- Verify resize from partially offscreen positions without oscillation, interrupted editing during screen/Space changes, stale context menu actions, and external file drops showing a prohibited cursor. Check VoiceOver labels on rename/delete controls and profile/reset confirmation after an independent layout change.

- Verify exact Undo archival, temporary Finder view changes preserving Undo, and scans interrupted by directory-entry changes. Exercise 256+ items with drag tracking and large/slow desktop scans; ensure refused scans never write coordinates. Measure end-to-end UI responsiveness rather than interpreting AppleEvent timeouts as a total bound.

- Compare in-app native preference diagnostics with the standalone probe before/after a manual System Settings toggle. Confirm explicit absence versus false, current-host precedence and effective-value propagation. Verify the pure recovery policy on macOS, but do not enable a preference writer until actual visibility and ownership/restoration are established.

- Test same-name variants on case-sensitive APFS (case, accents, width), selection changes, and a view change during multi-item writes. Ambiguity must fail closed. Verify explicit Undo is not immediately superseded by a previously queued auto-rule event.

- Verify metadata-only Finder .DS_Store writes and in-place content edits do not initiate an arrangement, while a visible add/remove/rename/replacement does. Check paused and canceled events, directory rename/replacement and churn during debounce. A failed enumeration should disable automation safely rather than retrying writes.

- Verify exact aggregate raster allocation on mixed-scale displays, same-path wallpaper replacement with identical size/mtime, collapsed cover invalidation, and delayed global click delivery while Finder/AppKit is busy. Pixel budgets are not total process RSS guarantees.

- Verify group capture when outside items are replaced during confirmation, and native drag when Finder loses focus or another drag starts during the completion scan. Check group-only Undo under sorted view settings and repeated report open/close memory behavior.

- Verify save failures during reset, quit with unsaved edits, and coordinate organization immediately after a debounced edit. Exercise appearance controls with Russian labels, accessibility, environment renderer overrides and repeated display-menu refreshes. Verify state readback and failed publication handling.

- Verify arrangements on display edges and with large icons/item info, including adjacent monitors. Compare native icon footprints to the estimate; exercise dense desktop capacity and measure planner latency. Undo and recovery should restore preexisting valid edge anchors without enforcing new-arrangement geometry.

- Verify asynchronous read-only/preview responsiveness, cancellation on Space/display/session changes, and disabling automatic organization while a scan runs. Confirm serial AppleScript behavior and Automation permission attribution on supported macOS versions. A cancelled read must drain before any new transaction starts. Native drag and executor write scans are still synchronous at this checkpoint.

- Verify short native drags ending before baseline return do not save groups; longer drags remain responsive, and a second gesture, key, permission loss, or Space change discards the first scan. Check resize preview/rescan cancellation preserves the captured session. Verify no overlapping AppleScript reads after cancellation.

- Verify cancellation during initial/preflight/postflight reads for Arrange, Undo and Recovery; ensure state is unchanged before journal publication, and pending recovery is retained after publication. Check CLI acceptance exit status and Automation permissions. Measure the remaining synchronous write-script interval separately.

- During a slow read choose Cancel Finder Operation; verify the menu shows waiting until the read exits, competing commands remain disabled, and no new write begins. Cancel after journal publication and during postflight; recovery/archive must become available only after the operation drains. Confirm Russian labels and VoiceOver behavior.

- Run the new deterministic async group-only transaction regression before real Finder coordinate tests. It must not issue an actual coordinate write; verify early cancellation leaves no journal and postflight cancellation leaves one for recovery. Then validate analogous cases with real coordinate writes.

- Restart Finder between initial and execution preflight or during final verification; pre-publication restart must not publish a journal, post-publication restart retains recovery. Test competing executor calls, stale menu commands, and Quit during a read (first cancels; after drain, Quit works). Verify injected access refuses all coordinate writes.

- Compare in-app per-display native-window evidence with the probe on actual hardware and manual System Settings changes. Verify candidate categories are not mistaken for actual visible state. Execute synthetic journal tests before considering any native adapter. No native settings writer has been enabled.

- Exercise build/install success, interruption and an unexpected output directory or symlink on an approved macOS runner. Check rollback paths are retained on ambiguous publication. Verify icon/ZIP publication, instance lock permissions and duplicate instance refusal. No packaging script has run during the source freeze.

- During a zone move/resize trigger same-topology refresh; verify it does not cancel the gesture. Change monitor topology mid-drag and verify cancellation. Refresh a collapsed zone between clicks and a locked drop strip during a drag. Confirm a queued drop is discarded on session/Space change even if the topology and zone values return to their prior state.

- Exercise large Finder selections, slow preflight and slow verification. Confirm the shared elapsed budget refuses subsequent work and preserves the journal after any possible write. Check that temporary unavailable/unverified Finder objects do not archive Undo; a confirmed moved icon can still invalidate Undo. Verify AppleScript syntax on the supported SDK before enabling native operations.

- Change the catalog independently during profile removal; both profiles must survive. Switch monitors during a Finder read and verify automatic profile restoration occurs only after idle. Check registration conflict for a new shortcut with a previously active one. Verify no coordinate writes occur while unrelated modal settings/diagnostics are open.

- Verify oriented JPEG, PNG and single/multi-frame HEIC/TIFF sources, and compare blur on Retina/non-Retina and downsampled screens. Multi-frame sources must refuse the static Quick Hide cover unless the explicitly chosen solid fallback is used. Measure source decoding and CoreImage memory on large images; no runtime claim yet.

- Verify the Cancel Finder Operation menu appears during native drag and auto-rule reads without cancelling the initiating read. Check rapid gesture completion, permission loss and topology changes while a read drains. Replace a same-name Desktop item during native group preparation and verify saved membership is not changed.

- Save groups on two non-overlapping zones, collapse one, then restore: only the expanded group may move, collapsed icons remain obstacles, and both saved memberships remain. A collapsed member obstructing the expanded target must still block the operation. Empty restore/arrange must preserve existing Undo.

- Revoke Accessibility, then open the menu or reactivate the session: tracking must stop and a gesture-owned cover must restore without prompting. Verify AX fallback with ordinary Finder windows, menu overlays and icon hits. Use VoiceOver to restore Quick Hide and switch keyboard shortcuts rapidly; stale key releases must not toggle the new registration.

- Run the exact-predecessor fixture: interrupt a group-only transaction after journal creation, simulate absent active Undo, and verify recovery restores the original serialized bytes. Reformat an active predecessor independently and verify recovery refuses it. Confirm legacy journal compatibility and oversized-journal refusal.

- Trigger automatic rules, then create/replace an entry before the async read completes; the old authorization must be rejected. Restart the watcher and retarget a synthetic Desktop symlink; old stamps must be invalid. Check that normal Finder metadata writes do not trigger rearrangement. Tests remain unexecuted.

- Verify legacy login bootstrap/bootout with a staged app and no active SMAppService registration. During a slow operation the menu should stay responsive and show Updating; another toggle is ignored. Verify failed bootstrap retains diagnostic plist, and external plist edits are not removed. Check explicit Quit and normal logout independently.

- Verify first-arrangement recovery after Undo publication but before journal retirement; only the originally prepared Undo bytes are accepted. A same-content reformat must be rejected, including when there was no prior Undo. Check older journals without a commit digest remain readable.

- Enable both native drag tracking and locked drop strips. Drop into a strip before the native baseline scan returns: the strip should accept, the native scan must drain without saving membership, then exactly one explicit preview should appear. Cancel or switch Space while the scan drains: no preview or write should follow. Other transactions and resize sessions must refuse drops. Test fast and slow Finder delivery.

### Sort/Stacks independent evidence (new acceptance gate)
- On each supported macOS version compare the application's `Finder sort/Stacks preference evidence` diagnostic with the visible Desktop View menu. Test Sort By None + Stacks off (compatible), every Sort By option including Date Added, and every Stacks grouping (must not permit coordinate writes). Also test absent/malformed/cached preference values, rapid changes during preview/commit, and a fresh user account. The independent evidence uses an undocumented read-only preference schema and can be unavailable or stale; if it does not reflect the live setting, revise the guard before declaring native coordinate organization ready. Never modify preferences to force acceptance. No native test has been executed.

### Native drag bulk read acceptance
- Verify the grouped selection query's actual return shape and exact name/URL order on empty, ordinary and virtual/mounted-volume Desktops, with multiple selected files and folders, hidden extensions, mixed Unicode names and iCloud entries. Compare to the existing per-item scan. Measure drag baseline capture and completion latency at 10/100/256 items, and verify unsupported responses use only the bounded read-only fallback; timeout, permission, and changed-content failures must not retry. Fast gestures with no completed baseline must still leave saved groups unchanged. Do not treat the external grouped-query experiment as validation of our script.

### Capture and resize geometry acceptance
- With Stacks/sorting enabled, group capture and resize capture must refuse rather than preserve stale coordinates. Change the Desktop selection/positions during the confirmation dialog; resize must rescan and refuse stale membership. Collapse a populated group, move another icon outside, and save expanded groups; verify concealed assignments remain unchanged and only explicitly observed expanded memberships update. Test virtual icons in collapsed panels. Source regressions remain unexecuted.

- Verify both native drag scan variants independently: completion must not depend on Finder retaining the selected items, must reject changed/ambiguous results, and must leave tracking enabled after a transient timeout while discarding that gesture. Permission denial/malformed responses must not be silently retried. Measure actual end-to-end delay; the cooperative budget is not a hard deadline for in-flight AppleEvents.

### Retired-window and display presentation acceptance
- Disconnect/reconnect/rearrange displays during wallpaper preparation, edit drag, menu/rename modal, and a pending explicit drop. Confirm stale windows/canvases do not move a zone on another display or accept a file drop. Test retained accessibility references to removed collapsed views after recreating a matching zone. On topology mismatch, no layout migration or Finder organization should be authorized until the current presentation is rebuilt. Confirm stale and multi-button collapsed-title gestures cannot expand a zone. These are native acceptance cases, not executed results.

### Conditional native transition acceptance
- Validate the new transition session using synthetic regression sources first, then establish a reliable independent per-display visibility observer before connecting any preference writer. Do not promote window-layer candidates to verified visibility. Verify bounded hide/restore propagation, partial hide, reveal, Finder restart, topology and journal changes, timeout and explicit recovery of absent/false originals. No native adapter or preference mutation is enabled yet.

### Acceptance command context
- After explicit validation approval, verify arrange/undo acceptance commands refuse legacy-unmigrated layouts, external layout edits (including same-content rewrites), changed display geometry and disabled Finder integration. Read-only scan/plan must not write the layout. Reports remain at the documented path but use private regular-file replacement; a symlink or independent edit must not be overwritten. These are acceptance scenarios, not executed results.

### Graceful termination acceptance
- Verify menu Quit, Cmd-Q/system Quit and logout/shutdown requests during an active Finder read, login service mutation, modal confirmation and unsaved-layout failure. An active operation must not be reported finished merely because quit was requested; after the read drains, a new normal quit may proceed. Choosing Quit Without Saving must not retry a write during termination. Force quit and power loss remain journal-recovery cases. No execution yet.

### Stable file identity acceptance
- Verify ordinary files, folders and Finder-created aliases remain identifiable, while symbolic links, regular files with multiple hard links (including an alias outside Desktop), replacement and link-count changes fail closed. Existing saved membership for an unavailable identity must remain recoverable rather than being assigned to a different item. Native acceptance remains unexecuted.

- During a native drag or manual group capture, change Finder view settings or restart Finder during identity enumeration; final publication must refuse stale evidence. Confirm changed file kind/URL and selection mismatch discard the gesture. These scenarios remain unexecuted.

- With synthetic native-hide journals in the authorized validation environment, verify the review menu remains visible for malformed or conflicting journals, prevents Quick Hide and coordinate operations while unresolved, and archives only after user visibility confirmation and exact original preference/byte checks. A preference change during the confirmation must retain the journal. No native system-setting writes should occur.

- Verify coordinate Apply cannot start from a metrics-less diagnostic preview and that recovery retains a journal when any affected object's URL or kind becomes unverifiable, including already-restored items. Test cancellation at the final group publication guard; prior group bytes must remain intact. Added test sources, not executed.

### Additional static-review regressions (not executed)

- Open the manual native-hide journal confirmation with original preferences restored; disconnect/reconnect a display, switch Spaces, sleep/wake, or restart Finder before confirming. The journal must be retained, even if the topology and preferences return to their initial values. Repeat uninterrupted and confirm actual icon visibility on every display before archiving.
- With explicit permission for CLI coordinate writes and disposable fixture icons, change Space/session or restart Finder during the read phase of arrange/undo; the operation must refuse stale authorization. If a change occurs after a coordinate write, retain recovery evidence. Send normal AppKit Quit during an active CLI command: invalidate authorization and allow the command to drain and produce its own exit status. Never interpret this as the ability to interrupt a running AppleEvent.
- Simulate reset backup/publish failure using disposable layout storage: the previous layout remains, and the reset failure is surfaced, not cleared by an immediate redundant save. Successful reset persists before returning.
- On affected macOS/XProtect versions, check cold first-use Finder reads for hangs and verify that the main queue remains responsive. Apple DTS confirms serialized secondary-thread NSAppleScript use is supported since 10.6 ([2024 discussion](https://developer.apple.com/forums/thread/759287)); a [2026 XProtect issue](https://developer.apple.com/forums/thread/810258) can involve first-use initialization on the main queue. A main-thread warm-up is only a suggested workaround, not a platform requirement. Do not remove the background read gate or add an unconditional synchronous startup script without native evidence.

- Verify directory-event dispatch followed by a manual command, mode/Space transition, or explicit cancellation before the scheduled Task starts: the old authorization stamp must fail even when the directory and zone geometry remain identical. Newly observed independent entry changes may schedule new work. Source fixture only; not executed.

- Resize matrix CLI: original layout must plan every captured member; missing/unverified/changed icon metrics and a blocked original must exit nonzero. Resized variants may report safe zero-write blocks, never partial plans.
- While an organization transaction is active or recovery is pending, invoke Add Zone / Add Zone on Display through an already-open menu: no mutation or cancellation of the active transaction.

- Optimized Release entrypoint: after launch, verify the status item, overlay, hotkey, lifecycle notifications, and the single-instance lock remain owned throughout the event loop. Confirm a second invocation cannot initialize another menu or replace the lock. This is a manual native validation item, not an executed test.

- Enable automatic organization, then start an explicit Arrange/Undo/recovery. While its read or transaction is pending, disable the automatic watcher. Its stamp is revoked, but the explicit operation must not receive cancellation solely because the watcher was disabled. Repeat during an actual automatic operation: cancellation must become pending until the read drains, and any published recovery journal must be preserved. Not executed.

- During a live Finder read/transaction invoke global Quick Hide, stale Hide Panels, Multi-display Finder, layout/profile/import/export/settings commands and a previously queued login toggle. Rejected actions must not open a modal, cancel the explicit transaction or mutate layout/settings. Check menu availability returns when the operation drains and explicit Cancel/Restore remain available where appropriate.
- Resize Reflow: replace a captured Finder object with the same name but different URL/type, create a case-folded alias, and replace a real captured file with a different inode between matrix scans. The session/matrix must reject rather than report a successful baseline. Actual identities are checked before/after, not atomically with Finder. Source assertions only; unexecuted.

- Exercise per-item Finder fallback with a failed name-extension property. Unknown extension must be a reported incomplete scan, never an eligible <none> rule. Confirm ordinary folders and extensionless files remain supported; if a Finder version cannot supply required metadata for visible objects, report the limitation and retain read-only evidence rather than write coordinates.
- Interrupt a Resize Reflow after Lock Layout (without publishing a journal). Once idle and context is valid, the existing menu must offer Reflow Icons directly without requiring another edit-mode transition. Verify refusal while busy, and cancellation/recovery remains possible.
- Test first Finder scan in a freshly launched process (including cold XProtect state), Automation prompt, denial, and repeated scans on supported macOS versions. Current async continuation leaves the main thread free; Apple DTS has documented a first-use XProtect/main-thread interaction on some 2026 releases. No workaround or runtime result assumed.

- Queue a directory change immediately before opening a reset/profile/import/export dialog, then cancel the dialog. A previously captured watcher stamp must not authorize work afterward. Repeat a native-drag/automatic-organization enable confirmation across a transient Space/session/display change; stale consent must not activate the monitor. Folder metadata must match whether the Finder scan uses bulk or per-item fallback.

- During a slow legacy login-item change, attempt Finder Arrange, a native drag, a queued strip drop, automatic rules, profile restore and zone editing; the new operation must be refused until the service update drains, with the UI remaining responsive. Verify a failure does not present an error dialog inside another active operation and an eligible deferred topology restore is reconsidered on idle.
- Invoke stale Archive/Recover actions with no journal during a queued explicit drop; the accepted drop must survive. Switch Space/session/display during Finder integration opt-in or cancel-reflow confirmation, then return to the original topology; the stale consent must not change the setting or discard the captured session. No execution.

- Across reset, import/export picker, profile save/restore/removal, general settings, delayed diagnostics and zone rename/transfer/settings/collapse dialogs, temporarily change Space/display/session and return. The old confirmation must not authorize work; a new action is required. Verify cancelled editor gestures cannot resume afterward. Check a failed Quick Hide or hotkey registration cannot replay previously dispatched automatic work.
- For a legacy Undo record lacking stored icon metrics, change Finder view options between the first read and second preflight. Reject before publishing a journal, preserve exact prior Undo/group bytes. Capture a populated zone containing a virtual desktop item: refuse Resize Reflow before entering edit mode. Source regressions only, unexecuted.

- Arrange/explicit drop/saved-group restore with a Finder-reported source anchor outside connected displays must refuse before publishing a new journal. A legacy recovery toward a valid recorded destination must not be rejected solely because its current source anchor is outside the displays. No runtime test performed.

- General Settings: request a conflicting shortcut and an unavailable Accessibility gesture while also changing language/appearance-related options. Verify committed selections and failed registration are reported consistently, no remaining settings write occurs after a warning modal, and stale warnings do not reopen after lifecycle invalidation. Verify guarded menu actions become disabled during login/Finder work and recover when idle; stopping an enabled watcher remains available.

- Enable automatic organization, start a separate manual Arrange/Undo/Recovery or native group publication, then invalidate the watched folder. The watcher stops and reports its own failure without cancelling the unrelated operation. Repeat with automatic organization itself active; its authorization must be revoked. With Finder integration unavailable at build time, change topology during login-item update and verify eligible automatic profile restoration is reconsidered on idle.
- During a Resize Reflow preview, switch Space/session or display configuration and then choose Continue Editing. During a failure alert, do the same before dismissal. The captured session remains available, but stale dialogs must not reactivate editing.
- In Edit Layout, start dragging/resizing a zone during a slow login-item update or pending Finder operation; release after the operation drains. Refused gestures must not resume or issue a stale save. Verify ordinary gestures still update and persist geometry when admitted.

- With automatic profiles enabled, change display topology while General Settings, a file picker, profile dialog, diagnostic result, or another manual modal is open. Dismiss it after the delayed overlay refresh; the eligible current profile must be reconsidered once the conflicting context ends. Verify Quick Hide restoration and login-item failure dialog dismissal also reconsider, and no restore runs while editing, hidden, draining Finder work or retaining recovery. No polling or tests executed.

- While a topology-triggered automatic restore is deferred, explicitly restore a different profile for that same topology, import a layout, or reset the layout. After success, the chosen layout must remain, with no deferred automatic overwrite. Cancelled/failed changes must not suppress a still-eligible automatic restore; a subsequent new topology change must still trigger the enabled automatic policy.

- Interrupt an arrangement with originally overlapping members after one has moved and another remains at its original endpoint. Recovery must verify every recorded member but write only the unrestored member. Original overlap among recorded members is allowed; an unrelated icon obstructing an actual recovery destination still blocks recovery. An unchanged member alone must not trigger a coordinate write. New arrangements whose source is already blocked by unrelated icons refuse rather than creating immediately unusable Undo. Exercise same-name replacement between accepting a drop and the first async preview; no confirmation or write for the replacement. No runtime tests executed.

- Verify the source-overlap refusal appears in the preview, not merely after confirming Apply. The user may need to reposition a nearby unrelated icon before arranging. Source regression is unexecuted.

- Native drag provenance: drag an item whose AX title is exact, then repeat with hidden extensions, a Finder display name that differs from its filesystem name, and a rename between capture and completion. A supplied title that does not resolve to a current item must not be discarded in favor of geometry-only matching or authorize group publication. An exact matching title and valid footprint remain eligible. If Finder exposes shortened names, report conservative automatic-tracking refusal rather than guessing; verify explicit strip drop remains usable. Three source assertions are unexecuted.

- Legacy LaunchAgent recovery: in an isolated test account, simulate failed bootstrap leaving the exact owned plist, and interruption immediately after successful bootout. Reopen Desktop Zones and disable Launch at Login. Only successful bootout or a missing-service status corroborated by a successful GUI-domain query and the exact missing-service response may permit removal of the unchanged owned plist. Verify a missing GUI domain, arbitrary I/O/permission error, signal termination, still-loaded job, external plist modification, or unexpected status leaves the plist untouched. Confirm absence after removal and retry after an interrupted operation. Numeric launchctl statuses are empirical and require macOS validation; do not treat all nonzero statuses as success. No commands executed during source phase.

## Reported Quick Hide gesture regression
- [ ] With the gesture enabled and Accessibility granted, double-click an empty visible Desktop area from locked mode. Confirm hide, double-click restore, then hide again. Repeat quick clicks and slow clicks within the system interval, outside zones and within click-through panels. If rejected, capture Diagnostics' last second press/release fields and run Test Desktop Hit over the same empty location. Do not collect file names or coordinates. Confirm ordinary Finder windows, icons, modified/multi-button clicks, drag, triple click and other applications do not trigger hide. Rebuild and run self-tests before testing the corrected source.
- [ ] Confirm whether the reported immovable zone was in Edit Layout mode; verify drag and resize, then Lock Layout, before diagnosing a separate interaction defect.

## Post-CI build 25 — profile drain and state-boundary checks (pending native execution)

- On a real Mac with automatic layout profiles enabled, change display topology and invalidate the in-flight profile read by opening and closing an admitted manual command. Let the original reader drain with the same display topology. Verify the still-pending profile is reconsidered when the context is idle, but an explicitly completed layout reset/import/restore takes precedence. Repeat with no matching profile, disabled automatic profiles and unchanged authorization; no retry loop or stale publication is allowed.
- Populate a disposable test directory with 4,096 entries; enable the watcher and record main-thread latency with Instruments and the `Desktop Zones slow state boundary` logs. Replace an entry and verify stale authorization is refused; repeat with 4,097 entries and verify the watcher refuses the unsupported budget. Repeat with deliberately slow test storage, without touching live Desktop files. Report actual latency samples and remaining synchronous exact-file comparisons; do not treat a successful build or fixture as a latency measurement.
- Check group capture/restore, rules, explicit drops, automatic organization and native drag baseline capture after the new asynchronous membership read. Change the layout or authorization during the suspension; verify no stale mutation is accepted. Verify independent membership edits remain protected and recovery evidence is retained.

## Build 26 — backup identity and cancelled watcher restart

- Routine backup rotation now checks the selected slot's file version and single-link ownership immediately before replacement or archive; after a move, verify the same inode and preserved metadata. Cleanup of a displaced copy requires both unchanged identity and exact bytes. Independent replacement with identical bytes is not sufficient authorization. Existing filesystem checks do not constitute an OS-level CAS against an unrelated process.
- Routine backups use eight slots per category. Invalid, foreign, historical, abandoned and unresolved evidence is not automatically deleted. An owner can archive the entire state folder while the app is closed and review routine slots separately from recovery evidence; no blanket cleanup is supported. Preserve originals before any manual reconciliation.
- Idempotent watcher restart now checks authorization generation and task cancellation after its asynchronous read. An already-running valid watcher remains active when the restart alone is cancelled.
- Added Swift regression sources for hard links, same-byte replacement during validation, and cancelled restart. These have not been executed on macOS. No CI or release was started in this pass.

## Build 27 — A01–A11 native acceptance

- Exercise same-byte independent replacement after publication and across launchctl awaits, hard links and a replacement directory; preserve unknown objects. Verify exact group endpoints, archive source absence, prior Undo and recovery after refused publication. Collect actual synchronous I/O timing.
- On macOS exercise installer success, final signature failure, interrupted pre/post move (INT/TERM), fresh install failure and independently replaced destination. Verify the prior bundle identity/signature or clear manual recovery instructions. The Darwin exclusive rename test is part of final CI; offline fixtures inject deterministic private-directory moves only.
- Exercise rapid queued first/second clicks on collapsed zones, modifiers and drag; verify no premature expansion. Confirm seven localized dynamic dialogs in English/Russian, including counts 0, 1, 2, 5 and 4096.
- Validate 512 zones, 256 rules per zone and 4096 items with unmatched rules, collisions and saved assignments. Compare actual planning latency and bounded conflict output; never apply partial conflicting plans.
- Exercise delayed helper exit after timeout without a subsequent call, concurrent next run, stale directory and denied permit. Verify the child drains before clearing its lease; measure descriptors, temporary directories and recovery retention.
- Inject errors in revoked/canceled and current idempotent restart. Stale failure must preserve the valid watcher; current failure must invalidate it. Verify repeated stop/start and retarget detection.
- Exercise overlapping zones, mixed Retina displays, edit/lock transitions and hotplug. The 128-million-pixel/256-window estimate must refuse excessive locked presentation, retain editing, warn and block hidden zone organization. Measure RSS/WindowServer/IOSurface; the estimate is not a hard memory cap or proof of leak absence.

## Build 28 — control-audit native acceptance (pending)

- A02: dispatch an already verified exact main SHA with both unexpired artifacts; only admission should run, recording the original run ID. Confirm failure/expiry/other SHA and PR evidence cannot skip the matrix. Never dispatch solely for this check before the initial build is complete.
- A11: switch between mixed-scale display topologies, collapse/expand, add/delete/transfer and resize zones, and exceed editor and locked budgets. Verify obsolete windows close before replacements, layout data stays intact, and drops remain bounded. Measure WindowServer and process RSS; estimates do not guarantee compositor memory reclamation.
- A12: in an isolated output directory force signature verification failure after publication, interrupt during exclusive move, and replace the destination with an unrelated bundle. Verify rollback restores the old inode only when safe; retain uncertain stage and previous bundle for inspection.
- A13–A15: replace archive/LaunchAgent/export endpoints with byte-identical independent objects and change link count; verify rejection, preservation of evidence and no further legacy registration after uncertain outcome. Exercise absent export target appearing after confirmation.
- A16–A18: use isolated disposable macOS fixture and APFS storage, verify fsync/F_FULLFSYNC and directory errors fail closed, simulate failed synchronization and partial coordinate writes, restart Finder and replace a later same-name object between writes. Confirm journal remains until verified recovery and exact endpoints are flushed. Run compile-only AppleScript fixtures and real Finder tests with deliberate permission, view and topology changes. Record latency and throughput under the 15-second worker deadline; no guarantee of system-level CAS or hardware power-loss survival.

## Build 29 — follow-up acceptance (pending)

- Run the new same-byte journal replacement and Codable transport fixtures, including recovery flush replacement, before trusting Finder write authorization. On real macOS, observe refusal, active journal retention and unchanged coordinates when feasible in an isolated test account.
- Verify bootout failure/identity change blocks subsequent legacy mutations until restart and preserves the independently replaced plist. Use a disposable account, not the owner's login settings.
- Verify post-item identity replacement stops the remaining batch. The strengthened retirement self-test must reach the unique injected post-archive failure, prove both writes and the exact committed Undo digest, preserve exact archive bytes, and recover the original coordinates and prior Undo/journal state. Exercise actual APFS and directory flush faults separately from the injected fixtures.
- Re-run all Build 28 gates against the exact Build 29 revision; historical success does not count.

## Build 30 — profile identity acceptance (pending)

- Run profile same-byte replacement fixtures for stale no-op save, removal and final publication after staging. Verify independent catalog identity and bytes remain intact. Re-run all Build 29 gates at the exact Build 30 SHA.

## Build 31 — watcher and presentation acceptance (pending)

- Run watcher restart mutation/alias-retargeting and cover-surface budget fixtures. Repeatedly hide/restore and change display topology and zone/drop configuration; confirm retired windows close, rejected preparation leaves no cover and measure WindowServer/RSS. Re-run prior gates at the exact Build 31 SHA.

## Build 32 — layout identity acceptance (pending)

- Run the same-byte layout replacement fixtures for flush, background publication, reset and read-only Finder admission. Verify stale queued export cannot show overwrite consent after lifecycle invalidation. Re-run prior gates at the exact Build 32 SHA.

## Build 33 — transaction identity acceptance (pending)

- Run same-byte group replacement/removal, Undo substitution and committed group substitution during synchronization fixtures. Confirm active journal is retained on mismatch. Re-run prior gates at the exact Build 33 SHA.

## Build 34 — confirmation identity acceptance (pending)

- Run standalone group replacement/no-op, wrong-store absence and stale Undo/recovery/archive confirmation fixtures. Confirm group-aware recovery and Undo modal behavior and measure state I/O latency. Re-run prior gates at the exact Build 34 SHA.

## Build 35 — initial watcher acceptance (pending)

- Run initial revision/alias/root substitution, cancellation, revocation and failure fixtures and prior repeated-start/cancel regressions. Confirm failed initial admission leaves no active watcher or stamp and explicit restart authorizes the current directory. Re-run prior gates at the exact Build 35 SHA.

## Build 36 — Native Hide journal acceptance (pending)

- Run stale and late same-byte journal substitution, synthetic-record refusal and fresh-confirmation retirement regressions. Confirm no system preference write is enabled. Re-run prior gates at the exact Build 36 SHA.

- Run layout import same-byte source substitution before/after staging and verify fresh confirmation of a hard-linked readable source succeeds; destination must remain unchanged on refusal.

- Build 37 hosted verification passed on both architectures (run 48917735493). Build 38 adds late same-byte journal substitution regressions; Build 39 additionally binds bundle validation identity; Build 40 adds protected export destinations and late watcher observation regressions; Build 41 adds identity batch continuity and post-staging group geometry regressions; Build 42 adds strict acceptance CLI/report and mandatory fixture checks; Build 43 preserves the known-command blocked report on Finder-disabled builds (exit 2, no stale success evidence); Build 44 fixes the confirmed Build 43 compiler diagnostic; the corrected SHA passed both architectures (CI 48926171265); observe the later workflow update during the next normally necessary CI, not a duplicate build solely for promotion. Exercise manual archive/recovery, directory watching, group capture/native drag and installation on a real Mac separately.
