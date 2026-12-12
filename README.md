<p align="center">
  <img src="Resources/AppIcon.svg" alt="DesktopZones app icon" width="144"/>
</p>

<h1 align="center">DesktopZones</h1>

<p align="center">
  <strong>Your desktop. Your zones.</strong><br/>
  A native macOS desktop organizer inspired by Fences.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-13%2B-2469a6" alt="macOS 13 or later (deployment target)"/>
  <img src="https://img.shields.io/badge/Swift-6.1%2B-F05138" alt="Swift 6.1 or later"/>
  <img src="https://img.shields.io/badge/AppKit-native-555" alt="Native AppKit"/>
  <img src="https://img.shields.io/badge/status-development%20preview-orange" alt="Development preview"/>
</p>

<p align="center">
  <a href="#features">Features</a> ·
  <a href="#getting-started">Getting started</a> ·
  <a href="#usage">Usage</a> ·
  <a href="#project-status">Status</a> ·
  <a href="ROADMAP.md">Roadmap</a> ·
  <a href="https://github.com/lgg/DesktopZones/issues">Issues</a>
</p>

---

DesktopZones brings structure to the macOS desktop without replacing Finder. Create customizable glass panels for projects, documents, shortcuts and other desktop items. Keep the desktop familiar while making your workspace easier to navigate.

The app lives in the menu bar and uses real Finder desktop icons, rather than a separate file manager. This fork extends the original Desktop Zones with multiple displays, layout profiles and optional icon organization.

## Features

The following capabilities are implemented in the current development source; native validation of the latest revision is pending.

| Feature | Description |
| --- | --- |
| **Desktop zones** | Create, name, move, resize and collapse panels. Lock the layout for normal Finder interaction. |
| **Multi-display layouts** | Assign zones to displays, preserve disconnected-display layouts and use independent wallpaper snapshots. |
| **Glass appearance** | Customize native or wallpaper-based glass, transparency, blur and edge highlights. |
| **Layout profiles** | Save named layouts for display configurations, import and export layouts, and optionally restore matching profiles. |
| **Finder integration** | Preview zone membership, arrange real desktop icons, remember groups and reflow icons when resizing zones. |
| **Organization rules** | Route items by file type and exclusions, with optional session-only automatic organization. |
| **Drag and drop** | Use normal Finder dragging; optional tracking remembers confirmed membership changes. Explicit drop targets preview icon rearrangements. |
| **Quick Hide (experimental)** | Hide zone panels or temporarily cover desktop icons using menu controls, an optional shortcut or a desktop double-click. |
| **General settings** | Launch at login, English and Russian UI, configurable gestures and diagnostics. |

### Designed to preserve your files

Finder organization is opt-in. The application is designed to change desktop icon coordinates and local membership records, not move, rename or delete files. Coordinate changes use preview, verification, Undo and a recovery journal. Normal locked zone bodies pass mouse input through to Finder; optional drop targets occupy only dedicated areas.

Finder Automation is required for icon organization. Accessibility is needed for optional desktop gesture and drag observation. Automatic organization is separately enabled for the current session.

## Getting started

