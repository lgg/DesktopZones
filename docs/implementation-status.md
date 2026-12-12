# Code-first implementation status

> Historical source-development log; each pass describes its state at the time. For the actual current implementation and audit acceptance counters, see [current status](current-status.md) and [static audit ledger](static-audit-log.md). None of these entries claims native acceptance.

## First source pass — not built or tested
- Per-display zone assignment using Core Graphics display UUIDs; migration from legacy unassigned zones.
- Per-display editor windows and cached wallpaper snapshots; zones for disconnected displays remain stored.
- Menu action to hide/show zone panels (Finder icons are **not** hidden yet).
- Guard Finder organization writes to single-display sessions until coordinate mapping is validated.
- Optional zone name storage and rename model method; title UI not implemented yet.

## Remaining
- True Quick Hide: safe desktop-only double-click detection and Finder icon visibility mechanism; no undocumented persistent preference change without recovery.
- Real-world multi-display validation, cross-display drag, multi-display Finder coordinate mapping, stable membership and profiles.
- Remaining roadmap items, tests, static audit. Native build, test execution and CI are explicitly frozen.
- Historical source-only checkpoint: no release was published at that time. Follow the current release policy in AGENTS.md; retain upstream attribution without inventing licensing claims.

All changes are uncompiled and unverified on macOS. No CI or runners were invoked.

## Second source pass — not built or tested
- Experimental Quick Hide: transient desktop-level wallpaper covers, never changes Finder preferences or files. Static image wallpaper only (not a privacy/security feature). Menu restore and double-click restore on cover; opt-in Accessibility monitor uses strict Finder desktop hit testing. Unknown AX layouts fail closed; actual macOS accessibility tree and window stacking still need verification.
- Zone naming UI and persistence.
- Test source for gesture policy, display assignment, disconnect/reconnect and name storage; not executed.
- All native behavior remains unverified. Multi-display Finder arrangement, permanent membership, drag/drop, profiles, and recovery/polish remain pending.

## Third source pass — not built or tested
- Explicit display selection for new zones and context-menu transfer between connected displays.
- Portable JSON layout export/import, full pre-import backup, validation and atomic replacement; user can maintain named snapshots as files. Automatic per-topology profile switching remains pending.
- Reset confirmation protects disconnected-display layouts; failed corruption backup now blocks writes to preserve original data.
- Quick Hide cover cannot become key; ambiguous accessibility groups are rejected.
- Expanded unexecuted self-tests for display transfer and layout import/export.

## Fourth source pass — not built or tested
- Persistent membership capture and restore using volume/inode/creation-date identity for resolvable files in the user's Desktop folder. Explicit actions only, never moves files, unknown/overlapping/occupied targets fail closed. Missing members remain recorded, and re-capture updates membership after manual changes.
- Saved groups UI and preview/confirmation; single-display Finder guard remains in effect.
- Guard malformed/duplicate entries in resize reflow instead of triggering Dictionary precondition.
- Added source tests for rename and replacement-file identity behavior.
- Automatic background sorting, cross-display Finder mapping, native drag-to-group, real Quick Hide validation, full preferences/polish and final audit still pending.

## Fifth source pass — static hardening only
- File identity uses persistent filesystem volume UUID instead of transient device number; missing volume identity fails closed.
- Revalidate saved-group preview after confirmation; block stale or changed inputs. Retain the previous undo snapshot before replacing it and reject partial Finder scans during undo.
- Restore temporary Quick Hide covers before relevant editing and Finder commands.
- No macOS build or test run performed; native behavior and SDK compatibility remain unverified. Older upstream builds ignore new optional layout fields: do not run the old build against this fork's layout without a backup.

## Sixth source pass — not built or tested
- Per-zone transparency override, extension rules and exact-name exclusions stored in the backward-compatible layout document.
- Zone settings UI from the edit-mode context menu; per-zone transparency applied to native and wallpaper glass rendering.
- Added persistence assertions; rule execution is implemented separately.

## Seventh source pass — not built or tested
- Rule planner for extension/folder/extensionless matching with global exact-name exclusions, deterministic first match, existing membership preservation and overlap/clearance/capacity checks. Unknown or excluded files are not moved.
- Explicit Apply Organization Rules menu action with preview, revalidation, and existing coordinate-only executor/undo. Background automation remains pending.
- Added source-only tests for matching, exclusions and ineligible files.

