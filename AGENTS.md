# Agent rules

Read [ROADMAP.md](ROADMAP.md) and [Issue #1](https://github.com/lgg/DesktopZones/issues/1) before working.

- On 2026-12-11 the owner authorized standard GitHub-hosted macOS CI for this public repository. Consolidate code changes before opening a PR; do not use self-hosted or larger runners. Do not claim unexecuted tests pass.
- Work on implementation in a separate branch. The owner authorized consolidation of the existing development source into main on 2026-12-08; main is an unvalidated development preview, not a release. Future merges require owner approval or completed validation. Do not publish releases without approval and licensing clearance.
- Preserve native Finder files and settings; no hidden file moves or deletes. Prefer public APIs, opt-in permissions, recoverable atomic state.
- Keep roadmap and implementation status honest; do not mark acceptance complete before native verification.
- Upstream has no explicit license. Preserve attribution; do not add a license on behalf of the upstream author or publish modified binaries without permission.
