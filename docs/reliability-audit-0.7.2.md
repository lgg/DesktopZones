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
