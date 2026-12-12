# DesktopZones 0.7.3 build 27 — consolidated audit ledger

Base: build 26, `99f6132031f777d5b1785d4ea1bbe68371d046df`. Four independent read-only passes accumulated A01–A11. Build 27 does not inherit build 24 CI.

| ID | Source correction | Regression / remaining gate |
|---|---|---|
| A01 | Verify staged inode, birth time, stable mode/owner/link/size/mtime and exact bytes after rename. | Same-byte independent replacement fixture. No OS-level CAS. |
| A02 | Remove main push trigger; retain PR checks and explicit final main dispatch; separate promotion. | Static workflow review. Cross-SHA PR reuse is not implemented; never relabel PR artifacts as exact-main evidence. |
| A03 | Group commit uses publication's exact baseline check and identity-aware final verification; absence check retained. Archive uses its own exact source/destination checks without redundant preliminary read. | Existing transition/recovery fixtures retained; latency pending. |
| A04 | Capture owned single-link version before launchctl, recheck after awaits, unlink only that file. | Same-byte replacement, hard link and substituted directory fixtures; real launchd pending. |
| A05 | Collapsed zones use shared global left-event and cover-release admission, including strict final release. | Queued click fixture; native event delivery pending. |
| A06 | Exclusive identity-checked installer move and rollback of owned failed bundle; preserve uncertainty. | Seven offline rollback tests passed; Darwin exclusive rename and real codesign/INT/TERM pending. |
| A07 | Precompute first matching active-zone rule index, cache clearance per target, cap diagnostics to 64 examples plus remaining count. | Maximum rule matrix and unmatched 4096-item fixture; previous priority/exclusion/saved membership checks retained. |
| A08 | Seven dynamic confirmation strings localized with count templates. | Both locales and five counts; no claim of complete localization of all diagnostics. |
| A09 | Observe actual late process exit; retire only matching undrained Session and clean owned directory without another run. | Exit observer and cleanup fixture; real timeout/grace and cross-run races pending native execution. |
| A10 | Check generation, authorization and cancellation before interpreting either success or failure. | Inject cancelled/revoked/current restart faults. |
| A11 | Estimate 128,000,000 backing pixels and 256 buffered windows including editors, padding and potential strips; omit locked presentation on refusal, retain editing and menu warning. | Mixed scale, overlap and count fixtures; actual WindowServer/RSS pending. |

## Validation evidence

- Local exact Git blobs: install-state.py `0606dc54b37647b8defba92fb9f1457f35aad043`, test-install-state.py `2351a03a14fd500aac73cc333b7dc6d6bd9c2dd7`, verify-promotion.py `748ba1f325bb3895c3c26aee5879a7959cca76ca`, test-promotion.py `e8ec5c791bf9a283b5102cffa6ac70c80b14f5fa`.
- Linux Python: 7/7 applicable installer and 6/6 promotion tests passed. One Darwin-exclusive rename fixture is platform-gated and will run on macOS. No remote CI, release or native Swift compilation was performed.
- Historical successful hosted run [48856306867](https://github.com/lgg/DesktopZones/actions/runs/48856306867) is build 24 only; line/function/region coverage 43.67/50.26/43.88%. Current coverage unknown.
- Previous generation, Finder, AX, profile, watcher, layout, journal, backup, promotion and package checks retained. New Swift source fixtures not yet executed.
- Remaining: final hosted macOS CI on both architectures, native acceptance and latency, installer fault injection, live promotion (the extra confirmation requirement was subsequently superseded). Large-controller decomposition/retention UI remain separate roadmap work. See native-validation.md and Issues #1/#3.