## Eighth source pass — not built or tested
- Session-only opt-in automatic organization using a debounced directory event watcher; no polling and no startup scan. Disabled on errors, paused during editing, modal dialogs, Quick Hide, sleep and multiple displays. Events during pause are deliberately dropped; manual Apply remains available.
- Recheck current zone geometry and display eligibility before applying arrangement plans or saving memberships. Prevent reentrant manual organization operations.
- Native permission and Finder integration remain unverified. Automatic mode can rearrange existing target-zone icons as stated in its opt-in prompt.

## Ninth source pass — not built or tested
- Native file-URL drag destination in Edit Layout: only existing direct Desktop items, copy drag operation (never actual copy/move), explicit preview and confirmation after drag; recheck identity, layout and Finder scan. External files rejected. Saved memberships still refreshed explicitly.
- Added source tests for explicit assignment and missing items. Locked-mode zones remain click-through; drag from another zone uses Finder window/file selection in edit mode, not a custom icon surface.

## Tenth source pass — not built or tested
- Named topology-specific profiles with save, restore, remove and optional default per exact display UUID/geometry/scale configuration. Disconnected-display zones preserved, atomic replacement with pre-restore backup.
- Optional session-only automatic profile restore on topology change; skip unsafe lifecycle/modal/editing states, stop on error. No implicit profile save or startup restore.
- Added source-only profile persistence and disconnected-zone preservation checks.

## Eleventh source pass — not built or tested
- Finder coordinate mapping from AppKit screen-local top-left to primary-screen top-left, including negative display coordinates and clipping to display bounds. Session-only opt-in experimental multi-display writes; no background sorting on multiple displays. Actual Finder coordinate convention must be verified on a real Mac.
- Validate observed coordinates and topology before arrangement; undo snapshots record topology and refuse incompatible display configurations. Legacy undo allowed only on one display.
- Added source-only coordinate tests. The release acceptance gate still requires native validation.

## Twelfth source pass — not built or tested
- Optional registered global Control–Option–H shortcut (Carbon hotkey, no keyboard monitoring), menu fallback and conflict handling; session-only.
- Quick Hide covers bounded by total pixel budget, support single-frame static HEIC/HEIF, no persistent Finder changes. Dynamic wallpaper remains unsupported; no security/privacy guarantee.
- Skip expensive locked wallpaper crops during edit/hidden/session-inactive states; disable Core Image intermediate caching and bound wallpaper allocation dimensions. Native memory/latency still unmeasured.

## Thirteenth source pass — static hardening only
- New coordinate transactions bind Undo to stable file identities and verify the returned result; legacy name-only undo is intentionally blocked. Original files are never moved. Finder name lookup remains non-atomic with filesystem identity verification; real-world race/rollback cases need native validation.
- Regular arrangement rechecks the full preview after confirmation. Planner rejects malformed/duplicate entries and unreasonable geometry instead of risking arithmetic/index errors.
- README distinguishes the upstream release from the uncompiled fork.

## Fourteenth source pass — not built or tested
- Individual zone collapse preference (Edit Layout context menu), persisted across restarts. In Locked Layout, non-overlapping fully on-screen zones with static wallpaper receive a temporary opaque wallpaper cover and title bar; double-click title or accessibility action to expand. Unavailable cover falls back to expanded zone. This is visual masking, not a native Finder icon-visibility operation; partially overlapping icon footprints and actual macOS stacking require validation.
- Collapse cover windows obey session visibility and global Quick Hide, and are destroyed when no longer applicable.

## Fifteenth source pass — not built or tested
- Separate atomic pending transaction journal before arrange/undo writes; verified Undo is published only after successful arrangement. Failed or interrupted transactions block further writes until explicit recovery. Recovery restores only positively identified icons at known endpoints, blocks occupied targets and incompatible display topology, archives resolved records. Existing valid Undo is retained until success.
- Added recovery menu and source tests for valid, already recovered, and user-moved icons. Recovery remains deliberately manual; Finder rollback is not an atomic filesystem transaction.

## Sixteenth source pass — not built or tested
- General Settings controls persistent shortcut choice/enabled state, gesture enablement and optional solid-cover fallback for dynamic/unreadable wallpapers. Default remains strict static wallpaper. Fallback temporarily changes appearance rather than reproducing the animated wallpaper; no Finder preference changes.
- Gesture triggers on mouse-up, supports explicit AXDesktop window subrole, reports revoked accessibility permission; configurable global shortcut presets. Cover snapshots downsample across displays to fit aggregate budget rather than simply refusing large screen configurations.
- Added source-only settings, gesture and pixel budget checks. Native Carbon/AX/cover behavior still needs SDK and hardware validation.

