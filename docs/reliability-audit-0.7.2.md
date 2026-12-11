# Reliability audit — 0.7.2 preview

The review covered production Swift sources, comments, test harness and release scripts. The following code changes address major risks without weakening Finder transaction verification:

- Run AppleScript in a dedicated typed child process, on its own main thread. A one-time permit is issued only after parent-side validation; verify journal digest, identities, paths, display topology and Finder identity in the child. Bound startup and execution, preserve journal on uncertain outcomes, and prevent overlapping workers.
- Decode and render wallpaper on a serial queue, coalesce rendering, discard obsolete revisions and enforce image budgets. Quick Hide revalidates input, generation, permissions and display configuration after asynchronous preparation.
- Move AX hit testing and Desktop event-driven enumeration off the main actor, bound queues and deadlines, reject stale gesture observations.
- Bound login-item subprocess waits and refuse further mutations when the previous outcome is uncertain.
- Compile all production files except the conflicting application entry point into the self-test executable; collect real LLVM coverage. Test worker authorization, timeout handling, AX budgets and raster budgets.
- Require executable fixes rather than comments that excuse defects; no skipped assertions or failure suppression. See [AGENTS.md](../AGENTS.md).

These are source changes, not a claim that native acceptance has passed. Hosted CI must pass before publishing the preview. Native tests, remaining synchronous I/O, safe backup retention, and other residual issues are tracked in [the follow-up issue](https://github.com/lgg/DesktopZones/issues/3). The preview remains ad-hoc signed, not notarized. Previous preview 0.7.1 is available while verification proceeds.
