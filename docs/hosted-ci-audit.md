# Hosted CI follow-up — 2026-12-11

Scope: source inventory and targeted review of Quick Hide gesture admission, desktop watcher, layout profiles, wallpaper rendering, single-instance lock, test harness, signing and packaging. Pattern-based screening of Swift source and self-tests for TODO/FIXME/HACK, skipped tests, silent errors, fallback and unavailable initializers was performed. This is not a complete line-by-line semantic audit of every source file.

## Findings and changes

- The visible desktop gesture already accounts for queued mouse events, but the cover's first down/up used the current left-button mask as though it described the delivered event. Reuse queued-event admission; the first release may precede the next delivered click, while the final restore still requires all buttons released. Check click location and retain the sequence and freshness guards. Add a regression matrix for release admission.
- Bundle creation now uses SwiftPM's reported release executable location rather than assuming a specific build-directory layout.
- Archive verification now extracts the actual ZIP, verifies its code signature and checks the executable, Info.plist and icon against the input bundle. A valid ZIP CRC alone does not establish an installable signed bundle.
- Add standard hosted macOS CI for arm64 and x86_64 with full self-tests and package verification, no tolerated failure or disabled test. Package publication is a separate manual gate; authorized release artifacts expire after one day.
- Unavailable NSCoder initializers in programmatically constructed views, explicit conservative Finder/AX fallback and fixture cleanup are not by themselves evidence of disabled tests. Review behavior, not comment keywords. Unresolved native Finder icon hiding is documented rather than treated as implemented.

## Remaining verification

No hosted CI result was available when these changes were prepared. Real macOS desktop interaction, Accessibility/Automation permission transitions, dynamic wallpaper and mixed monitors require native checks; a hosted runner cannot establish this acceptance. Upstream has no declared license; redistribution permission is required before publishing modified binaries. Do not mark the roadmap accepted on the basis of this targeted review.