## Seventeenth source pass — not built or tested
- Shared conservative Finder AX desktop hit test; opt-in session-only native locked-mode drag observer, without intercepting clicks or moving icons. Confirmed desktop-icon drags rescan current spatial memberships and persist identifiable assignments; missing members retained and ambiguous/failed scans stop tracking. Requires Accessibility; currently single-display only. Actual Finder AX roles need native validation. This is native drag tracking, not a custom drag destination in locked mode.
- Added source tests for visible assignment removal and missing-member preservation.

## Eighteenth source pass — not built or tested
- Russian/English/system UI language preference, Russian translations for menu, zone/appearance/general settings and most static confirmation prompts; restart required for existing UI. Technical reports, some dynamic prompts and diagnostics remain English. Translation uses a source catalog (no external resources/build change).
- Added source-only translation and preference tests.

## Nineteenth source pass — static hardening only
- Shared bounded layout validation, finite geometry and appearance handling; preserve unknown future layout version byte-for-byte in read-only mode. Avoid redundant writes; backup before reset and legacy display migration, use new zone IDs on reset. Block unsafe imports and display edits; profile validation refuses conflicts with disconnected-display zone IDs instead of deleting them.
- Added source tests for future-version preservation and reset identity. Storage errors visible after reset; further UI error handling remains needed.

## Twentieth source pass — static lifecycle hardening
- Separate session, system-sleep and display-sleep blockers: waking one subsystem cannot show overlays while another remains inactive. Generation-based deferred refresh cancellation; coalesced screen changes and deferred profile matching on wake/lock.
- Detect changed wallpaper URL/modification date during lifecycle refresh; aggregate display snapshot scale bound rather than full-size cache on every monitor. Dynamic wallpaper updates still require native verification/manual refresh.
- Simplified throwing backup branch and Carbon integer conversions, source-only visibility state tests.

## Twenty-first source pass — static Finder transaction hardening
- Preflight every coordinate write against current full Finder snapshot, source positions, connected-display topology, unrelated icon occupancy and overlapping planned targets; recheck topology after execution. Pending transaction errors explicitly warn that partial changes may remain. Recovery retains previous Undo when available; explicit archive option unblocks impossible recovery without writing icon coordinates.
- Finder AppleScript refuses active Sort By/Snap to Grid before writes and attempts per-item conditional rollback. Stacks must still be disabled manually; no reliable public Stacks flag was established. Actual AppleScript compilation/behavior is unverified. Reference: Finder scripting dictionary and Apple Help (desktop icon alignment and Stacks).
- Reject malformed/duplicate scan results, avoid row sorting arithmetic/index crashes, disable unavailable write menu items. Added source-only collision and preflight assertions.

## Twenty-second source pass — not built or tested
- Conservative alternate desktop hit detection: if AXDesktop is missing, require a Finder-owned frontmost window at the exact public desktop-icon layer and a known layout/scroll area, with no ordinary-window ancestor. Never accept icon roles for Quick Hide. No screen pixels captured. Native layer/AX behavior remains unverified.
- Local diagnostics menu reports state, display sizes/origins, permissions and recovery status without file names, paths, or display UUIDs; optional timed desktop hit probe for hardware debugging. Source-only fallback policy checks added.

## Twenty-third source pass — static fixes and handoff docs
- Retain previous undo across recovery retry, avoid throwing conditional expression, preflight before backing up undo, allow cancelling resize session without a valid display topology, avoid default zone ID reuse on fresh/corrupt layout, single shortcut trigger on release, debounce generation checks and permission failure message.
- Added current status matrix, Russian guide and frozen native validation checklist. All runtime checks remain unexecuted. Upstream documentation in README explicitly separated from fork state.

## Twenty-fourth source pass — preview identity audit
- All Finder arrangement write calls require the stable file identities captured before confirmation (or immediately before an automatic operation). Resize Reflow retains identities across the entire edit session; same-name replacement and ambiguous hard-link identities are rejected. Membership capture checks identities after confirmation. State refresh runs on errors as well as success. Source assertions added; not executed.

## Twenty-fifth source pass — snapshot and zone conflict audit
- Complete snapshot invariant (count, distinct names and zone IDs, positions, failures) enforced by planner, capture, recovery and reflow. Reject overlapping target zones, impossible grids, incomplete resize scans and stale reflow previews. Native drag group synchronization preserves saved assignments for disconnected zones rather than treating all outside icons as unassigned. Added source regressions, not executed.

