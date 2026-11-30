# Native Quick Hide: feasibility and constraints

Status: research only; not a new native implementation. No commands were run on macOS, no settings were changed, and no CI was started.

## Candidate approaches
- Finder CreateDesktop preference and Finder relaunch: commonly used by scripts, but restarting Finder is unsuitable for an ordinary double-click gesture. The persistent preference can also survive app termination.
- WindowManager StandardHideDesktopIcons (Desktop & Dock / Show Items): an independent QuietDesk experiment reports live application without Finder restart on macOS 26.6.2, but also documents that Show Desktop temporarily reveals items again and that no reliable notification was observed for that transition. This is not a documented temporary-hiding API, and results are not a compatibility guarantee.
- Private WindowServer/Dock interfaces and modifying Finder windows: not chosen. They are unsupported and can change across macOS updates.
- Current app-owned cover windows: no persistent change to Finder or WindowManager, disappear with the app, but cannot reproduce arbitrary live/dynamic wallpaper and still need hardware verification.

## Decision for the code-first phase
Keep the current safe default. Do not silently write system settings or add a background helper merely to support an undocumented switch. If native hiding is later approved, require explicit opt-in, exact original-value journal (including absent keys), external-change detection, bounded restore/watchdog design, ownership validation, rollback on permission/verification failure and hardware tests for different OS versions, Spaces, Stage Manager and display topologies. A system preference write is not crash-atomic with its journal. The no-wallpaper-mask requirement is unresolved, not completed.

## References
- Apple NSWorkspace documentation: https://developer.apple.com/documentation/appkit/nsworkspace
- Apple Desktop & Dock settings: https://support.apple.com/guide/mac-help/mchlp1119/mac
- Independent experiments: https://github.com/AlexToumayan/quietdesk/blob/main/experiments/README.md
- Finder preference reference: https://macos.readthedocs.io/en/latest/api.html

The external experiments are evidence of possible behavior on one tested machine, not results from this project; no code was copied from them.

## Additional comparison
- [Mica](https://github.com/Vedant-29/mica) also reports using WindowManager settings rather than covering wallpaper. This is corroborating implementation evidence, not a documented transient API or a guarantee of crash recovery.
- QuietDesk's own experiment reports approximately two seconds for hiding, and Show Desktop can reveal items despite the setting. Native Quick Hide still requires measuring preference propagation, hidden-state gesture delivery and external-change behavior on a Mac. The app must not silently overwrite an externally changed preference or claim live restoration is guaranteed.

## Read-only probe
After the owner authorizes native validation, run `swift scripts/probe-native-quick-hide.swift` before and after **manually** toggling Desktop & Dock → Show Items on Desktop, and during Show Desktop/Stage Manager on each display. Record the original preference state first; restore it using System Settings after the experiment. The probe reports explicit current-user values (including absent keys), Finder desktop-layer window counts and AX role at the pointer; it does not change state or identify files. A missing window or AX role is evidence for investigation, not proof that all icons are hidden. The probe now prints Finder and WindowManager desktop-layer window order per display, plus a possible Dock reveal window (layer 18, undocumented). The QuietDesk experiment found that Finder windows remained present while WindowManager added a window above them, so the Finder count alone is insufficient. Neither the probe nor the app writes the system preference. The same probe can be repeated after Finder relaunch, switching Spaces, sleep/wake and permission revocation.

## Native view-options context
Finder's scripting dictionary exposes desktop icon size, label size, position, item info and arrangement (https://github.com/ali-rantakari/trash/blob/master/Finder.sdef). These properties are now read for coordinate planning; actual icon footprints and coordinate anchors are still empirical. The QuietDesk experiments also warn that sorting and `.DS_Store` positions can be stale. Do not substitute `.DS_Store` coordinates for the live Finder scan.