> **Development preview:** 0.7.3 Build 37 passed [hosted CI on Apple Silicon and Intel](https://github.com/lgg/DesktopZones/actions/runs/48917735493). Build 43 failed compilation on both architectures in [CI 48925431474](https://github.com/lgg/DesktopZones/actions/runs/48925431474). Build 44 passed [hosted CI on both architectures](https://github.com/lgg/DesktopZones/actions/runs/48926171265) at `8949843` and is now available as [v0.7.3 (Build 44)](https://github.com/lgg/DesktopZones/releases/tag/v0.7.3). Node.js 24 checkout passed the release-promotion job; the next normal build uses the updated upload action. Native acceptance on a real Mac remains pending. See [current status](docs/current-status.md), [release notes](RELEASE_NOTES.md) and [available fork releases](https://github.com/lgg/DesktopZones/releases). The upstream 0.7.0 release is not a build of this fork.

### Hosted CI

The **macOS CI and packages** workflow runs the full self-test and package verification on standard GitHub-hosted macOS 15 Apple Silicon and Intel runners. Pull requests retain checks; ordinary main pushes do not trigger builds. Explicitly dispatch the final main revision once when authorized, or update `.github/ci-request` in the final verification commit when dispatch is unavailable; the resulting architecture-specific ZIP, DMG and SHA-256 files remain available as artifacts for seven days. No native Finder interaction is claimed from CI.

To publish a verified release, use the separate [Publish verified macOS release workflow](https://github.com/lgg/DesktopZones/actions/workflows/publish-preview.yml) with the successful run ID and its exact source SHA when publication is explicitly requested. Alternatively update `.github/release-request` on main with those two values. No additional confirmation input is required; workflow-only or documentation changes do not force rebuilding verified application sources. It promotes existing artifacts without rebuilding and refuses missing provenance or SHA-256 digests. The published tag identifies the verified source, not a newer untested commit. Normal releases are marked latest; [Latest release](https://github.com/lgg/DesktopZones/releases/latest) resolves to the current published version. See [promotion instructions](docs/hosted-ci-audit.md#preview-promotion). Builds are ad-hoc signed, not notarized.

### Requirements

- macOS 13 or later (declared deployment target; not a verified compatibility matrix).
- Swift 6.1 or later and Apple Command Line Tools or Xcode for a local build.
- Hosted builds passed on macOS 15 for both architectures at Build 44; the later workflow maintenance is not covered by that run. Physical-Mac acceptance and compatibility across other macOS versions remain incomplete.

### Build from source

For developers evaluating the current source on a Mac:

```sh
git clone https://github.com/lgg/DesktopZones.git
cd DesktopZones
./scripts/run-tests.sh
./scripts/build-app.sh
```

The locally signed app bundle is created at `.build/app-bundle/Desktop Zones.app`. To install it into your user Applications folder, quit any running Desktop Zones instance first:

```sh
./scripts/install-app.sh
open "$HOME/Applications/Desktop Zones.app"
```

The installer stages and verifies the bundle before replacing an existing installation and retains a rollback copy. Local builds are ad-hoc signed, not Developer ID signed or notarized.

## Usage

1. Open **Desktop Zones** from the macOS menu bar.
2. Choose **Edit Layout**, then **Add Zone** or **Add Zone on Display**.
3. Drag a zone to move it, resize it with its handle, or use its context menu for zone settings.
4. Choose **Lock Layout** to return to regular Finder interaction.
5. Adjust the glass style in **Appearance…**, or manage preferences in **General Settings…**.

To organize desktop icons, enable Finder integration under **File Organization (Experimental)** and grant Automation access. Turn off Finder Stacks and set Sort By to None (including Snap to Grid). Start with **Preview Zone Membership…** before arranging icons. Multi-display Finder writes require a separate experimental opt-in; automatic organization is limited to one display.

Quick Hide can be enabled in the menu or settings. The current mechanism uses temporary visual covers, not native Finder icon visibility. Dynamic or unavailable wallpapers may prevent hiding unless the optional solid cover is enabled. It is not a privacy feature.

Layouts, saved groups and recovery data are stored locally under `~/Library/Application Support/DesktopZones`. Appearance and general settings use macOS preferences. Avoid running upstream and fork builds against the same configuration simultaneously. Routine backups rotate among eight slots per category; unresolved recovery evidence and historical files are retained. See [retention and native checks](docs/native-validation.md#build-26--backup-identity-and-cancelled-watcher-restart).

## Project status

| Area | Status |
| --- | --- |
| Fork source | Current development preview on the default branch |
| Local build and self-tests | Passed at [`12595a8`](https://github.com/lgg/DesktopZones/commit/12595a8904be499b51ffb2854299b351c106b6a2) on arm64 macOS 26.6.2 with Swift 6.3.3; subsequent source changes require a rerun |
| Quick Hide | Menu cover and restoration observed on that earlier build; desktop double-click hiding failed. A source correction is pending verification |
| Native icon hiding | Not implemented; safe native visibility and unchanged dynamic wallpaper remain unresolved |
| Native acceptance | Finder dragging, zone editing, mixed displays, permissions and interrupted operations still require real-Mac checks |
| Releases | [Hosted-CI preview packages](https://github.com/lgg/DesktopZones/releases); native acceptance remains pending |

See the [0.7.2 reliability audit](docs/reliability-audit-0.7.2.md), the [current technical status](docs/current-status.md), [native validation checklist](docs/native-validation.md) and [roadmap](ROADMAP.md) for details. Report reproducible problems through [GitHub Issues](https://github.com/lgg/DesktopZones/issues), including your macOS version and display configuration.

## Credits

DesktopZones is a development fork of [Desktop Zones Native](https://github.com/wrj525315338-source/DesktopZones) by the upstream author. Original upstream documentation and release history are retained for attribution.


## Documentation

- [Russian user guide](USER_GUIDE.ru.md) — fork usage.
- [Chinese user guide](USER_GUIDE.zh-CN.md) — historical upstream usage.
- [Upstream release notes](RELEASE_NOTES.md) — historical releases, not fork releases.
- [Development documentation](docs/current-status.md) — implementation status and validation evidence.

## Build 29 reliability and resource limits

See the [build 29 follow-up ledger](docs/audit-ledger-build29.md) for exact journal-version continuity, uncertain login state, CI reuse fallback and expanded failure fixtures.

See [the control-audit ledger](docs/audit-ledger-build28.md) and [the previous ledger](docs/audit-ledger-build27.md). Admission checks editor surfaces before creation and locked surfaces before rendering, with 128 million backing pixels and 256 owned windows, including padding and reserved drop strips. Old topology and obsolete zone/strip surfaces are retired before replacement. If locked presentation exceeds the estimate, the saved layout remains editable provided the editors themselves fit. No actual WindowServer/RSS limit is asserted.

Both local bundle build and installation require Python 3 for exclusive, identity-checked moves and rollback. Failed or uncertain staging paths and prior bundles are retained for review; a successful repeat build may leave a previous bundle in its staging directory. Review before deleting. Export confirms the captured destination version separately before replacing an existing file.

Finder writes require successful journal/file/directory flushes, and recheck each object's identity just before individual dispatch. The bounded worker verifies all endpoints after settling. These are source corrections, not proof of atomic Finder writes, power-loss survival, or native throughput. A successful main run with verified unexpired packages for the exact SHA is reused rather than rerun; promotion uses the original run ID.
