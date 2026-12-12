# Current fork status — development preview

> **Current gate:** Build 37 passed both macOS 15 architectures in [CI 48917735493](https://github.com/lgg/DesktopZones/actions/runs/48917735493) at `77bf1be001741145b87e60922725d06c0ce04a01`: 16 Python tests on ARM64, Swift self-tests on both, line/function/region coverage 45.68% / 51.53% / 46.26%, ZIP/DMG/signature validation and two unexpired artifact sets at verification. Build 38 corrected Q15–Q17; Build 39 added bundle validation identity hardening; Build 40 protects external state endpoints and late directory observations; Build 41 binds identity batches and group publication geometry; Build 42 hardens CLI admission/report publication and removes silent test fixture exits. Build 43 corrects the unavailable acceptance CLI report regression. The requested static audit cycle remains closed. Build 43 CI [48925431474](https://github.com/lgg/DesktopZones/actions/runs/48925431474) passed 19 Python tests but failed Swift compilation on both architectures: escaping closure captures non-escaping readCurrent. Build 44 fixes the declaration without weakening actor isolation or geometry and identity checks. Build 44 passed [CI 48926171265](https://github.com/lgg/DesktopZones/actions/runs/48926171265) at `894984380e4be3a8e4bca0d296abb945365dfc13` on both macOS 15 architectures: 19 Python tests, Swift self-tests, line/function/region coverage 46.52% / 52.49% / 47.25%, no Swift compiler warnings in the job logs, ZIP/DMG/signature checks and both non-expired artifact sets. This verified application source predates the Node.js 24 workflow-only update (`8ed0c520164906cc4fc2f2ce24a29658256e1054`), which was not included in that macOS build run. The verified [v0.7.3 preview release](https://github.com/lgg/DesktopZones/releases/tag/v0.7.3) was published in [promotion run 48927763610](https://github.com/lgg/DesktopZones/actions/runs/48927763610) on 2026-12-12. Its immutable tag points to `894984380e4be3a8e4bca0d296abb945365dfc13` (Build 44). All six assets were validated and uploaded without a new macOS build. The Node.js 24 checkout ran successfully in promotion; the upgraded upload action will run during the next normally required build. Native acceptance is separate. See [Build 44 CI correction](code-quality-audit-build44.md), [Build 43 ledger](code-quality-audit-build43.md), [Build 42 ledger](code-quality-audit-build42.md), [Build 41 ledger](code-quality-audit-build41.md), [Build 40 ledger](code-quality-audit-build40.md), [Build 39 ledger](code-quality-audit-build39.md), [Build 38 ledger](code-quality-audit-build38.md) and [static audit history](static-audit-log.md).

## 2026-12-11 hosted CI follow-up

The owner authorized GitHub-hosted CI. The proposed workflow builds on standard macOS 15 arm64 and Intel runners, runs the existing full self-test, verifies the extracted signed ZIP and produces DMG and SHA-256 files. Both hosted builds passed in run 48789927124 attempt 5 and PR #2 was merged. At that historical checkpoint the owner authorized preview publication. The current workflow separates verification artifacts from promotion; the former extra distribution confirmation was superseded by the owner's explicit release-request policy on 2026-12-12. Real Finder/AX and multi-display validation remain required. The earlier freeze statements below describe historical checkpoints.

As of 2026-12-08, the owner authorized integrating `develop/macos-fences` into `main` as an unreleased development preview. The latest source is not fully validated. The audit entries below are historical checkpoints. Owner-provided terminal output confirms that at revision 12595a8904be499b51ffb2854299b351c106b6a2 on arm64 macOS 26.6.2 (25G83) / Swift 6.3.3 all six AppleScript compilation checks and the full self-test passed, the production build linked successfully in 24.66 seconds, and build-app.sh completed local ad-hoc signing and bundle verification. Owner subsequently confirmed launch and menu-based visual Quick Hide/restore; enabled global double-click failed to hide. A targeted gesture correction and diagnostics are committed at 07e8f3d; compilation and native confirmation of that revision are pending. Zone movement report still needs edit-mode confirmation. GitHub Actions and release publication remain frozen; the owner explicitly authorized this source consolidation only. No checklist item below claims runtime verification.

| Area | Source status | Remaining acceptance |
|---|---|---|
| Multi-display visual zones | Implemented | Apple Silicon Mac, mixed DPI, hotplug, Spaces |
| Quick Hide | Experimental wallpaper cover, optional solid fallback, two-click gesture and timeout logic, menu and configurable global shortcut | Real AX/layer hit behavior, stacking, performance. Native Finder visibility and unchanged dynamic wallpaper NOT implemented |
| Zone settings / collapse | Implemented, collapse uses visual cover | Native rendering, icon footprint edges, dynamic wallpaper |
| Native desktop drag | Native Finder drag across click-through zone bodies, optional before/after scoped membership tracking and explicit locked-mode drop strips above eligible zones | Actual Finder drag delivery, multi-select, mixed monitors; normal zone bodies remain click-through |
| Finder coordinate organization | Explicit rules, opt-in background rules, saved groups and edit-mode file URL drop | Permission and Finder scripting; Stacks off, automatic mode single-display only |
| Multi-display Finder writes | Experimental session opt-in, defaults off | Validate actual Finder coordinate conventions before normal use |
| Profiles | Named exact-topology profiles, optional session auto restore | Real docking and screen lifecycle |
| Persistence | Atomic layout/backup, external-change guard, protected state paths, validated import, identity-bound recovery journal | Interrupted process tests, concurrent edits and migration |
| General preferences / localization | Settings and Russian UI; some reports/dynamic text English | Layout/accessibility and remaining translations |
| Tests | Source assertions added to existing self-test harness | Local full self-test and production build PASS at 12595a8; rerun required after gesture correction; no coverage claim |

## Latest static audit

The final audit acceptance counters and pinned source checkpoints are maintained in [the static audit ledger](static-audit-log.md). Passes 11 and 12 were consecutive clean component reviews of the previous source checkpoint. The local SDK diagnostic reopened the gate (0/2 at the corrected revision). Self-tests and full app compilation passed at 12595a8; native behavior validation and the independent final audit gate remain outstanding. Earlier entries below are historical.
- Native drag tracking now captures pre-drop icon positions, file identities, group bytes, mapped zones and display topology. Only changed coordinates can update saved membership; cancellation, directory changes, ambiguous identities and collapsed/overlapping destinations do not rewrite groups. Tracking can use the existing experimental multi-display opt-in, pauses for hidden panels, and blocks background organization while active. Finder baseline reads now use a serialized asynchronous worker with a bounded native-drag path; actual event delivery, coordinate timing and main-thread latency remain unverified.
- Gesture monitors cancel pending state on keyboard interaction; Quick Hide checks Accessibility revocation before its hidden-state early return. Finder hit classification rejects ordinary Finder windows for both icon and empty-desktop paths.
- Group capture preserves unavailable assignments and validates the exact prior state across confirmation. Undo/recovery/archive likewise bind confirmation to the exact record bytes. Deferred background organization is canceled on input and lifecycle transitions; discarded events are not replayed.
- Acceptance CLI returns nonzero on blocked/error/incomplete scan or plan; Finder queries and writes check the running Finder PID and bound individual AppleEvent waits. Scripts remain synchronous; this is not a total wall-clock deadline or measured responsiveness guarantee.
- Full recovery rechecks every recorded item and prior Undo provenance; valid predecessor records retained and invalid legacy records archived before new operations.
- Saved groups and profile catalog use best-effort byte baseline comparisons and profile backups. Unavailable saved zones leave icons untouched instead of blocking other available groups.
- Quick Hide rejects conflicting Finder operations, overlong/invalid gestures and reports distinct failure causes. See [native hiding research](quick-hide-native-research.md) for the unresolved no-wallpaper-mask approach.
- Optional locked-mode drop strips: explicit opt-in, no file moves, geometry/identity revalidation and preview. No full-panel mouse interception. Native delivery remains unverified.
- Strict Finder descriptor decoding, import of validated layout backups and protection from reset/profile changes during pending coordinate recovery. Appearance sliders commit on release to avoid repeated crop generation.
- No-op arrangements preserve prior Undo; every write checks its source position, with manual journal recovery on interruption.
- Preview rejects incomplete or ambiguous scans, occupied targets and overlapping zones, including newly created zones during reflow. Warnings leave no planned moves.
- Layout writes stop on external file changes; explicit group capture backs up prior valid state and refuses unsupported formats.
- Finder operations respect active session and resize state. Ambiguous screen topology blocks coordinate mapping; hidden locked windows release their crop images.
- These historical entries are static source findings/fixes, not successful builds or tests. SDK compatibility, Finder scripting and native behavior remain unverified.

## Before native CI
- Review all changed Swift/AppleScript paths for SDK/actor isolation, resource lifetime, state/permission transitions, race windows and backwards compatibility.
- Verify build inputs, tests and packaging instructions; no compilation/test execution in code-first phase.
- Explicit owner approval required to lift freeze. See [native acceptance](native-validation.md).

## Intentional safety boundaries
No Finder preference writes, no file moves/copies/deletes, no screen capture, no background file-content monitoring. Cover windows are transient visual masks, not a privacy feature. Folder-entry and drag tracking are optional session features. Unknown AX layouts and questionable writes fail closed. Finder coordinate updates are not atomic with the filesystem; a failed write may require explicit recovery or manual layout repair.

## Follow-up source audit
- Scoped native drag compares complete mapped geometries, refuses unexpected baseline identity keys and preserves unchanged assignments. Rule routing and explicit drop planning reject collapsed destinations; pending drag and directory callbacks are canceled when visibility or multi-display opt-in changes. Added regression source cases for multiple selected items, folders and collapsed destinations.
- Read-only native Quick Hide probe added at `scripts/probe-native-quick-hide.swift`; it does not set preferences, restart Finder, capture screen images, or read filenames. Run only on a real Mac after owner approval. The existing overlay remains a fallback, not native hiding.

- Explicit file-URL drops now carry exact before/after group-file bytes in the existing coordinate journal and Undo document. Combined Undo checks the recorded group endpoint; interrupted operations restore both recorded coordinate and membership endpoints, including originally absent group files. Group-only changes are undoable. Independent group changes block combined Undo/recovery rather than being overwritten. Separate system/filesystem writes are not crash-atomic: the journal makes interruption recoverable, subject to native validation.
- Visual Quick Hide cancels incomplete cover double-clicks on unrelated input and restores covers when Accessibility is revoked and a monitored event is delivered.

### Storage and transaction follow-up
- Recheck group endpoints before retiring the transaction journal; revalidate journal and Undo provenance after group writes.
- Protect managed state paths even when symlinked; reject symlinked instance locks, validate lock descriptors, and close watcher/lock descriptors on exec.
- Added source regressions for protected export destinations and instance-lock symlinks. No builds or tests executed.

- Capture the original desktop icon hit at mouse-down (before the drag image can change); require Finder to remain frontmost at deferred completion. This is source-level gating; actual AX/event delivery and latency are still unverified.

### Rendering audit follow-up
- Snapshot caching tracks wallpaper file metadata and scaling/clipping/fill options; failed loads can retry at the next refresh. Quick Hide revalidates every captured display's source before presenting covers. Raster scaling uses rounded pixel dimensions. Per-zone masks and collapse crops have bounded budgets, and failed mask generation can retry.
- Passive lifecycle refresh no longer activates or makes the editor key; explicit Edit Layout does. All of these changes remain source-only.

### Finder object identity audit
- Finder scans retain raw item URLs and distinguish direct local Desktop files from volumes, remote or unverifiable items; virtual items remain obstacles, never eligible for group writes. The coordinate executor checks Finder URLs during preflight, each write and endpoint verification, in addition to filesystem identities. Source assertions cover same-name mounted volumes and direct-file URL decoding. Finder AppleScript URL behavior still requires macOS validation; failures intentionally block writes.

### State and login audit
- Managed-state readers distinguish missing from inaccessible/nonregular/symlinked entries and bound reads. Pending journal publication uses exclusive same-directory creation, without replacing an external pending entry. A dangling pending symlink blocks coordinate writes and Undo. Legacy login agents are validated before modification and prioritized over a newer service registration; failed launchctl operations retain uncertain state. Added regression source cases. No native launchctl operations were executed.

### Packaging and installation audit
- Build uses a clean staging bundle and verifies its signature before publishing it. Installer no longer kills processes by name, verifies staged signature and existing bundle identifier, refuses unexpected paths, keeps unique rollback copies and attempts restoration after failed replacement. ZIP staging uses the destination filesystem. Automation permission text now describes optional background features. Scripts were edited only, not executed.

### Cross-check: descriptor and Undo concurrency
- Managed-state reads now open no-follow descriptors, reject special files and compare descriptor/path identity and modification metadata around bounded reads. Absent-state writes use exclusive publication; replacement checks exact expected bytes. Normal Arrange/Undo no longer treat externally removed or reformatted Undo as an acceptable predecessor, and archive confirmation binds both pending and Undo bytes. Source regressions cover missing vs existing state. Existing-file replacement remains best-effort rather than OS compare-and-swap.
- Corrected Zsh cleanup functions to avoid the reserved `status` parameter. Scripts remain unexecuted.

### Recovery and modal-confirmation audit
- Recovery now captures both journal and active Undo before the confirmation dialog, checks exact Undo bytes throughout recovery, and verifies the restored predecessor before retiring the journal. Profile saves and layout imports bind confirmations to captured inputs; imports use bounded regular-file reads. Finder writes recheck the persisted layout baseline. Passive topology profile restoration and modal editor operations reject stale state. Topology decoding canonicalizes display order and bounds display geometry. Added regression source cases; no tests/builds executed.

### Native drag selection audit
- Optional drag tracking now reads the Finder selection around the pre-drop scan, requires exact direct-item URLs and stable nonempty selected names, and refuses membership changes when any unselected icon changed coordinates. No selection is read in ordinary membership scans. Added source regressions for selection descriptors, unrelated moved items and ambiguous URLs. Whether Finder exposes a stable selection during a real drag remains an acceptance dependency.

### Final targeted hardening in this pass
- Journal and managed-state staging uses exclusive owner-only files, synchronizes file contents before publication and rechecks the expected baseline before local rename. This does not claim power-loss atomicity across Finder and filesystem state. Native drag monitor callbacks are scoped to one registration generation, cancel on modifier-copy and reject stale/invalid timestamps. Added source checks for permissions and selection AppleScript compilation; no compilation or test execution.

### Follow-up audit: geometry, reports and event lifecycle
- Moving a zone partially offscreen no longer implicitly shrinks it; resize preserves minimum visibility and clamps its corner radius. Malformed Finder coordinates cannot crash snapshot, plan or execution reports; row ordering uses a running sum instead of rescanning every row. Quick Hide and drag monitors reject stale registration callbacks and modifier interruptions. AX fallback rejects missing window metadata and unknown obstruction rather than treating it as transparent. Source-only regression additions; native behavior remains unverified.

### Follow-up audit: coordinate verification and file identity
- Every coordinate executor path revalidates the journal, group endpoints and active Undo immediately after preflight/script compilation and after verification; complete desktop postflight detects missing/new objects, URL changes and unrelated icon movement. Collateral movement is reported, not blindly rolled back. Group-only operations avoid Finder coordinate writes. Filesystem identity rejects symlinks and special files, verifies device/inode/birth time before and after metadata reads while retaining v1 identities. State backups use private exclusive staging. Added source-only regressions; no native scripts executed.

### Finder view geometry audit
- Finder scans capture icon size, label size, position, item info and arrangement before/after the scan. Layout and collision checks use conservative estimated metrics; enlarged icons reserve additional space, and side labels or active sorting block coordinate plans. Previews and new Undo records retain metrics; executor rechecks them before and during writes and at final scan. Legacy records without metrics remain readable and use live preflight. The envelope is an estimate, not a native measurement; verify real label/anchor geometry and Finder Stacks behavior on macOS.

### Follow-up cross-check
- Legacy Undo records now bind the current Finder view options into the pending transaction before coordinate writes, while retaining the original legacy predecessor. Recovery checks one consistent metrics baseline across the full recovery scan. CLI resize matrix propagates metrics. Collapsed-zone title expansion requires two complete eligible clicks, and abandoned native drag state expires. Read-only Quick Hide probe now distinguishes WindowManager desktop windows and Dock reveal candidates from Finder's still-present desktop windows.

### Drag source/endpoint audit
- Optional native drag memory now requires the original AX-confirmed mouse position to match exactly one selected, direct Finder icon image in the baseline scan. If the button was already released before the scan completes, the baseline is discarded. The post-drop scan must confirm that the clicked icon moved by approximately the observed gesture displacement. A stale selection or unrelated endpoint leaves groups unchanged. This is intentionally conservative pending native coordinate calibration.

### Rule precedence and collapsed-zone audit
- Rules do not implicitly relocate explicitly saved members outside their assigned zones; a conflicting saved member inside a target blocks that reflow. Saved membership baselines are checked before/after plan confirmation and around coordinate execution. All interactive arrangement paths revalidate live layout state at executor boundaries. Populated collapsed zones block generic arrangement and resize capture. Native multi-selection drag evidence rejects selected items moving independently. These are conservative safety decisions; source tests added, not run.

### Editor lifecycle and stale UI actions
- Edit gestures are canceled when mode, display, window or session changes; resizing uses stable canvas coordinates rather than the changing zone origin. Editor drops use the same direct-file eligibility checks during hover as locked drop targets. Mutations are disabled during active coordinate transactions or pending recovery, while pending resize reflow can still be edited. Reset, profile restore/remove and import guard captured layout/catalog inputs. Expanded/collapsed actions validate current zone state, and accessible names label icon-only controls. Source only; no native UI events exercised.

### Journal retirement and bounded scan audit
- Verify exact archived journal and Undo bytes and active-state absence after archival; retain pending state on mismatches before retirement. Undo refuses changed Finder view options before treating icon positions as stale. Recovery rejects virtual objects and validates legacy predecessor metrics. File identities validate volume/inode/date. Finder scans reject changed directory entry lists, cap total item count, and check elapsed wall time between rows; native drag scans have a smaller budget and per-AppleEvent timeout. This is not a hard end-to-end deadline or an asynchronous implementation: native Finder calls and compilation remain synchronous. Source-only checks added.

### Native Quick Hide preparation
- Read-only diagnostics distinguish current-user any-host/current-host/effective WindowManager values. Added a pure, serializable native-hide intent and conflict/restore decision model with tests for absent/false/true, host override, malformed values and interruption. This does not enable native writes or create a recovery journal. Matching a hidden value is not proof of ownership or actual hidden icons. The visual-cover backend remains the only operational source path.

### Finder name and operation-context audit
- Reject case/diacritic/width-folded name collisions conservatively, including on case-sensitive volumes; AppleScript URL and selection comparisons explicitly consider text attributes. Coordinate write loops recheck view options and a wall-clock budget between writes. Undo and recovery revalidate session/permission context at executor boundaries. Explicit organization actions cancel queued automatic work, and rule identity filtering uses a set rather than nested searches. New tests are source-only. The elapsed-time check is not an interruptible hard timeout and the AppleScript dictionary/behavior still needs native validation.

### Event-driven directory audit
- The directory watcher validates the opened directory identity and tracks visible entry signatures (device/inode/birth time/type), not contents or modification times. Hidden Finder metadata does not trigger an arrangement; same-name replacement and visible adds/removes do. Verify the directory and entry baseline again at debounce delivery. Events observed during pause are consumed rather than replayed; inconsistent enumeration or a replaced directory disables automatic organization. Enumeration is synchronous and bounded to 4096 visible entries after listing. Source tests only.

### Raster budget and delayed gesture audit
- Both overlay and Quick Hide calculate a bounded shared scale using exact rounded dimensions and per-image caps, then account for actual retained raster pixels. Wallpaper source identity includes file device/inode/change time; static-image suitability is cached and collapse checks the current file revision before masking. Stale global Quick Hide input is rejected rather than applying a queued double-click after later activity. AX hit role is not requested twice. No native hide or dynamic wallpaper support is claimed. Regression sources added.

### Group capture and operation lifecycle
- Capture validates all identifiable Desktop identities, including outside entries that could remove a saved assignment, before and after confirmation and during preparation. Native drag group synchronization checks button release and Finder focus after the scan. Group-only transactions no longer compile unused coordinate-write scripts. Endpoint/selection matching uses dictionaries. Report windows replace previous reports of the same kind and release on close. Regression sources added; native execution deferred.

### Persisted layout and settings UI
- Managed-state publication checks exact bytes after replacement or exclusive creation. Reset saves the new layout before replacing in-memory state. Coordinate context flushes and verifies pending layout edits; the explicit Quit menu warns about unsaved changes. New/transfer geometry is validated before commit. Appearance controls use stacked full-width segmented rows with accessibility labels; invalid live slider values are ignored, and renderer override controls reflect the effective renderer. Display submenu does not rebuild for unchanged topology; mode/panel changes cancel deferred organization. Test sources added, not run.

### Collision and display-boundary audit
- Replaced repeated all-pairs overlap searches in arrangement planning, executor checks and recovery with a fixed-footprint spatial index. Exact predicate and warning order are retained; malformed coordinates fail closed. New arrangements require the whole estimated icon footprint on one connected screen (Undo/Recovery may restore existing edge coordinates). Rule/drop/persistent-group target clearance scales with Finder metrics. Added source regression comparisons against brute-force overlap for negative and positive coordinates, mixed icon metrics and screen edge cases. Real Finder footprint remains an estimate until native measurement.

### Serialized asynchronous Finder reads
- Manual membership, arrangement, group capture/restore, rules, drop preview, and resize-session capture read Finder on a single serial queue; only Sendable snapshots return to the main actor. Automatic rule planning also uses this path and checks current UI state before execution. A generation invalidates obsolete results after lifecycle/layout changes. The worker remains reserved until it returns, so cancellation does not permit overlapping AppleScript work. Native drag baseline/completion, resize completion and transactional executor pre/postflight remain synchronous in this checkpoint. Apple DTS confirms secondary-thread NSAppleScript must be serialized: https://developer.apple.com/forums/thread/759287 . No build or test run; SDK and TCC behavior need native validation.

### Native drag and resize async planning
- Both native-drag scans now use cancellable tasks with gesture generation checks; a release before baseline completion abandons the gesture, and new clicks/keys/modifiers cancel a completion scan. Group writes require the same live gesture context, Finder focus, button release and AX permission. Resize reflow preview/rescan is asynchronous and retains the session on cancellation. Synchronous and async scans share a single-flight gate. Coordinate-write executor/Undo/recovery remain synchronous. Tests cover gate semantics; macOS timing/SDK behavior unverified.

### Transactional read migration
- Arrangement, Undo and recovery now await the serial reader for their initial, preflight and final snapshots. A stale context cannot archive an Undo or publish a journal before revalidation; prior Undo bytes are captured before the first awaited arrangement preflight. Coordinate-script compilation/execution remains synchronous on the main actor, with immediate authorization checks and no read worker active, to avoid inserting a suspension between permission validation and mutation. Interrupted or cancelled work after journal publication keeps recovery evidence. CLI acceptance and source-only tests updated to await operations. No compilation or runtime test has been performed.

### Operation cancellation UI
- An explicit menu command invalidates the active Finder operation while keeping the single-flight slot until the outstanding read returns. Menu state distinguishes cancelling from idle, blocks competing operations and disables recovery/archive until the current operation has drained. Diagnostics show the operation state. A published journal remains recoverable even if a cancellation follows coordinate mutation; cancellation is not a hard interruption of an AppleEvent. Native UI behavior is not yet validated.

### Deterministic transaction regression sources
- Added a live-default read/identity/PID dependency boundary to the executor, retaining its real coordinate writer. New zero-coordinate-change fixture covers cancellation before preflight, invalid context before any read, cancellation after pending journal publication, recovery, exact group-only commit and Undo restoring the absent original membership. The test never invokes the Finder coordinate writer. All test sources remain unexecuted during the freeze.

### Async transaction isolation audit
- All executor instances share a transaction reservation until completion, including archive; Finder PID is pinned across the full transaction and checked after awaited reads. Test-injected access cannot execute real coordinate writes. Stale scan errors are discarded, stale UI commands cannot cancel an active transaction by accident, and explicit Quit during a read first cancels and drains rather than exits. Drag observer rejects delayed input. Regression sources added; no native execution.

### Native Quick Hide evidence and journal preparation
- Read-only diagnostics include per-display ordered system-window candidate evidence and native intent journal status. Added pure classification for complete, partial, transparent, absent, and possible Show Desktop reveal windows. Native journal storage uses exclusive publication and byte-checked archival after independently observed original preference; existing/unreadable journals block preparation and are retained. The app does not publish an intent or mutate preferences. Synthetic regression sources added. True native hiding remains unimplemented pending macOS validation.

### Packaging and process-lock audit
- Build/install publication verifies the destination directory inode against the staged bundle and verifies its signature again; scripts retain rollback copies on ambiguous publication, refuse symlink destinations and trap ordinary INT/TERM. Icon and ZIP publication now stage on the destination filesystem, check file identity, and test ZIP integrity before publishing. The instance guard checks private permissions and verifies the path still names its locked inode. These checks reduce common races but do not constitute an OS-level atomic directory swap or protection against hostile same-user path edits. Scripts have not been executed.

### Overlay and queued-drop lifecycle review
- Passive refresh preserves active edit gestures when the actual display topology has not changed. Topology changes discard old presentation and cancel interactions. Collapsed/title and locked drop views are reused instead of replaced on every refresh; accessibility expansion reports its actual result. Deferred file drops carry a generation so a Space/session/mode change cannot resurrect an old queued action. Locked drop targets disappear while a Finder operation is active. No native run.

### Finder request budget and Undo provenance audit
- Scan time budget now includes view/options and selection stages; selected-item counts are bounded before URL enumeration. Coordinate AppleScript uses a single elapsed budget across preflight, writes and verification rather than a write-only timer. It rejects incomplete URL maps and unsupported view metrics before compilation; decoder and journal item counts are bounded. Temporarily missing/unverified Finder objects no longer quarantine an otherwise valid Undo. These are cooperative checks between events, not a hard interruption of an in-progress AppleEvent. Added source regressions; no execution.

### Profile and settings lifecycle audit
- Profile removal verifies the exact catalog bytes within the mutation, not only the selected entry. Deferred topology restoration is revisited after a Finder transaction drains. Coordinate authorization rejects unrelated modal windows. General settings validate all selections before updating and restore the prior shortcut if registration of the new one fails. Rejected geometry/name mutations no longer schedule a save that would erase their error. Added source regression for stale catalog removal. No tests run.

### Wallpaper decode and Retina rendering review
- Wallpaper images now use one bounded ImageIO frame with orientation transform rather than decoding all NSImage representations. The static-cover path rejects multiple frames before raster decoding. Source file size, frame count and raster dimensions are bounded, and blur is scaled from logical points to actual raster pixels for mixed Retina displays. Added PNG and multi-frame TIFF fixture sources. Static classification remains a conservative file heuristic, not a proof of dynamic desktop behavior; tests are unexecuted.

### Background operation lifecycle
- Native drag and automatic organization publish busy/idle changes through a presentation-only callback, avoiding cancellation of the originating gesture. Native drag completion notifies the application after its task actually drains; deferred topology restoration is revisited only when there is no active gesture. Native membership publication repeats identity and exact group-baseline checks after constructing the new document. Static review only.

### Independent saved-group restore
- Restoring saved groups skips collapsed and disconnected zones without modifying their membership; currently present skipped icons remain collision obstacles. Expanded groups can be restored independently. Empty arrangements/restores show a no-op report instead of a misleading zero-item confirmation and executor error, and restore reports include the omitted member count. Added synthetic regression sources for collapsed and mixed-zone restores. Generic Arrange continues to refuse populated collapsed zones rather than silently changing its scope.

### Gesture and accessibility lifecycle audit
- Finder AX ancestry now requires the same Finder process and known roles, rejects self-parent loops, and rechecks the deadline and permission after window-layer fallback. Both event monitors are required for native drag/Quick Hide gestures. Menu opening and session activation revalidate permissions without prompting. Quick Hide builds all cover windows before committing presentation and exposes an accessibility restore action. Carbon hotkey callbacks check the current registration generation and reject stale releases after changing the shortcut. Native settings are still untouched. No builds/tests.

### Exact Undo predecessor recovery
- New transaction journals include the exact previous Undo bytes alongside the decoded predecessor. Recovery validates both representations, rejects a same-content independently rewritten predecessor when raw evidence is available, and restores exact bytes when the prior file is absent. Older version-1 journals retain semantic compatibility. Added synthetic interruption/restore and malformed-predecessor source regressions. Journal size remains bounded by managed-state limits; unusually large predecessors can cause safe refusal. No execution.

### Automatic organization directory authorization
- The watcher retains the requested Desktop path as well as the resolved directory, and invalidates when that path changes targets. An event-generation/entry-revision stamp binds queued automatic arrangement and its final authorization to the triggering directory snapshot. Revalidation detects changes even before the filesystem event is delivered; stale work is discarded instead of replayed. File identity checks also reject a retargeted Desktop root. Added source regressions for entry changes, watcher restart and symlink retarget. No execution.

### Login item operation lifecycle
- Legacy launchctl bootstrap/bootout now waits outside the main actor. A single in-progress flag blocks duplicate menu actions and shows a disabled updating state. Explicit Quit is refused during the update rather than abandoning its uncertain result. Bootstrap requires the expected application bundle, the legacy fallback condition, and exact plist bytes before and after the system operation. Failed/uncertain operations retain the plist. ServiceManagement calls still use the public main-app API. No native launchctl invocation or build/test execution.

### Exact committed Undo endpoint
- New Arrange journals record a SHA-256 digest of the actual serialized Undo bytes prepared before publication, including first arrangements without any predecessor. The executor publishes those same bytes after verification. Recovery checks the decoded document and exact digest, rather than relying on re-encoding JSON using a potentially different SDK. Older journals retain their prior compatibility behavior. Added first-arrangement same-content rewrite and malformed digest regression sources; no execution.

### Explicit drop priority over native drag capture
- Optional locked drop strips stay available during the native drag's read-only baseline capture. An explicit accepted drop invalidates/cancels that baseline, retains the original target geometry and file identities, then waits for the single reader to actually drain using the idle callback. No new read or coordinate write starts while the old one is active. The queued request is invalidated on topology/session/mode changes or explicit cancellation; only a native baseline is supersedable, not other transactions or pending resize/recovery. Native drag/strip coexistence requires hardware testing.

### Gesture provenance and cancellation checkpoint
- Native drag now pins the original AX Finder PID through baseline capture, release, delayed completion and the final scan. An intervening activation of a different application cancels tracking, even if Finder regains focus before the scan returns. Cancelled gestures notify the application after state is cleared so deferred topology/profile work can be reconsidered. Quick Hide cover input rejects stale or multi-button events; a retired cover cannot restore a newer presentation. Double-click timing is measured between presses and duplicate second presses fail closed. Source regressions cover timing and duplicate events. Native behavior, compilation and tests remain unverified; this is a targeted audit, not a clean whole-repository audit.

### Native hide diagnostic transition audit
- Added bounded read-only timeline mode to the native Quick Hide probe, including effective preference value, per-display window ordering/alpha, Finder identity and topology changes. Candidate classification rejects malformed alpha/geometry and duplicate/overlapping display frames; inconsistent explicit/effective preferences cannot form a trusted preparation state. Added synthetic regression sources. No actual native hiding, preference mutation, build or execution has occurred. The external experiment is not evidence that all displays hide.

### Native drag label hit support
- The original Finder AX hit can now retain a bounded label/title for confirmed icon roles or static text beneath a known icon ancestor. Image matching remains unambiguous; a label-only source additionally requires an exact name in the live selected Desktop items and a matching estimated footprint. Contradictory geometry/title evidence is rejected, and label provenance is retained for post-drop translation checks. No extra title read is performed by Quick Hide. Added source regressions for missing, mismatched and valid label evidence; actual Finder accessibility role/title conventions and native timing remain unverified.

- Coordinate safety: all Finder mapping/anchor/footprint checks now reject ambiguous overlapping screen arrangements; screen topology derives its primary and frames from one NSScreen snapshot. Added source-only regression assertions for mirrored and partially overlapping arrangements.

### Bulk coordinate validation and collapsed-drag fixture audit
- Finder scan and transaction preflight reuse one validated frame set, rejecting ambiguous layouts before per-icon checks and preserving conservative anchor/footprint rules. Fixed a collapsed-zone drag regression fixture that was passing expanded geometry to a stricter snapshot validator; stale geometry rejection and a genuine collapsed-target no-op are now separate cases. Source-only, not executed.

### Finder sort/Stacks evidence audit
- QuietDesk's read-only E2 experiment reports `not arranged` with Date Added sorting and Stacks enabled: https://github.com/AlexToumayan/quietdesk/blob/main/experiments/README.md . Finder scripting evidence alone is insufficient. Added a conservative read-only `DesktopViewSettings` classifier: require `GroupBy = None` and `IconViewSettings.arrangeBy = none` in addition to the live script report. Unknown/conflicting values downgrade free-arrangement eligibility; the real coordinate writer rechecks immediately before execution. Diagnostic output reports only the category. The preference schema is undocumented and may be stale; matching values are not proof of live state, and unknown schema intentionally prevents coordinate writes/tracked membership until validated. No preferences are changed; no build/test run.

### Native drag read latency preparation
- Selection-aware scan attempts a grouped, read-only Finder property request for names, positions, types, and URLs instead of per-icon round trips. It checks column counts, ordered names before/after, ordered URLs and selection; only an explicit unsupported-response error can fall back to the existing per-item loop under the same cooperative budget. QuietDesk E2 independently demonstrated the grouped name/position/class query on one Mac, not this exact extended query. The extended Finder response, latency, fallback and AppleScript syntax remain unverified until native testing. Normal non-drag scans retain the established path. Native capture refuses unsupported view metrics before identity enumeration.

### Capture and resize geometry audit
- Geometry-derived group capture and resize capture now require a complete, supported Finder snapshot, recheck after confirmation, and recheck read-only sort/Stacks evidence at publication. Resize capture refreshes the entire snapshot before entering edit mode rather than only verifying file identity. Read-only reports indicate untrusted geometry. Explicit visible group capture does not infer new memberships or removals from icons concealed by collapsed panels; collapsed/disconnected assignments survive an outside item unless explicitly captured in an expanded zone. Added source regressions and Russian UI explanations. No execution.

### Native drag release scan and transient failure handling
- Native drag completion now uses the same bounded grouped read as baseline capture without requiring selection to persist after release. Explicit list-shape checks precede column conversion. Finder timeouts and known selection/view/content/budget changes discard only the current gesture without disabling tracking or retrying old work. Permission failures and malformed responses remain non-transient. Source tests compile both script variants during later authorized testing and assert fallback limits and error policy; nothing executed.

### Gesture ancestry and missing-release audit
- Empty desktop classification now rejects nested icon content even when its own AX role is a layout/scroll area, including the window-layer fallback. AX traversal rejects multi-element cycles. Native drag tracks a single bounded press expiry, clears stale state when a mouse-up is lost, and refuses multi-button presses/releases. A denied Finder Automation baseline stops tracking until explicit re-enable rather than repeatedly attempting permission-denied requests. Added pure Quick Hide ancestry regressions. Real monitor delivery/AX behavior remains unverified; no execution.

### Exact recovery endpoint and archive audit
- Recovery distinguishes semantically equal Undo documents with different serialized bytes, preserving the exact predecessor of new journals. A shared archive operation checks sibling destination absence, exact source bytes, exact archived bytes and source absence; used for pending transactions, Undo, persistent group restoration and native-hide intent retirement. Group transitions validate both serialized endpoints before mutation, including restore-to-absence. Added source regressions for equal decoded Undo endpoints, archive collision and stale baseline. Non-cooperating filesystem writers remain outside atomic CAS guarantees; tests not executed.

### Display presentation and callback provenance audit
- Display synchronization and Quick Hide consume one screen snapshot, with topology revalidation after preparation. Inconsistent screen identity/topology discards prepared windows instead of publishing them or migrating layout assignments. Finder organization requires the rendered topology to match the live one. Editor callbacks verify current canvas/display and live zone ownership; removed zone views and retired locked/collapsed views cannot initiate changes. Collapsed title gestures reject stale/multi-button events and reset on session/app changes. AppKit callback delivery and modal/topology timing remain untested; no execution.

### Native hide transition state machine
- Added a source-only conditional transition session that binds requests to the original journal, Finder PID and topology, and requires independently verified visible/hidden evidence for every display. It distinguishes propagation lag, timeouts, partial hiding, Show Desktop reveal, external conflicts and explicit restore; it never issues system writes or polls on its own. Retirement needs verified restoration and unchanged journal. Synthetic regression cases cover both absent and false originals. No live adapter/watchdog is connected, and real native Quick Hide remains unimplemented/unverified.

### Shared Finder/drop URL provenance audit
- Finder scan and explicit drop now share local direct-item URL validation. Both reject remote authorities, credentials/ports, query/fragment metadata and non-Desktop parents; drop batches additionally reject ambiguous case/diacritic names and enforce the existing count bound before filesystem work. Parent resolution is deduplicated within each batch. Preview and actual drop use the same policy; stable identity verification remains separate. Regression sources added; no native pasteboard or compilation tests executed.

### CLI acceptance context and private reports audit
- Diagnostic CLI now derives mapped zones from a single validated single-display topology, requires an unchanged already-migrated disk layout for opt-in coordinate writes, and passes the same context guard into Apply/Undo. Legacy read-only migration is allowed for inspection only. Reports are written through the private managed-state writer rather than unguarded text replacement; managed export refuses staged state paths. Added regression source for corrupt/legacy/external rewrite rejection. No commands or tests executed.

### Native transition provenance and topology audit
- Conditional Native Hide requests now carry the exact topology, Finder PID and expiry in addition to the preference and journal. A preparation conflict before any hide request cannot authorize restoration of another process's hide. The model still cannot prove ownership of identical external writes or act as a real adapter. Quick Hide cover accessibility now reports actual restoration rather than success for a retired cover. Auto-profile restoration and Quick Hide refuse stale display presentations. Synthetic regression sources added, unexecuted.

### Common AppKit termination audit
- All normal AppKit quit requests now share the same protection for modal dialogs, in-flight login updates and active Finder operations. Queued work and edit gestures are invalidated before the unsaved-layout confirmation. The termination callback no longer retries a save after explicit Quit Without Saving; scheduled saves are cancelled. Force quit/power loss are not intercepted; journal recovery remains necessary. Added pure decision regressions, unexecuted.

### Stable identity ambiguity audit
- A regular file with multiple hard links can have independently positioned Finder icons but shares the v1 volume/inode identity. Identity reads now fail closed for multi-link regular files (including links outside Desktop), while directories retain their normal link-count semantics and ordinary Finder alias files remain eligible. The link state is rechecked after metadata reads. Identity collection/verification rejects unsafe or folded-name-ambiguous keys, invalid identities and duplicate identities at the shared boundary. Added pure source regressions; real Finder aliases and hard-link transitions still require native verification.

### Native hide one-shot dispatch audit
- Distinguished conditional request issuance from consumption at the future write boundary. Requests are unique, expire, require the exact journal and current environment, and hide requests require all displays still visible. A never-consumed request, completed restoration or invalidated environment cannot authorize a subsequent restore of an independent hide. Added synthetic regression sources for replay, clock bounds and ownership transitions. No live adapter or native execution.

### Native drag final publication audit
- Native drag evidence now requires the passed selection to match a recorded selection, if present, and refuses metadata/provenance changes even on stationary entries. Persistent group writes accept a final context guard after encoding and backup preparation; native drag rechecks operation context, Finder PID/focus, Accessibility, buttons and independent view evidence at that boundary. Manual group capture also rechecks current context and view evidence. Added source regressions for selection mismatch and changed object kind. No execution; live preference propagation and Finder gesture delivery remain unverified.

### Native hide startup/manual journal recovery UI
- A pending native-hide intent is now surfaced in the menu even when Finder integration is disabled. Normal Quick Hide and geometry-derived Finder operations refuse to start while an unresolved native journal exists. The review action compares original/current preference tuples and allows archival only after the user confirms desktop icons are visible on all displays and the exact original preference/journal still match. Hidden/conflicting/malformed states remain retained for manual review. No production path creates an intent or writes the system preference; UI and native behavior are untested. Added a synthetic regression for preference change during journal retirement.

### Finder transaction evidence and publication regressions
- Coordinate-changing Apply requires explicit verified preview metrics rather than accepting a diagnostic-only estimated default. Recovery requires exact direct-object URLs for every journal item before and after the operation, including already-restored endpoints. Postflight rejects folded-name ambiguity, malformed targets and changed Finder object kind/extension/URL even when positions match. Added temporary-file regression source exercising late cancellation before initial group publication and replacement of prior group bytes. No test execution.

### Final static audit pass 2 (non-clean)
- Invalidate already-dispatched auto-organization authorization on cancellation, not only pending debounce work. Require verified and unchanged Finder geometry in resize matrix acceptance and a successful Original plan; block partial plans. Reject Add Zone commands before they cancel an unrelated active transaction. Source assertions added, not executed. See the [audit ledger](static-audit-log.md) for counts and pinned revisions.

### Final static audit pass 3 (non-clean)
- Reject stale cached wallpaper for opaque collapsed-zone covers at render time; keep ordinary cached glass behavior unchanged. No native hide mechanism added.
- Stale confirmation tests use valid records, exact byte differences and an isolated access fixture rather than malformed records and arbitrary errors. Neither test nor build has been executed.

- Retain the weak AppKit delegate's owner across the complete run loop in optimized builds. The minimum three full static passes is now satisfied; two consecutive clean full passes are still required. See the [audit ledger](static-audit-log.md).

### Final static audit pass 4 (non-clean)
- Stopping automatic organization no longer cancels unrelated manual Finder operations. Only active automatic work is invalidated, with the watcher stamp independently revoked. Recovery evidence remains intact; added frozen manual regression scenarios. Four full static passes have found defects; no clean pass is credited. See [audit ledger](static-audit-log.md).

### Final static audit pass 5 (non-clean)
- Guard manual UI commands against active Finder work and stale modal/session contexts; revoke queued background authorization before admitted dialogs. Make locked pending Resize Reflow retry available without another edit transition. Reject same-name changed object metadata and ambiguous/malformed scan evidence in reflow, verify stable CLI capture identities, and refuse unknown extension metadata while normalizing folder extensions across scan paths. Added regression source assertions and deferred native validation cases. Five repository-wide static passes, all non-clean; zero consecutive clean passes. See [audit ledger](static-audit-log.md). No build/test/CI/native execution or release; native hiding remains unimplemented pending evidence.

### Final static audit pass 6 (non-clean)
- Isolate login-item changes from new Finder operations and editing, protect queued drops from stale recovery commands, and bind modal/editor/diagnostic confirmations to the current lifecycle generation. Align menu availability and finish General Settings mutations before displaying warnings. Bind legacy Undo to its first live metrics, refuse virtual captured Resize Reflow members, and reject new arrangements with source anchors that cannot be restored by Undo. Added focused regression source fixtures and expanded admission checks; no test execution. Six repository-wide static passes, all non-clean; zero consecutive clean passes. See [audit ledger](static-audit-log.md). Native Quick Hide remains blocked on native evidence; CI/build/test/experiments/releases/merge remain frozen.

### Final static audit pass 7 (non-clean)
- Scope watcher failure cancellation to automatic operations only; reject stale Resize Reflow re-entry and stale editor gesture starts/updates/releases. Reconsider deferred topology profiles when modal/login/cover conflicts end, including builds without the optional Finder controller; explicit successful reset/import/profile restore takes precedence over a deferred automatic choice. Added a 288-combination pure policy regression source and frozen native scenarios. Seven repository-wide static passes, all non-clean; zero consecutive clean passes. See [audit ledger](static-audit-log.md). No build/test/CI/native execution, release or merge. Native Quick Hide remains unimplemented pending evidence.

### Final static audit pass 8 (non-clean)
- Keep all journal members in partial Recovery verification, while writing only unrestored coordinates. Preserve unrelated-obstacle safety and allow original overlaps among journal members; reject new ARRANGE source overlap with unrelated icons both in preview and preflight to avoid immediately blocked Undo. Bind expanded explicit-drop previews to the exact identities accepted at drag delivery. Added source regressions and frozen native acceptance scenarios. Eight repository-wide static component reviews, all non-clean; zero consecutive clean passes. See [audit ledger](static-audit-log.md). No build/test/CI/native execution, release or merge. Native Quick Hide remains unimplemented pending evidence.

### Final static audit pass 9 (clean static component review)
- Independently reread the entire self-test source and rechecked contracts across the 64-file inventory, including recovery/Undo, permission and lifecycle gates, storage, rendering, UI, packaging, diagnostics and current/historical documentation. No new actionable source defect found; no production/test/script changes. Nine repository-wide component reviews, one consecutive clean static review of two required. No runtime or SDK validation; not a new exhaustive line-by-line reread of unchanged production or historical documents. Native Quick Hide remains blocked. See [audit ledger](static-audit-log.md).

### Final static audit pass 10 (in progress, non-clean)
- Reject a supplied but unresolved Accessibility title in native Finder drag provenance rather than downgrade to coordinate-only matching. Three source assertions added, unexecuted. Additional native visibility research confirms that supported user settings do not provide the required app-owned transient visibility contract; no native writer introduced. The new source change resets the clean streak to zero. Nine prior component-level reviews; pass 10 is not yet a completed full audit. See [audit ledger](static-audit-log.md). CI/build/test/native execution/release/merge remain frozen.

### Final static audit pass 10 (completed, non-clean)
- Completed the remaining self-test source reread and repository-wide component audit. In addition to the AX provenance fix, recover an explicitly disabled, unchanged owned legacy LaunchAgent plist after an independently corroborated missing-service result; reject unknown errors and signal termination. Added 15 pure policy case instances and deferred macOS validation. Ten completed component reviews, zero consecutive clean audits. True native visibility still has no verified backend. No CI/build/test/native execution/release/merge. See [audit ledger](static-audit-log.md).

### Final static audit pass 11 (clean static component review)
- Reconfirmed all 64 tracked blob identities, independently traced side-effect boundaries, event ownership, permission gates, persistence, transaction interruption and recovery, rendering and package/test source paths. No new actionable source defect found and no production/test/script changes. Eleven completed component reviews; clean streak **1/2**. No SDK, compiler, test or native validation. See [audit ledger](static-audit-log.md).


Historical static checkpoint: 12 completed component reviews, passes 11–12 consecutive clean, no source changes between them. Subsequent SDK and gesture corrections reopened the static gate (0/2). The current revision needs a repeat build, self-tests and native acceptance. True native Quick Hide remains blocked on real-Mac evidence; CI and release publication remain frozen.

## Build 27 consolidated audit

All eleven findings have source corrections and [tracked regression gates](audit-ledger-build27.md). The last successful hosted run is build 24 only. At that historical checkpoint, native acceptance, latency measurements and live promotion remained open; the additional release-confirmation requirement was later superseded.

## Build 28 control-audit corrections

Exact-SHA reuse admission, bounded owned-window transitions, shared bundle rollback, archive and registration identity, explicit export baseline, durable journal and committed-endpoint flushing, partial-write and failure-injection fixtures, and per-item Finder identity checks are implemented. The new bounded per-item scripts may reduce maximum throughput; actual macOS timings, APFS flush behavior, interruption recovery and WindowServer memory remain acceptance gates. No hosted CI or release was started. Do not interpret historical build 24 coverage as current.

## Build 29 follow-up

Build 29 was the code candidate at this checkpoint. The Build 29 targeted control audit confirmed A02, A14, A16 and A17 production corrections by source inspection. Its sole remaining low-severity finding was a false-positive risk in the retirement fixture. The fixture now requires a unique injected error at the absent post-archive endpoint, both coordinate writes at target positions, the exact published Undo digest/document, preserved archive bytes, and exact recovery of original coordinates and prior Undo/journal state. No production source changed. Static audit cycle closed at owner direction; this is not a new clean repository-wide audit or proof of native behavior. Swift fixture execution and final exact-SHA hosted verification remain pending. See [ledger](audit-ledger-build29.md). The eight previously reported promotion/reuse Python tests concern unchanged blobs and were not rerun in this test-only follow-up.

## Build 30 code-quality follow-up

Build 30 addresses code-quality finding Q01: bind named layout profile catalog consent to the exact owned file version as well as serialized bytes, across synchronous/asynchronous capture, no-op verification, staging and final publication. Same-byte replacement and replacement during the final context callback now fail closed; existing backups and assertions are retained. The Swift regression source exercises stale no-op, stale removal and late replacement and verifies preservation of the independent file. No native test, build, hosted CI or release executed; final verification at that checkpoint required the exact Build 30 revision.

## Build 31 code-quality follow-up

Build 31 corrects Q02 (watcher restart revalidates the live alias/root/version after asynchronous observation; same-root drift schedules a fresh observation, not stale success; no stamps during active observations), Q03 (Quick Hide independently bounds full-resolution native cover surfaces before wallpaper decoding), and Q04 (permanently discarded overlay/cover windows close through one shared retirement path, including rejected cover preparation). New Swift regression sources cover restart-time mutation/alias retargeting and native cover budget boundaries. WindowServer memory reclamation and runtime lifecycle checks remain native acceptance tasks. No CI, build or release was started.

## Build 32 code-quality follow-up

Build 32 corrects Q05: the main layout baseline retains the exact owned file version and bytes from initial read through synchronous save, background save, layout replacement, corrupt backup and read-only Finder admission. Same-byte independent replacements fail closed; verified publication supplies the new identity. Q06 checks the original manual-consent generation before a queued export task may open an overwrite confirmation, and consolidates profile save/removal error handling into the existing layout error reporter. New regression sources exercise four layout identity paths. Native execution and final CI remain pending; no OS-level compare-and-swap is claimed.

## Build 33 transaction code-quality follow-up

Build 33 corrects Q07: prepared group transitions retain owned endpoint identity through staging, worker authorization, publication and removal. Q08 binds active Undo identity from transaction entry through replacement/quarantine/completion and captures recovery journal identity before asynchronous work. Q09 verifies committed Undo/group identities before and after durability synchronization and during journal archive; a late mismatch retains or re-establishes the journal. Swift regression sources cover same-byte group replacement/removal, Undo substitution and group substitution during flush. No native test, build, hosted CI or release executed. Cross-process confirmation before transaction entry still uses existing byte-based APIs; no filesystem CAS is claimed.

## Build 34 confirmation code-quality follow-up

Build 34 corrects Q10: standalone group capture, rule planning, explicit drops and native drag baselines retain the endpoint path, owned version and exact bytes from confirmation through publication (including no-op checks). Q11 binds interactive Undo, recovery and archive confirmations to exact Undo/journal identities and, when applicable, the current group endpoint. Shared endpoint capture reads the payload once and checks identity around it; existing publication checks remain. New regression sources cover stale and late group replacements, wrong-store absence, stale Undo/recovery/archive consent. No native test, build, hosted CI or release executed; no OS-level compare-and-swap is claimed. Byte-based executor APIs remain for direct programmatic operations/tests; interactive production entry points use typed confirmations.

## Build 35 final watcher follow-up

Build 35 closes Q12: initial and repeated watcher startup share live alias/root/revision validation after asynchronous reads. Initial drift, cancellation, revocation or read failure stops the unadmitted watch; repeated same-root drift schedules observation without falsely reporting success, including when a fresh read differs from the installed baseline. Prior Q01–Q11 source corrections retained. New Swift fixtures inject revision/alias/root substitution, cancellation, revocation and failure before initial baseline publication, then verify explicit fresh startup. No hosted CI, native tests, build or release executed.

## Build 36 Native Hide journal follow-up

Build 36 corrects Q13: the manual Native Hide recovery journal retains its exact owned endpoint identity from creation/read through user confirmation and final archive validation. A same-byte replacement (including one injected during final validation) is preserved instead of archived; the current preference/context is rechecked at the archive boundary. Synthetic transition-model fixtures cannot authorize live retirement. Existing native backend remains diagnostic-only; no system preference writes enabled. Added stale/late substitution regressions and explicit fresh-confirmation success. No native test, build, hosted CI or release executed.

Q14 (Low): imported layout source snapshots now retain the descriptor-verified file identity and bytes, and reject same-byte source replacement before or during layout staging. The source remains read-only and may be foreign-owned or hard-linked; owned destination rules are unchanged. Stable read comparison reuses the full identity (including birth time). Regression sources cover stale/late replacement and successful fresh hard-linked input.

Offline verification on Linux: `python3 test-install-state.py -v` — 7 passed, 1 Darwin-exclusive rename fixture skipped. Both copied files verified against exact Git blob IDs (`0606dc54b37647b8defba92fb9f1457f35aad043`, `2351a03a14fd500aac73cc333b7dc6d6bd9c2dd7`). This does not execute the new Swift fixtures or prove macOS behavior.

## Build 36 final CI authorization

The owner authorized hosted verification without release publication. The CI-request commit retains the audited Build 36 sources and version from `2f68c10720dd3478b97d58ba48fefdded002f0f7` unchanged. The main workflow runs on a deliberately changed `.github/ci-request` marker or manual dispatch, not ordinary main pushes. Exact verified artifacts remain bound to the actual CI commit; no release promotion is invoked.

## Build 37 CI repair

Build 36 CI [48916042371](https://github.com/lgg/DesktopZones/actions/runs/48916042371) failed on both macOS architectures at Swift 6.1.2 compilation: `NSAppleScript.executeAndReturnError` returns a nonoptional descriptor when called on a nonoptional script. Build 37 separates parent/deadline admission from execution and explicitly checks the error dictionary before the unchanged post-dispatch identity and result validation. No tests or safety checks relaxed. All 16 Python tests passed on ARM64 in the failed Build 36 run; Swift tests, coverage and artifacts were not reached. Build 37 verification is separately requested; no release promotion.

## Build 38 targeted post-CI corrections

Build 37 passed both macOS 15 architectures in [CI 48917735493](https://github.com/lgg/DesktopZones/actions/runs/48917735493) at `77bf1be001741145b87e60922725d06c0ce04a01`: 16 Python tests on ARM64, Swift self-tests on both, line/function/region coverage 45.68% / 51.53% / 46.26%, ZIP/DMG/signature validation and two unexpired artifact sets at verification. Build 38 corrects Q15–Q17; new exact-SHA hosted verification and native acceptance remain pending. No CI or publication requested in this change.

## CI action runtime maintenance

The owner requested removal of obsolete Node.js action runtimes. Both workflows now pin [actions/checkout v7.0.1](https://github.com/actions/checkout/releases/tag/v7.0.1) and the macOS matrix pins [actions/upload-artifact v7.0.2](https://github.com/actions/upload-artifact/releases/tag/v7.0.2). Both exact action manifests declare `node24`; no application code, test, permissions, workflow trigger, artifact contract or build number changes. Build 44 run 48926171265 completed successfully at the preceding SHA and was not interrupted or duplicated. Its results cannot attest the new workflow revision, but application source and verified package provenance are unchanged. Observe the updated CI during the next normally necessary build; do not rerun macOS solely for workflow maintenance. Promotion of existing artifacts is independent.

## Build 44 publication request

The owner explicitly requested release promotion without rebuilding. Use CI 48926171265, source `894984380e4be3a8e4bca0d296abb945365dfc13`, version 0.7.3 Build 44. No additional confirmation input is required. The release workflow checks both artifact IDs and SHA-256 digests, verifies the draft assets and publishes the immutable source tag. The separate `.github/release-request` trigger does not run macOS CI. Preview status remains accurate; native acceptance is not implied. The verified [v0.7.3 preview release](https://github.com/lgg/DesktopZones/releases/tag/v0.7.3) was published in [promotion run 48927763610](https://github.com/lgg/DesktopZones/actions/runs/48927763610) on 2026-12-12. Its immutable tag points to `894984380e4be3a8e4bca0d296abb945365dfc13` (Build 44). All six assets were validated and uploaded without a new macOS build. The Node.js 24 checkout ran successfully in promotion; the upgraded upload action will run during the next normally required build. Native acceptance is separate.

## Technical release gate verification (2026-12-12)

Both workflow files, their request markers, package/build/test/promotion scripts and current agent skills were checked. No separate distribution confirmation input, runtime check or licensing gate remains in the executable CI/promotion path. Promotion run 48927763610 succeeded with only the exact CI run ID and source SHA, and published all six assets. Historical issue comments and audit entries are not active requirements; consult the authoritative current policy at the top of AGENTS.md. This verification does not establish third-party licensing rights. No new build or promotion is needed for this documentation clarification.

## Latest release metadata correction

The owner requested normal GitHub releases rather than prereleases so that `/releases/latest` resolves. The promotion workflow now publishes normal releases and verifies the latest API, with an exact-source metadata-only path for an already published release whose asset digests match verified CI artifacts. The v0.7.3 correction is requested using CI 48926171265; no application rebuild, tag movement or asset replacement. Confirm actual result from the promotion run and release API.
