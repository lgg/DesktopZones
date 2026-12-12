# DesktopZones 0.7.3 build 28 — nine control-audit corrections

Base: build 27, `ff2a718d521505b877af77505af7938fe8bf9fae`. Read-only control passes left A02, A11 and A12–A18 open. The earlier A01–A11 ledger remains historical evidence.

| ID | Source correction | Regression / remaining gate |
| --- | --- | --- |
| A02 | Ubuntu admission reuses a complete successful main run on the exact SHA with verified unexpired artifacts; records original run ID; excludes current run, PRs, foreign/expired results. | Offline candidate test passed. Live GitHub admission/promotion pending. |
| A11 | Pre-admit editor surfaces, close obsolete topology and changed zone windows before creating new surfaces, precompute drop strip set and reserve count/area. | Previous budget assertions retained; mixed-scale transitions and actual WindowServer/RSS pending. No claim about deferred compositor allocations. |
| A12 | build-app uses install-state exclusive move and rollback, identity-checks final bundle, no recursive stage removal. | Seven shared rollback tests passed; Darwin exclusive rename and actual shell/signature failure tests pending. Prior bundles/stages intentionally retained. |
| A13 | Common archive binds source inode, birth time, link count and data to verified destination; changed source refuses move. | Same-byte replacement inside archive authorization regression source. |
| A14 | Legacy registration binds original published identity before and after bootstrap; uncertain outcome disables further changes. | Existing identity/unlink tests retained; native launchd mutation/permission tests pending. |
| A15 | Capture exact export baseline, explicitly confirm replacement of existing file, recheck captured bytes/identity and absence before staging and publication. | New absent-target appearance and identical-byte independent replacement fixtures. |
| A16 | Flush journal file, parent directory and state-directory entry, request F_FULLFSYNC, refuse failed flush before dispatch. Flush committed Undo/group endpoints before retiring journal; preserve/re-establish evidence if retirement fails. | Inject failed journal flush; no coordinate dispatch, active journal retained. Real APFS/virtualized runner behavior and power-loss experiments pending. |
| A17 | Test-only simulated writer uses same executor admission, pre/postflight and recovery with isolated files; no live AppleEvents. | New two-item partial failure and recovery, failed journal flush, same-name replacement and repeated recovery. Swift fixtures not executed. |
| A18 | Read-only full preflight, per-item compile/identity/topology/Finder/journal-version check before individual write, post-item identity check, settled full endpoint verification; outer worker deadline remains bounded. | Simulated replacement between writes, compile-only script variants and native performance/partial-failure checks. No system-level atomic CAS with Finder; individual AppleEvents can still race. |

## Evidence

- 14 applicable offline Python tests executed successfully: 7 promotion/reuse and 7 rollback; one Darwin-specific test skipped on Linux. All five Python file Git blob hashes matched the repository revision.
- No remote CI, release or native acceptance executed during this correction pass. Last green hosted result is build 24 only: [run 48856306867](https://github.com/lgg/DesktopZones/actions/runs/48856306867), line/function/region coverage 43.67/50.26/43.88%.
- New Swift and AppleScript fixtures are source-only until actual macOS verification. Review native flush semantics, throughput, memory, remaining synchronous I/O and real Finder/AX behavior. See [native acceptance](native-validation.md).
- Existing safe-failure checks were retained. No claim of power-loss immunity, external-process CAS, or verified native Quick Hide. The extra release-confirmation gate at this historical checkpoint was superseded by the current explicit publication policy.

