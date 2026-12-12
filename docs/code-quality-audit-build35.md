# Build 35 — final watcher follow-up

Base: `89c8cb2f2cdd5c8112e3fb74464796f28b9e48a5` (Build 34).

| Finding | Severity | Correction |
| --- | --- | --- |
| Q12 | Medium | Shared live endpoint revalidation for initial and repeated watch admission. |

Build 35 closes Q12: initial and repeated watcher startup share live alias/root/revision validation after asynchronous reads. Initial drift, cancellation, revocation or read failure stops the unadmitted watch; repeated same-root drift schedules observation without falsely reporting success, including when a fresh read differs from the installed baseline. Prior Q01–Q11 source corrections retained. New Swift fixtures inject revision/alias/root substitution, cancellation, revocation and failure before initial baseline publication, then verify explicit fresh startup. No hosted CI, native tests, build or release executed.

Scope: targeted Q12 remediation and review of watcher admission, generation cancellation, pending observation, and existing Q02 fixtures. Source-level closure only; exact-SHA hosted CI and native acceptance remain separate gates. No further generic audit loop is planned unless concrete evidence justifies one.