## Twenty-sixth source pass — CLI and test build parity
- Fixed outdated acceptance CLI apply call after identity API change. Acceptance commands require a single recognized command; writes require an extra explicit opt-in flag. Read-only layout initialization avoids migration, corruption backup and default-file writes for all acceptance commands. Self-test compiler now explicitly uses Swift 6, matching package language mode. Source assertions added; not executed.

## Twenty-seventh source pass — gesture and raster allocation audit
- Require two complete eligible desktop clicks, no drag, and nearby press/release positions; cover view handles mouse down/up explicitly. Added deterministic gesture state tests. Bounded source image dimensions, shared crop pixel budget, and per-zone edge mask budget; hidden/no-image glass views release mask and skip layout generation. Locked mode no longer renders invisible editor views. Actual memory and gesture behavior still requires macOS validation.

## Twenty-eighth source pass — test API parity and recovery safety
- Updated wallpaper self-test calls for shared crop budget, added budget exhaustion assertion, removed direct stderr access for Swift 6 concurrency. Reject control characters in Finder-write names. Removed automatic name-only AppleScript rollback: interrupted operations retain the journal and require explicit identity-checked recovery; errors no longer universally claim zero coordinate changes. All tests remain unexecuted.

## Twenty-ninth source pass — transaction and saved-group audit
- Verified no-op arrangement retains existing Undo and does not issue coordinate writes. Validate identity uniqueness, names, geometry and coordinate bounds in Undo/pending documents; check topology baseline across Undo and identities after scanning. Each actual AppleScript position write rechecks its source position, with pending journal retained on interruption. Explicit group capture validates and backs up prior membership instead of overwriting future/corrupt formats. Added source regressions; no build/test execution.

## Thirtieth source pass — external state and display geometry audit
- Detect external layout edits or deletion before save/import/profile restore; preserve external bytes and block automatic writes. Unreadable state is not treated as safely replaceable corrupt JSON. Protect membership, profile and transaction paths from layout import/export. Keep unassigned zones during profile merge; reject overlapping/mirrored Finder display coordinate spaces and incomplete display identities. Added source regressions; not executed.

## Thirty-first source pass — interaction and lifecycle audit
- Gate Finder writes by active session/topology; block conflicting manual operations while Resize Reflow is pending, allow explicit recovery without depending on editable zone geometry, and revalidate recovery/automation consent. Menu availability tracks busy and pending states. Quick Hide resets partial clicks on local app input and lifecycle restore, validates actual system double-click interval; AX traversal uses short timeouts and a fail-closed deadline. Source regressions added; not executed. Native AX responsiveness remains unmeasured.

## Thirty-second source pass — planner consistency audit
- Ambiguous icon membership in intersecting zones is reported instead of silently assigning the first match. Reflow permits deletion of empty captured zones and includes newly created zones in conflict checks. Shared icon footprint predicate now validates preview, write preflight and journal recovery; warnings clear all planned moves, including otherwise valid zones. Added collision and new-zone regression sources; not executed.

## Thirty-third source pass — overlay lifetime and audit status
- Release locked/collapsed presentation windows and retained crop images whenever panels are hidden, Quick Hide is active, editing begins or the session becomes inactive. Refuse ambiguous display identities and verify Quick Hide topology/source wallpaper did not change during capture. Bound the decoded CGImage as well as advertised metadata. Update current status and native checklist; no compilation/test execution or claim of audit completion.

## Thirty-fourth source pass — optional locked-mode drop targets
- Explicit optional small drop strips above eligible non-overlapping zones, with normal zone bodies remaining click-through. Strips are removed when panels hide/edit/session inactive, and are not placed over other zones. Default off; requires Finder integration. Only direct existing Desktop file URLs accepted with copy drag semantics; file identities captured synchronously before queuing modal preview, then verified with unchanged mode/topology and layout. Native Finder drag delivery and icon interference still require hardware acceptance. Added preference source assertions; no builds/tests/CI.

## Thirty-fifth source pass — deterministic drop placement and snapshot guards
- Pure drop-strip geometry rejects offscreen rectangles, intersecting zones and other strips, capped at 64; independent of previous window frames. Accessibility label added. Rule/drop planners require complete snapshots matching exact supplied zone geometry rather than silently accepting missing or stale zones. Added source regressions; not executed.

