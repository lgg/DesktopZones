# Build 33 — transaction code-quality follow-up

Base: `6736bfd27fba7a910d137f46d55bdf4a2b0b4f8b` (Build 32).

| Finding | Severity | Correction |
| --- | --- | --- |
| Q07 | Medium | Prepared group endpoint ownership continuity. |
| Q08 | Medium | Undo and recovery journal identity continuity during transactions. |
| Q09 | Medium | Verify committed endpoint identities before journal retirement. |

Build 33 corrects Q07: prepared group transitions retain owned endpoint identity through staging, worker authorization, publication and removal. Q08 binds active Undo identity from transaction entry through replacement/quarantine/completion and captures recovery journal identity before asynchronous work. Q09 verifies committed Undo/group identities before and after durability synchronization and during journal archive; a late mismatch retains or re-establishes the journal. Swift regression sources cover same-byte group replacement/removal, Undo substitution and group substitution during flush. No native test, build, hosted CI or release executed. Cross-process confirmation before transaction entry still uses existing byte-based APIs; no filesystem CAS is claimed.

Scope: targeted review of FinderWorker transport, group transitions, apply/Undo/recovery and archive boundaries. Worker transport was reviewed; no worker source changes were justified. Standalone group capture and UI confirmation APIs still compare bytes before transaction admission. Existing Q01–Q06 and regression assertions retained. Native timing and memory effects remain unmeasured.
