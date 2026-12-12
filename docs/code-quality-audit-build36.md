# Build 36 — cross-component identity follow-up

Base: `7b1fab0e29e5a82acc2d23899b0fb9da14401dba` (Build 35).

| Finding | Severity | Correction |
| --- | --- | --- |
| Q13 | Medium | Bind manual Native Hide retirement to exact owned journal endpoint and final context. |
| Q14 | Low | Bind layout import to the exact readable file snapshot. |

Build 36 corrects Q13: the manual Native Hide recovery journal retains its exact owned endpoint identity from creation/read through user confirmation and final archive validation. A same-byte replacement (including one injected during final validation) is preserved instead of archived; the current preference/context is rechecked at the archive boundary. Synthetic transition-model fixtures cannot authorize live retirement. Existing native backend remains diagnostic-only; no system preference writes enabled. Added stale/late substitution regressions and explicit fresh-confirmation success. No native test, build, hosted CI or release executed.

Review: new cross-component static pass over directory watcher, layout and membership storage, Finder transaction/worker admission, app lifecycle, UI and wallpaper/resource paths, login items, installer and promotion workflows. Selected high-risk source regions and complete smaller modules reviewed; not an exhaustive fresh line-by-line audit of every source or every test. Q01–Q12 retained; exact-SHA hosted CI and native acceptance remain separate gates.

Q14 (Low): imported layout source snapshots now retain the descriptor-verified file identity and bytes, and reject same-byte source replacement before or during layout staging. The source remains read-only and may be foreign-owned or hard-linked; owned destination rules are unchanged. Stable read comparison reuses the full identity (including birth time). Regression sources cover stale/late replacement and successful fresh hard-linked input.

Import refusal now has a distinct source-changed error instead of misleading the user into believing the live layout has been locked against writes.

Offline verification on Linux: `python3 test-install-state.py -v` — 7 passed, 1 Darwin-exclusive rename fixture skipped. Both copied files verified against exact Git blob IDs (`0606dc54b37647b8defba92fb9f1457f35aad043`, `2351a03a14fd500aac73cc333b7dc6d6bd9c2dd7`). This does not execute the new Swift fixtures or prove macOS behavior.
