# Code-phase handoff — 2026-11-30

> Historical implementation checkpoints follow. For the current audit counters and remaining acceptance gates, use [the final static audit ledger](static-audit-log.md) and [current status](current-status.md). Twelve completed repository-wide static component reviews are recorded; passes 11 and 12 are consecutive clean reviews at the unchanged source checkpoint. The historical static component-review streak was 2/2; a real SDK compile error reopened the gate (current 0/2). Local self-tests, all six AppleScript compilation checks and the production app build with local ad-hoc signing passed at 12595a8 on arm64 macOS 26.6.2 / Swift 6.3.3. Native launch and behavior evidence remain outstanding.

At this historical checkpoint, owner-directed local compilation and tests had started. On 2026-12-08 the owner authorized consolidating source into main as a development preview; CI, runners and releases remain unauthorized. This is not a release or completion certificate.

## Implemented in this session
- Native Finder drag observation: compare before/after positions, identities, layout/topology and group state; only changed icons alter membership. Cancel or fail closed for interrupted/ambiguous gestures. Experimental multi-display opt-in remains.
- Explicit file URL drops: validate targets and existing Desktop files; journal exact group-state endpoints together with verified coordinate changes, including group-only changes; Undo and recovery check both.
- Quick Hide: tighten gesture cancellation and permission-revocation handling. Read-only native mechanism probe in `scripts/probe-native-quick-hide.swift`. Visual cover is not true hiding.
- Closed-zone target guards, protected state paths, instance lock and descriptor safety; regression sources.

## Open work (in dependency order)
1. Native drag acceptance: confirm that the mouse-down AX hit reliably identifies the original desktop icon before Finder updates its drag image, and verify the newly implemented selected multi-item URL checks, actual before/after timing, cancellation and repeated/rapid drags. The new selection checks fail closed if Finder exposes no stable direct-item selection; actual selection delivery during a native drag is not proven. Measure synchronous Finder read latency; redesign event/scan pipeline if it blocks main-thread interactions. Verify multi-display mapping, folder targets, modifier drag and closed/overlapping zones.
2. Native Quick Hide: use the read-only probe on a real Mac to establish WindowManager preference propagation, native icon window behavior, restore latency, dynamic/video wallpaper, Show Desktop, Stage Manager and multiple Spaces/displays. No unsupported system preference writes should be enabled before safe restoration and external-change handling are established. Finder restart is unacceptable for a normal double-click feature. Until a safe mechanism is established, true hiding remains incomplete.
3. Recheck journal recovery across each possible interruption point, external edits, missing state, and independent user changes. The two subsystems are recoverable by journal, not an atomic filesystem+Finder transaction.
4. Finish whole-repository static audits (architecture/lifecycle, persistence/concurrency, feature regressions/API compatibility), including upstream files not exhaustively reviewed in this session; correct all findings. Do not count targeted implementation reviews as the three requested full final audits or as two consecutively clean audits.
5. After owner permission only: compile on supported macOS/Swift targets, execute existing and newly added regression sources; perform the native acceptance checklist. Fix failures, repeat audits and tests, then seek separate release/merge approval.

## Audit status
Targeted reviews covered native drag membership, collapsed targets, Quick Hide gesture gating, combined transaction/Undo/recovery, state path protection, display geometry, layout/profile storage, file watcher and instance lifecycle. The static component-review gate was satisfied at the historical source checkpoint and is reopened for the SDK correction; native acceptance gates are not satisfied. Reopen static review after substantive source changes or newly confirmed material defects. Passing local self-tests and a production build are recorded at 12595a8; no zero-defect or native behavior claim.

## Subsequent source pass
Rendering/cache, focus lifecycle, Finder URL provenance, managed-file creation and legacy login/installer paths were reviewed and changed. Native hide still has no documented safe mechanism; do not treat these targeted changes as the final three full audits. Verify Finder URL AppleScript support, rendering cache behavior, installation interruption and legacy login service behavior on macOS only when approved.