## Thirty-sixth source pass — strict Finder descriptor decoding and backup restore
- Verify AppleEvent list structure, integer coordinate/count descriptor types and boolean metadata rather than implicitly converting malformed values to zero/false. Import can read valid own layout backups while export still cannot overwrite managed state. Reject invalid viewport/display sizes. Added synthetic descriptor and backup restore assertions, not executed; native descriptor types remain an acceptance check.

## Thirty-seventh source pass — UI/persistence guards and handoff updates
- Invalid zone settings are explicitly rejected without overwriting prior values, with UI error reporting; reset flushes persistence before reporting. Write-capable acceptance CLI requires valid persisted layout, not synthetic fallback. Block reset/import/profile replacement during active or interrupted Finder coordinate work. Appearance sliders apply on release instead of repeated crop rendering. Updated current status, Russian guide and native acceptance checklist for optional locked-mode drop strips. Source tests remain unexecuted.

## Thirty-eighth source pass — full recovery verification
- Recovery now checks active Undo provenance before any writes and before finalizing, re-scans all affected icons after subset recovery (including previously unchanged endpoints), revalidates identities/topology, preserves the original undo document for interrupted Undo, and refuses replacement of an existing pending journal. Unexpected active Undo is left intact; explicit archive remains available. Added source regressions, not executed.

## Thirty-ninth source pass — Quick Hide interaction boundaries
- Reject long-held clicks and nonmonotonic event timestamps; reset gesture after right/other mouse presses and require cover release inside bounds. Block Quick Hide during queued drops, active Finder operations and inactive sessions. Distinct localizable failure reasons and sanitized diagnostics. Source-only gesture tests added; native double-click delivery and cover stacking remain unverified.

## Fortieth source pass — saved membership and profile state guards
- Compare original file bytes before replacing saved groups/profile catalog; preserve previous valid catalog bytes in backups, reject stale profile removal/restore and changed group documents after preview. Ignore membership-only reordering; preserve unavailable group assignments while allowing other available groups to be restored. Desktop URL discovery fails closed rather than force-unwrapping. Source assertions added; not executed. Byte comparison is best-effort, not an interprocess lock.

## Forty-first source pass — journal predecessor and native hiding decision
- Interrupted Undo must contain a matching predecessor, and active Undo must match that exact document when available. Archive incompatible prior Undo before new arrangement, verify active provenance before and after coordinate operations, report all verified recovered items. Added source assertions, not executed.
- Documented native Quick Hide alternatives and known limitations based on public Apple docs and independent QuietDesk experiments. No undocumented settings mutation added; live wallpaper preservation remains unresolved. Updated current status and acceptance checklist.

## Forty-second source pass — confirmation and membership preservation
- Explicit group capture now updates identifiable visible assignments while retaining unavailable/disconnected members, with exact saved-state bytes captured before confirmation and checked again at write. Pending recovery blocks ordinary mutation entry points, including completion of a resize session; read-only preview and recovery/archive remain available. Added source regression for stale group capture; not executed.

## Forty-third source pass — deferred background interaction safety
- Cancel queued directory and drag work on mode/visibility/desktop changes, drop acceptance, Finder relaunch and screen/Space transitions. Native drag observer cancels stale scans on new mouse interaction (including local app clicks and other mouse buttons), validates permission and no active mouse press at dispatch. Automatic organization skips active mouse presses, pending recovery and queued drops. Paused events are intentionally discarded rather than replayed after unrelated actions. Native delivery/timing remains unverified; no build/test execution.

## Forty-fourth source pass — bind recovery confirmation to exact records
- Capture the exact pending/Undo bytes before modal confirmation. Refuse recovery, archive or Undo when the underlying record changes; recheck journal before coordinate writes and before final archive. Added temporary-file source tests that reject stale confirmations before contacting Finder. No test execution. Byte comparisons reduce race windows but do not make unrelated external writers atomic.

## Forty-fifth source pass — acceptance exit status and Finder event boundaries
- Acceptance CLI reports actual process status (0 success, 1 failure, 2 blocked), rejects unidentified display geometry and topology changes; incomplete scan/unsafe plan return failure. Report writing errors fail the command. Finder scan/write paths check a running Finder PID and detect restart around AppleScript execution; five-second per-AppleEvent timeout, abort scan on timeout or denied Automation. This is not a total script deadline. Updated status, user guide and acceptance checklist. Source assertions only, no build/test/CI.
