# Build 30 — code-quality follow-up

Base: `9cc0b761211d23409caa532b54c9b586601f5a3b` (Build 29).

## Q01 — medium: stale profile catalog authorization

Build 30 addresses code-quality finding Q01: bind named layout profile catalog consent to the exact owned file version as well as serialized bytes, across synchronous/asynchronous capture, no-op verification, staging and final publication. Same-byte replacement and replacement during the final context callback now fail closed; existing backups and assertions are retained. The Swift regression source exercises stale no-op, stale removal and late replacement and verifies preservation of the independent file. No native test, build, hosted CI or release executed; final verification must use the exact Build 30 revision.

## Scope and limitations

Targeted source review of state storage, profile transactions, display/geometry helpers, appearance, drag admission and gesture policy. This is not a new exhaustive audit of the full application or confirmation of native behavior. Existing Build 29 audit history is retained; only the newly confirmed defect is reopened and corrected. No filesystem atomic compare-and-swap is claimed.
