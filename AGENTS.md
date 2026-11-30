# Agent rules

Read [ROADMAP.md](ROADMAP.md) and [Issue #1](https://github.com/lgg/DesktopZones/issues/1) before working.

- CI freeze: no Actions, hosted/self-hosted runners, workflows, builds or test execution until the owner explicitly authorizes final validation. Write tests but do not claim they pass.
- Work on implementation in a separate branch; do not merge unvalidated code or publish releases.
- Preserve native Finder files and settings; no hidden file moves or deletes. Prefer public APIs, opt-in permissions, recoverable atomic state.
- Keep roadmap and implementation status honest; do not mark acceptance complete before native verification.
- Upstream has no explicit license. Preserve attribution; do not add a license on behalf of the upstream author or publish modified binaries without permission.
