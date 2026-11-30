# Code-first implementation status

## First source pass — not built or tested
- Per-display zone assignment using Core Graphics display UUIDs; migration from legacy unassigned zones.
- Per-display editor windows and cached wallpaper snapshots; zones for disconnected displays remain stored.
- Menu action to hide/show zone panels (Finder icons are **not** hidden yet).
- Guard Finder organization writes to single-display sessions until coordinate mapping is validated.
- Optional zone name storage and rename model method; title UI not implemented yet.

## Remaining
- True Quick Hide: safe desktop-only double-click detection and Finder icon visibility mechanism; no undocumented persistent preference change without recovery.
- Real-world multi-display validation, cross-display drag, multi-display Finder coordinate mapping, stable membership and profiles.
- Remaining roadmap items, tests, static audit. Native build, test execution and CI are explicitly frozen.
- Upstream licensing unresolved; no distribution or release.

All changes are uncompiled and unverified on macOS. No CI or runners were invoked.
