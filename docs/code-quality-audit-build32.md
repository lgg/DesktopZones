# Build 32 — code-quality follow-up

Base: `f7499fbec5a61ab36a6681bd0b8c3f27f5c60923` (Build 31).

| Finding | Severity | Correction |
| --- | --- | --- |
| Q05 | Medium | Main layout file identity continuity, including read-only acceptance and late publication. |
| Q06 | Low | Stale deferred export cannot present an overwrite prompt; shared profile error reporting. |

Build 32 corrects Q05: the main layout baseline retains the exact owned file version and bytes from initial read through synchronous save, background save, layout replacement, corrupt backup and read-only Finder admission. Same-byte independent replacements fail closed; verified publication supplies the new identity. Q06 checks the original manual-consent generation before a queued export task may open an overwrite confirmation, and consolidates profile save/removal error handling into the existing layout error reporter. New regression sources exercise four layout identity paths. Native execution and final CI remain pending; no OS-level compare-and-swap is claimed.

Scope: targeted review of AppDelegate lifecycle, profile/import/export commands, deferred tasks, termination, main layout persistence and existing tests. Prior Q01–Q04 changes retained. No full repository-wide re-review, native memory measurement, CI or release.
