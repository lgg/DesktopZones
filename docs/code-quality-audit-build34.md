# Build 34 — confirmation and membership follow-up

Base: `949665c87c3ee544d296031a7ea0990b63f8f714` (Build 33).

| Finding | Severity | Correction |
| --- | --- | --- |
| Q10 | Medium | Standalone membership and planning baselines retain exact endpoint identity. |
| Q11 | Medium | Bind interactive Undo/recovery/archive consent to confirmed endpoint versions. |

Build 34 corrects Q10: standalone group capture, rule planning, explicit drops and native drag baselines retain the endpoint path, owned version and exact bytes from confirmation through publication (including no-op checks). Q11 binds interactive Undo, recovery and archive confirmations to exact Undo/journal identities and, when applicable, the current group endpoint. Shared endpoint capture reads the payload once and checks identity around it; existing publication checks remain. New regression sources cover stale and late group replacements, wrong-store absence, stale Undo/recovery/archive consent. No native test, build, hosted CI or release executed; no OS-level compare-and-swap is claimed. Byte-based executor APIs remain for direct programmatic operations/tests; interactive production entry points use typed confirmations.

Scope: targeted review of membership state, controller confirmations and transaction admission. Q01–Q09 retained. No full repository-wide re-review or measured performance improvement; native UI and timing verification remain pending.

Shared endpoint capture is also reused by profile catalog and prepared membership transitions; layout validation uses the same optional endpoint identity helper. Stale Undo quarantine rechecks pending absence and the original confirmation. Added a combined Undo group-substitution fixture. These changes reduce duplicate payload reads at capture; throughput has not been measured.
