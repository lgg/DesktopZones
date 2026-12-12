# Reliability audit — 0.7.2 preview

The review covered production Swift sources, comments, test harness and release scripts. The following code changes address major risks without weakening Finder transaction verification:

- Run AppleScript in a dedicated typed child process, on its own main thread. A one-time permit is issued only after parent-side validation; verify journal digest, identities, paths, display topology and Finder identity in the child. Bound startup and execution, preserve journal on uncertain outcomes, and prevent overlapping workers.
- Decode and render wallpaper on a serial queue, coalesce rendering, discard obsolete revisions and enforce image budgets. Quick Hide revalidates input, generation, permissions and display configuration after asynchronous preparation.
- Move AX hit testing and Desktop event-driven enumeration off the main actor, bound queues and deadlines, reject stale gesture observations.
- Bound login-item subprocess waits and refuse further mutations when the previous outcome is uncertain.
- Compile all production files except the conflicting application entry point into the self-test executable; collect real LLVM coverage. Test worker authorization, timeout handling, AX budgets and raster budgets.
- Require executable fixes rather than comments that excuse defects; no skipped assertions or failure suppression. See [AGENTS.md](../AGENTS.md).

These are source changes, not a claim that native acceptance has passed. Hosted CI must pass before publishing the preview. Native tests, remaining synchronous I/O, safe backup retention, and other residual issues are tracked in [the follow-up issue](https://github.com/lgg/DesktopZones/issues/3). The preview remains ad-hoc signed, not notarized. Previous preview 0.7.1 is available while verification proceeds.

## Second source correction pass — CI deliberately paused

- Fix the confirmed Swift 6.1/Core Image error by making `CIContext` local to the background rendering batch rather than a shared non-Sendable static value. Production and self-tests now use the same async rendering path. Replace synchronous raster edge-mask construction with bounded vector layers and defer AppKit redraws to the normal display cycle.
- Move directory registration, full observations, initial authorization verification and bulk identity reads off-main. Bound enumeration and outstanding operations. A fast final root-version check vetoes stale authorization; cancellation revokes the observation generation and silently establishes a fresh baseline rather than replaying canceled changes. A hidden metadata change can conservatively veto an operation until its next observation.
- Observe parent-process exit in the Finder helper, revalidate parent identity immediately before mutation, verify denied authorization by requiring exit without a result, and recheck context after asynchronous identity verification. An AppleEvent already delivered to Finder still cannot be recalled by terminating the helper; preserve the recovery journal and validate native interrupted-operation behavior.
- Group AX ancestry attributes into a single request per element, retaining serial AX access because the system-wide timeout is process-global. Keep strict event freshness, ancestry, permissions and final release checks; native double-click responsiveness still requires actual measurements.
- Rotate routine layout, profile, membership, previous/completed Undo and resolved journal histories through eight slots per category. Only validated app-owned regular files are rotated. Historical UUID-named, corrupt, stale, abandoned, active and exceptional failed-cleanup evidence remains untouched. This is a bounded future routine-history policy, not automatic deletion of legacy records.
- Strengthen regression source for denied helper authorization, full directory verification, protected paths, and backup rotation. Tests have not been executed on this revision.

Remaining acceptance: Swift 6.1 macOS compilation and full tests, measured UI latency, Finder Automation/TCC and Accessibility behavior, fast gestures, parent failure and recovery, display changes, and remaining synchronous critical journal/metadata publication. Issue #3 remains open; no new CI or release was requested for this cycle. The final audit must review the merged revision before enabling CI.

## Third source correction pass — CI remains paused

- A dedicated nonblocking interprocess lease is held by the Finder child until exit. A new app instance or transaction cannot retire recovery evidence while an old child remains active. Before permit dispatch, cancellation closes the channel and verifies denial; after dispatch, termination cannot recall an already-delivered AppleEvent. The parent-exit monitor and pending journal remain essential.
- Register the directory watch before the initial enumeration, eliminating the redundant full scan. Every cancellation establishes a fresh silent baseline, including notifications queued before the cancellation was delivered. Test pre-cancellation notification suppression and delivery of a new independent event.
- Stage and synchronize the complete pending journal and validate routine archive capacity on the serial background queue. Recheck context, topology, Finder PID and exact endpoints before atomic exclusive publication and after verification. Retain the active journal on any post-publication failure. Existing state publication and endpoint checks are not a filesystem CAS against a non-cooperating process.
- Use exclusive Darwin rename for sibling archives, avoid overwriting corrupt routine slots, and reject insufficient routine archive capacity before starting a new coordinate transaction. Never remove legacy or unresolved evidence to make room.
- Reduce duplicate layout encoding and disk reads when confirming an unchanged layout; cache drag-hover presentation hints by drag sequence and pasteboard change count. The actual drop captures a root version and verifies paths and identities on a serial worker before showing confirmation. Directory change, symlink retarget, identity replacement or stale context vetoes the operation. Only one drop preparation can be active; the copy-only source callback never moves the file.
- Avoid duplicate live identity scans before compiling the Finder writer; retain the full live checks after the permit and after execution. Reset the process-wide AX default timeout after hit testing, per [Apple API contract](https://developer.apple.com/documentation/applicationservices/1459345-axuielementsetmessagingtimeout). Distinguish stale legacy login registration from enabled service status in the UI.
- New regression sources exercise staged-journal collisions and denial, the child-owned lease, corrupt backup rotation, stale drop evidence, watcher cancellation and subsequent events, hover invalidation, and legacy service status. No tests or builds were executed on this revision.

Remaining acceptance: native compilation and full hosted tests, real Finder/AX permissions and rapid-gesture latency, crash/interruption recovery (including already-delivered AppleEvents), mixed-display behavior, and measurement of remaining synchronous metadata/endpoint checks and final group/Undo/layout publication. The user explicitly requested further static audits before running CI. Do not mark Issue #3 complete until the native and resource acceptance evidence exists.

## Fourth source correction pass — CI remains paused

- Replace the temporary hard-link publication with an exclusive sibling rename. A completed publication no longer leaves a second staging hard link if the process dies between publication and cleanup. Bind each prepared file to its original inode, ownership, size and timestamps; reject changed staging paths before publication and retain unexpected contents rather than deleting them. Existing-file replacement still has a non-cooperating-process race between the final check and rename; this is not an OS-level CAS or a guarantee of persistence through power loss.
- Prepare and synchronize Undo and persistent-group replacement files before native coordinate mutation, including the recovery path. The final postflight-to-publication sequence has no additional suspension. Require the exact prepared group source and store destination, not merely either valid recovery endpoint. Keep the pending journal until all endpoints are verified. Final byte comparisons, atomic publication and exceptional archives remain synchronous safety boundaries.
- Move manual group document encoding, routine predecessor backup and staging to a serial background queue. Recheck all affected identities and authorization after staging; canceled publication leaves active state unchanged. Preserve existing no-op semantics for synchronization. Recheck the drag-source URL parents after background identity verification, not only the Desktop root. Remove redundant authorization calls before worker dispatch.
- Extend regression sources for tampered staging paths, single-link exclusive publication, stale replacement, wrong-store publication, changed recovery endpoints and cancellation specifically after staging. No tests or builds were executed on this revision.

Remaining acceptance: Swift 6.1 macOS compilation and full hosted tests, real Finder/AX permissions and rapid-gesture latency, crash/interruption recovery including already-delivered AppleEvents, mixed-display behavior, and measured cost of final synchronous endpoint checks, archive rotation, and layout/profile persistence. No release was requested for this cycle. Issue #3 remains open; next audit should inspect the exact merged SHA before CI is enabled.

## Fifth source correction pass — CI remains paused

- Move debounced layout encoding and synchronized staging off the AppKit main actor. One worker and one latest pending generation are retained; reset, import, profile restore, newer edits, synchronous flush or explicit discard revoke old publication. Exact disk bytes are still checked before final publication. No-op edits no longer restart the save timer; a same-layout import still verifies persistence. Explicit flushes for quit and Finder authorization remain synchronous.
- Protect layout export against a managed leaf reached through a directory alias, leaf symlinks, independent destination changes and non-owner/unreadable targets. Stage the complete export and check the resolved parent and protected paths before publishing. This is intentionally conservative: an existing symlink is refused rather than followed. The check/rename sequence is not an OS-level CAS against non-cooperating processes.
- Stage profile catalog serialization, predecessor backups and synchronization off-main, bound active writes, validate the original exact catalog and consent after staging. Reuse the catalog captured for the profile selection rather than decoding independently read copies. Preserve order when updating an existing profile; unchanged saves do not rotate backups. Block automatic profile restore and normal quit while a profile write is active.
- Extend regression sources for an obsolete autosave at the exact preparation boundary, external layout edits, directory aliases, leaf symlinks, no-op profile saves, cross-store baselines and cancellation after staging. No tests or builds were executed on this revision.

Remaining acceptance: Swift 6.1 macOS compilation and full hosted tests, actual Finder/AX/gesture and mixed-display behavior, crash recovery and measured UI latency. Explicit reset/import/profile restore, catalog reads and final byte verification/rename remain synchronous; their measured cost and safe further migration remain open. No new CI or release was requested. Issue #3 remains open.

## Sixth source correction pass — CI remains paused

- Unify explicit reset, import and profile restore in one background staging path. Serialize preparation with autosave; prevent ordinary edits, new Finder authorization and normal quit while a layout replacement is active. Validate the original layout, display geometry, saved bytes and current command consent again before the final non-suspending publication. A failed or cancelled replacement reschedules pre-existing unsaved edits unless independent changes have blocked writes.
- Read and decode portable imports off-main and bind the selected source path, bytes, decoded document and destination store. Recheck the selected file at the final authorization boundary. Stage export bytes off-main, reject stale consent, changed paths or targets, and verify publication. Existing-file replacement remains a checked rename, not an OS-level CAS.
- Apply automatic profile selection from a single catalog baseline, preserve the shared optional-Finder eligibility policy at the final authorization boundary, and avoid immediate self-retry on cancelled restore. Report operational failures and block new manual commands while explicit replacement is active.
- Add regression source for late cancellation, preservation of earlier unsaved changes, concurrent external edits after preparation, refused Finder authorization, stale selected imports and cancelled/competing exports. These tests have not been executed. The changed production call sites and diff were reviewed statically.

Remaining acceptance: Swift 6.1 macOS compilation and full hosted tests, Finder/AX permissions and rapid-gesture latency, crash/interruption recovery including already-delivered AppleEvents, mixed displays, measured final synchronous checks/rename, catalog reads and display-migration backup. No CI or release requested during this pass. Issue #3 remains open; this pass does not establish that the entire project is defect-free.

## Seventh source correction pass (targeted) — CI remains paused

- Decode automatic profile catalogs on the existing serial background queue and admit only one automatic selection at a time. Revalidate consent, topology, layout and exact catalog after suspension, including the no-matching-profile path. An obsolete failed read cannot disable automatic profiles for a newer topology or command. Changing the automatic-profile setting invalidates earlier consent.
- Extend regression source for background catalog capture, absent state, exact bytes and stale baselines. No tests or builds executed. Manual catalog reads, final synchronous checks and the broader native acceptance remain outstanding; this is a targeted review rather than a clean whole-source audit. Issue #3 remains open.

## Eighth source correction pass (profile persistence) — CI remains paused

- Reuse the captured catalog in save and removal; the staging worker checks the exact baseline before preparing a write. When no baseline was supplied, read and decode it on the background queue. No-op save/removal also revalidate exact live bytes and cancellation rather than falsely reporting success on stale consent. Add regression sources for both stale no-op paths.
- Explicit profile commands now capture catalogs off-main and own their admission through confirmation and publication. Prevent overlapping profile selection and automatic restore; revalidate consent after suspension, disable conflicting menu entries, and keep normal termination blocked until the command finishes. Final synchronous comparisons remain necessary safety boundaries pending measurement.
- Native verification remains open. No tests or builds executed. This is a focused source pass, not a clean whole-repository audit.

## Ninth source correction pass (Finder worker ownership) — CI remains paused

- Inspect high-risk Finder, Quick Hide, storage and overlay source paths for unsafe cleanup and swallowed errors. Replace recursive worker-directory deletion with identity-bound, descriptor-relative removal of only known protocol files. Refuse replaced directories and retain unexpected contents. Recheck the directory identity before permit dispatch and before/after result reads; denial also requires the original directory. This is not a filesystem CAS against unrelated processes.
- Add regression source for replaced directories, unknown contents and ordinary empty-directory cleanup. No tests or builds executed. Native Finder/AX behavior, final synchronous safety checks and resource measurements remain acceptance blockers; issue #3 stays open. This pass is a risk-oriented source review, not exhaustive verification of every line.

## Post-CI focused correction (0.7.3 build 25)

- Build 24 passed both architecture checks at `15ef84e51b5428b5606e423198f56ebf6069ad83`, run 48856306867 attempt 7. Build 25 does not inherit that result.
- Retry a drained automatic profile reader only when its topology or authorization generation changed; retain current admission and explicit-layout precedence. Add decision regression cases.
- Capture initial group baselines off-main in six controller paths and recheck operation consent after suspension. Remove a duplicate synchronous full baseline read at membership publication, retain exact pre/post bytes and authorization. Log slow root, membership and profile state boundaries (>=16 ms). Add 4,096-entry and overflow regression sources. Native latency measurements, including slow storage, remain necessary; do not relax atomic publication guards.
- Separate artifact promotion from build CI; validate source/run/job/artifact/version/hash provenance and the explicit publication request (the former additional confirmation was later superseded), create a new tag and verify a draft before publishing. Six local Python tests passed against exact repository blobs. New Swift regression sources remain unexecuted; no remote CI or release in this pass.

A second targeted pass tightened the promotion contract to reject absent artifact origin/digest and draft asset digest, duplicate jobs and wrong branches. Six offline Python tests executed successfully with exact Git blob identity; no application-source changes, no CI or release.

## Build 26 — retention and watcher correction

Bind rotating backup slots and displaced-file cleanup to file identity as well as exact data; reject multiply linked active state, preserve independently replaced slots, and reject success from revoked watcher restarts. Added Swift regressions, not yet executed. Build 26 supersedes build 25; the successful hosted result remains build 24 only.

## Build 27 — consolidated independent audit corrections

Four read-only passes produced A01–A11. All eleven have source changes; see [detailed ledger and remaining gates](audit-ledger-build27.md). Thirteen exact-blob offline Python tests passed; one Darwin-specific test and the Swift suite await macOS. No new CI or release.
