# DesktopZones 0.7.3 build 29 — control-audit follow-up

Base: build 28, `3497e01ad3e15c6fbb4fe533540e172ef1c74c3b`. The read-only audit found four remaining gaps in A02, A14, A16 and A17. Build 29 supersedes build 28 for final verification; neither inherits the green build 24 result.

| ID | Source correction | Regression source |
| --- | --- | --- |
| A02 | Unavailable candidate evidence is logged and skipped; a failure of optional global reuse lookup emits no reuse ID and falls back to fresh verification. Existing SHA/job/artifact admission remains strict. | Unavailable newest candidate with older verified candidate, all candidates unavailable, and real CLI entry point under simulated API outage. |
| A14 | After dispatch of bootstrap or bootout, any error in process status, identity validation, corroboration or cleanup locks further legacy changes until restart. | Inject bootout transport, substitute a same-byte independent plist, assert that it survives and a second invocation cannot dispatch. |
| A16 | Capture exact published/recovery file version before synchronization, verify afterwards, retain the token through parent authorization and worker request, verify before and after the batch and at each live item. Bind journal retirement to the same token through backup rotation. | Same-byte substitution during journal flush and recovery flush; exact version Codable round trip; no write on refused authorization. |
| A17 | The simulated writer rechecks cancellation, authorization, Finder, topology and identity immediately after each item just as production does. Synchronization dependency covers recovery and committed endpoint/journal retirement. | Post-write identity replacement stops the batch; failed retirement restores an active journal, and subsequent recovery checks exact endpoints. |

## Final targeted static audit closure

The Build 29 targeted control audit confirmed A02, A14, A16 and A17 production corrections by source inspection. Its sole remaining low-severity finding was a false-positive risk in the retirement fixture. The fixture now requires a unique injected error at the absent post-archive endpoint, both coordinate writes at target positions, the exact published Undo digest/document, preserved archive bytes, and exact recovery of original coordinates and prior Undo/journal state. No production source changed. Static audit cycle closed at owner direction; this is not a new clean repository-wide audit or proof of native behavior. Swift fixture execution and final exact-SHA hosted verification remain pending.

## Verification boundaries

- Eight offline promotion/reuse Python tests passed on Linux (`python3 scripts/test-promotion.py -v`). Exact Git blob IDs verified: reuse-ci.py `751dc86feb2e2ec6d6d82bc360e6eb6ca6a49765`, test-promotion.py `0631113f2eb2c410d2b759762f448282e7a8a763`, verify-promotion.py `748ba1f325bb3895c3c26aee5879a7959cca76ca`. Installer tests unchanged and not rerun in this pass.

- No remote CI, release, or native acceptance was run. New Swift sources and native tests are not verified as passing. See [native acceptance](native-validation.md).
- Existing Build 28 regression sources are retained. The final gate is both hosted macOS architectures on exact Build 29 SHA, then separate native verification. No filesystem compare-and-swap or power-loss immunity is claimed; Finder AppleEvents can still race non-cooperating processes.
- Build 24's historical hosted coverage is 43.67% lines / 50.26% functions / 43.88% regions; current coverage is unknown.