## Additional audit checkpoint
Source work now includes idempotent partial-edge geometry, malformed-coordinate reporting, private backups, Finder pre/postflight object verification, icon-view metrics and legacy journal compatibility, and improved read-only native-hide diagnostics. True native hide, measured label/anchor geometry, and physical selection behavior still require approved macOS validation. This is not a full clean audit or acceptance result.

## Current preparation checkpoint
Rules preserve explicit group assignments; collapsed populated targets are blocked; editor callbacks cancel stale gestures; journal retirement verifies exact bytes. Scan limits reduce but do not eliminate synchronous Finder latency. Native-hide preference/recovery decisions are modeled and exposed read-only in diagnostics, with regression sources; no native mutation adapter or watchdog is connected. Native validation and full final audits remain open.

## Async read checkpoint
Most UI planning scans now run on a serial background queue with lifecycle-generation checks and a no-overlap gate. Actual write verification, native drag and resize completion still need review; no runtime responsiveness or SDK compilation is verified.

Native drag baseline and completion and resize reflow planning now use the same serial asynchronous reader. Fast drags may be intentionally unrecorded if the selection baseline does not arrive before release. Transactional pre/postflight and coordinate writes are still synchronous; do not claim end-to-end nonblocking operation.

All Finder snapshot reads in UI planning, native drag, transactional pre/postflight, Undo/Recovery and CLI acceptance now use the single serial asynchronous reader. Coordinate scripts still compile/execute synchronously to keep final authorization adjacent to mutation; the full write path is not yet nonblocking. Journal verification remains mandatory after awaited reads; Swift 6/native API and timing checks remain deferred.

An explicit cancellation menu and operation-state diagnostics are implemented. Cancellation is cooperative; no new work is accepted until the active reader drains, and an existing journal is preserved. The coordinate-write script remains synchronous.

Added a deterministic zero-coordinate-change transaction fixture using injected read/identity/PID providers; tests cover early cancellation, pending-journal retention, recovery, group-only commit and Undo. Real coordinate writes remain the live production implementation. No tests have been executed.

### Gesture provenance follow-up
Pinned native drag to the original Finder PID, canceled drag on other-app activation, restored idle notification after cancellation, and hardened cover gesture timing/ownership. These are source-only corrections. Continue with complete repository audit, native drag event and coordinate validation, and native Quick Hide investigation; no final audit gate has been satisfied.

### Native transition measurement checkpoint
The read-only native Quick Hide probe now supports a bounded timeline for manually triggered visibility changes after approval. Verify each physical display and Show Desktop independently; malformed window/display evidence and inconsistent preference snapshots are rejected by the source policy. Tests are unexecuted. The native backend remains blocked by actual propagation and recovery validation.

### Native label drag checkpoint
Native drag can now use exact AX title/label evidence in addition to the icon image, subject to the live selection and conservative footprint checks. This broadens accepted source gestures without enabling overlay interception or moving files. Verify Finder label roles, hidden extensions and drag-anchor conventions on native macOS; unknown or ambiguous labels still fail closed.

### Additional coordinate audit
Unified overlap validation for Finder zone mapping, anchor validation and footprint validation. Fixed inconsistent screen snapshots when constructing live topology. Added three regression assertions; not executed. These targeted fixes do not constitute a clean whole-repository final audit.

### Bulk coordinate validation follow-up
Reused validated display frames in Finder scan/transaction checks, avoiding repeated topology construction and overlap checks per icon. Corrected the stale collapsed-drag fixture and added bulk/single coordinate equivalence assertions. No build/test execution; native timing and full audit gate remain open.

### Finder sort/Stacks guard follow-up
The live scan now combines AppleScript arrangement and read-only DesktopViewSettings evidence, with another preference check just before coordinate script execution. Unknown or conflicting preferences disable coordinate planning and native drag tracking rather than treating `not arranged` as sufficient. Native validation must establish exact preference values, cache propagation and fresh-account behavior; this is a conservative guard, not a verified live detection API. Synthetic source regressions added; not run.

