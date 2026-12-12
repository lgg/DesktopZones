# Build 31 — code-quality follow-up

Base: `65b9fcec9e38b847be2b9b5b7e468d75216632ac` (Build 30).

| Finding | Severity | Correction |
| --- | --- | --- |
| Q02 | Medium | Revalidate watcher restart endpoint and revision after asynchronous read and callback; refuse stale authorization. |
| Q03 | Medium | Bound full-resolution Quick Hide window surfaces independently of downsampled wallpaper. |
| Q04 | Low | Consolidate permanent window retirement and explicitly close discarded covers and overlays. |

Build 31 corrects Q02 (watcher restart revalidates the live alias/root/version after asynchronous observation; same-root drift schedules a fresh observation, not stale success; no stamps during active observations), Q03 (Quick Hide independently bounds full-resolution native cover surfaces before wallpaper decoding), and Q04 (permanently discarded overlay/cover windows close through one shared retirement path, including rejected cover preparation). New Swift regression sources cover restart-time mutation/alias retargeting and native cover budget boundaries. WindowServer memory reclamation and runtime lifecycle checks remain native acceptance tasks. No CI, build or release was started.

Scope: targeted review of directory/drag observation, Finder controller/worker, AppDelegate background lifecycle, Quick Hide, overlay presentation and login process. This does not claim exhaustive repository-wide review or measured WindowServer memory reclamation. The cover budget is separate from retained editor surfaces, not a global memory limit. Existing regression assertions retained.
