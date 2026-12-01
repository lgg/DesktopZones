# Native Quick Hide: feasibility and constraints

Status: read-only diagnostics and a pure recovery-decision model; not an enabled native implementation. No commands were run on macOS, no settings were changed, and no CI was started.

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

## Source-only recovery preparation
`NativeQuickHidePolicy.swift` models the exact current-user any-host, current-host and effective values, distinguishing absent/false/true and rejecting non-boolean or conflicting values. Diagnostics displays these read-only values. The intent model is Codable so a future explicitly enabled backend can persist the pre-change baseline, but this pass does not create that journal or mutate preferences. A user who already hid icons is not treated as an app-owned hide. On interrupted operation, exact original state requires no write; an exact expected hidden endpoint is only a candidate for an explicitly confirmed restore of the original value or absence; anything else is a conflict. An identical external write cannot be detected from preference equality alone. A preference is not evidence that icons are actually hidden. This policy must be validated together with visibility propagation, Show Desktop, lifecycle and restore semantics before any system mutation adapter is connected.

## Diagnostic evidence and journal storage
A pure per-display classifier now distinguishes Finder ahead of the candidate, a complete opaque WindowManager candidate ahead of Finder, an undocumented Dock reveal candidate, and inconclusive evidence. The app diagnostics report only those categories, not window IDs/names or screenshots. This is intentionally a heuristic, not verified icon visibility. A native intent journal store can exclusively publish exact original values and retire only after the original preference is observed and the journal matches; test fixtures use synthetic preferences only. Production only reads journal status. No system preference writer, background watchdog, or native backend is enabled; real propagation and restoration are still blocking.

## Bounded transition timeline (read-only)
The independent QuietDesk E1/E8 experiment on macOS 26.6.2 recorded a new WindowManager candidate on the built-in display only, despite two Finder desktop windows. Do not extrapolate that capture to guaranteed hiding on both displays. The E14 experiment also observed Finder items becoming visible during Show Desktop. Source: https://github.com/AlexToumayan/quietdesk/blob/main/experiments/README.md .

After native validation is authorized, run `swift scripts/probe-native-quick-hide.swift --watch-seconds 30` in Terminal; manually toggle the desktop setting in System Settings, observe each display, invoke and dismiss Show Desktop, then restore the original setting. The probe samples ordered system candidates approximately four times per second, logs changes and occasional heartbeats, and reports Finder/display identity changes without printing their IDs. It includes the effective preference value and candidate alpha; preference reads may be cached and window metadata is only evidence, never verified visibility. Record independent per-display visibility and latency. It does not write preferences or use a private trigger. Ambiguous display topology or inconsistent preference values must block any future native write authorization.

## Conditional transition session (source only)
The new NativeHideTransitionSession models a journal-bound prepare/hide/verify/restore/retire sequence, monotonic bounded deadlines, separate explicit hide/restore requests, stable Finder PID and exact display topology, and independent visibility observations for every display. The adapter contract deliberately does not convert window-list candidates into verified visibility. A partial hide, deadline expiry, reveal, changed journal or environment requires recovery rather than an automatic retry. Requests contain the expected preference and exact journal bytes; they are not mutations. The type has no live caller, preference writer or watchdog. Restart recovery still requires manual confirmation and the existing exact intent journal. Test sources cover synthetic transitions only and have not been executed.

## One-shot dispatch boundary
The conditional session now separates issuance from consumption of a request. The prospective adapter must serialize one session, consume the exact unique request with a fresh observation immediately before a write, and never write from a copied/stale request. Hide consumption requires every display still independently visible. Requests have lower and upper monotonic time bounds. An external endpoint reached before consumption, a restored session, or an invalidated environment cannot authorize overwriting a subsequent independent hide. Consumption is only authorization, not evidence that a write actually succeeded; this remains a pure model, without a system mutation adapter or cross-process atomicity.

## Manual journal review UI
A pending native-hide journal now appears in the status menu. The app does not create one in production or write the WindowManager preference. A user can compare the original/current tuples and confirm icons are visible on every display before the exact-original journal is archived. Hidden, conflicting or unreadable records are retained. The UI is manual evidence, not an independent machine visibility detector or automatic recovery backend. Native behavior has not been executed.