### Native drag latency follow-up
Added a grouped Finder property read in the selection scan, strict ordered name/URL checks and a bounded per-item fallback for unsupported results. The actual return shape, permission and timing behavior need native confirmation. Non-drag scans are unchanged; no compilation/test execution. Quick Hide native backend remains blocked; full final audits remain open.

### Group and resize capture follow-up
Require supported live geometry for group/resize capture, rescan resize members after confirmation, and avoid inferring new or removed memberships from collapsed-panel contents. Read-only reports flag uncertain geometry. Tests added, not run; full audits and native acceptance remain open.

### Native release scan follow-up
Both baseline and completion now use bounded grouped reads; completion does not query selection. Known transient scan failures abandon only the affected gesture. Source-only compilation assertions added, but no builds/tests/AppleEvents were executed. Native hardware timing, permissions, and final audits remain open.

### Gesture expiry and ancestry follow-up
Added icon-ancestry exclusion for empty desktop gestures, AX cycle detection, a bounded lost-release timer and single-button checks for native drag. Denied Automation stops tracking on baseline capture. No native run; final full audits and true Quick Hide remain open.

### Exact recovery follow-up
Fixed recovery of byte-distinct but semantically equal Undo endpoints, unified checked archival, and validated both group-transition endpoints. Added interruption and archival regression sources. No build/test execution; native validation and full final audits remain open.

### Display and retired-view follow-up
Used one screen snapshot with final topology verification, prevented Finder organization against an outdated presentation, and bound editor/drop/collapsed actions to their live views. Hardened collapsed-title gesture handling. Native AppKit validation remains outstanding; no build/test execution.

### Native transition state-machine preparation
A pure journal-bound transition session now models explicit conditional hide and restore requests, deadline/ownership checks and independent all-display verification. It cannot change system settings and is not connected to production. Real visibility evidence, a safe authorized adapter, restart/watchdog policy and native validation remain unresolved. Added synthetic regression sources; unexecuted.

### Explicit drop provenance follow-up
Unified Finder scan and pasteboard drop URL checks, including batch name ambiguity and nonlocal URLs. Added synthetic regression assertions, unexecuted. Native pasteboard behavior and whole-repository final audits remain open.

### CLI context follow-up
Coordinate-mutating acceptance commands now verify the exact migrated read-only layout baseline before and during the executor; reports use private state storage. Added source regressions. CI, compilation and execution remain frozen.

### Transition provenance follow-up
Bound conditional hide/restore requests to environment and expiry; blocked restore before hide issuance. Retired cover accessibility and auto-profile display guards tightened. No native adapter, compilation or execution.

### Graceful termination follow-up
Moved quit safety into the common AppKit termination delegate; cancelled queued actions and prevented retrying explicitly discarded saves. Added source regressions and acceptance cases. No build or test execution.

### Stable identity follow-up
Excluded hard-link ambiguity at the shared identity boundary and strengthened collection/verification. Finder alias files remain eligible as regular single-link files; native behavior not tested. No build/test execution.

### Native hide dispatch boundary follow-up
Added a one-shot request consumption gate, bounded timestamp/visibility revalidation and permanent invalidation on observed environment changes. No real preference writer; tests remain source-only and full acceptance remains open.

### Native drag publication follow-up
Added a final context guard before publishing group data, and tightened selection/provenance comparison. No native run or compilation; whole-project audit gate remains open.

### Manual native-hide recovery follow-up
Added a localized journal review entry and conservative gating of hide/Finder operations while an unresolved native journal exists. Exact preference restoration plus user confirmation permits archival only; no preference writes. Native backend and independent verification still outstanding; no build/test execution.

### Finder transaction evidence follow-up
Tightened Apply metric provenance, recovery URL/metadata checks and postflight identity-shape evidence. Added real temporary-file group publication cancellation regression source. No build/test execution; native validation and final full audits remain open.


Current handoff after Pass 12: do not repeat speculative native-hide implementation without new real-Mac evidence. Follow the frozen native-validation sequence only after explicit authorization. Preserve the existing source checkpoint and reopen the review gate if substantive changes become necessary.
