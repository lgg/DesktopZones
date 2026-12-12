# Hosted CI follow-up — 2026-12-11

Scope: source inventory and targeted review of Quick Hide gesture admission, desktop watcher, layout profiles, wallpaper rendering, single-instance lock, test harness, signing and packaging. Pattern-based screening of Swift source and self-tests for TODO/FIXME/HACK, skipped tests, silent errors, fallback and unavailable initializers was performed. This is not a complete line-by-line semantic audit of every source file.

## Findings and changes

- The visible desktop gesture already accounts for queued mouse events, but the cover's first down/up used the current left-button mask as though it described the delivered event. Reuse queued-event admission; the first release may precede the next delivered click, while the final restore still requires all buttons released. Check click location and retain the sequence and freshness guards. Add a regression matrix for release admission.
- Bundle creation now uses SwiftPM's reported release executable location rather than assuming a specific build-directory layout.
- Archive verification now extracts the actual ZIP, verifies its code signature and checks the executable, Info.plist and icon against the input bundle. A valid ZIP CRC alone does not establish an installable signed bundle.
- Add standard hosted macOS CI for arm64 and x86_64 with full self-tests and package verification, no tolerated failure or disabled test. Package publication is a separate manual gate; release artifacts originally expired after one day (historical; current retention is seven days).
- Unavailable NSCoder initializers in programmatically constructed views, explicit conservative Finder/AX fallback and fixture cleanup are not by themselves evidence of disabled tests. Review behavior, not comment keywords. Unresolved native Finder icon hiding is documented rather than treated as implemented.

## Remaining verification

Both hosted builds and self-tests passed on attempt 5 of run 48789927124; PR #2 was merged. Real macOS desktop interaction, Accessibility/Automation permission transitions, dynamic wallpaper and mixed monitors require native checks; a hosted runner cannot establish this acceptance. Do not mark the roadmap accepted on the basis of this targeted review.

## Build 24 hosted result and build 25 follow-up

Build 24 passed both architectures at `15ef84e51b5428b5606e423198f56ebf6069ad83`, [run 48856306867 attempt 7](https://github.com/lgg/DesktopZones/actions/runs/48856306867). Both logs reported 43.67% line, 50.26% function, 43.88% region coverage; branch coverage unavailable. Build 25 adds a separate promotion workflow, six offline Python regression tests (all passed locally), profile-drain and directory-size Swift regression sources. No new remote CI or publication was run.

## Preview promotion

1. Run **macOS CI and packages** once on the intended `main` revision after explicit authorization. Require successful ARM64 and Intel jobs and unexpired artifacts (seven-day retention).
2. Record the successful run ID and full source SHA. Do not select an untested newer revision. A different build of the same version cannot overwrite an existing release tag.
3. On explicit owner request, manually dispatch **Publish verified macOS preview** on main with `run_id` and `source_sha`, or commit `.github/release-request` containing those string fields. No additional confirmation field or macOS build is required. The tag is bound to the previously verified source; subsequent documentation/workflow-only commits do not require a rebuild.
4. Promotion checks source workflow, repository, branch, successful architecture jobs/steps, source ancestry, artifact IDs, mandatory origin metadata and SHA-256 digests, and SHA-256 manifests, source version and expected package names. It creates a new immutable tag at the source SHA, uploads a draft, verifies assets, then publishes. A failed operation may retain a tag/draft for manual reconciliation; never move an existing tag or overwrite a published asset. If artifacts expire, the exact source requires fresh authorized verification before it can be promoted.

Actual promotion has not been dispatched. Native acceptance is separate from hosted verification and promotion.

### Promotion integrity follow-up

The promotion verifier now requires a non-duplicated complete job listing, artifact run/branch/commit provenance, the API-reported archive SHA-256 and exact size, and a matching API-reported digest for every draft asset. Missing metadata fails closed. Six local Python tests passed against the exact repository blobs (Git blob hashes verified), including missing digests, mismatched origins, expired artifacts, duplicate jobs, corrupted payloads and unexpected archive paths. Live download and draft creation are still untested; no publication was attempted. Build 25 is unchanged at the application-source level.

## Build 27 CI policy

The main `push` trigger is removed, eliminating automatic duplicate builds after PR integration. PR checks remain; `workflow_dispatch` on main verifies and packages the intended exact revision after owner approval. Do not dispatch again if that exact main revision already has a successful unexpired package run. An already checked PR is not automatically equivalent to a main run: distinct SHA, runner environment and provenance may require verification. Cross-SHA PR artifact reuse is not implemented. Promotion still validates historical successful push runs and newly authorized main dispatch runs without rebuilding.

## Build 28 exact-SHA reuse

The Ubuntu admission job consults the existing promotion verifier for each completed successful main run on the exact SHA and accepts only two verified architecture jobs and available artifacts with origin/digest metadata. It excludes the current run, skipped-matrix reuse runs, expired artifacts, PRs and other SHAs. If accepted, the existing run ID is in the step summary and the macOS matrix is skipped; use that original run ID for promotion. If no eligible result exists, run the usual matrix. API failures fail the admission job rather than automatically consuming macOS runner capacity. Offline test covers mixed candidate evidence; live GitHub dispatch remains untested. No new CI was triggered.

## Build 29 optional reuse failure handling

A candidate whose job/artifact evidence cannot be retrieved is skipped; a failed global reuse lookup emits no reuse ID and logs the reason. The ordinary full architecture matrix remains the safe fallback. No admission rule was relaxed; live workflow behavior awaits explicit final CI.

Eight offline promotion/reuse Python tests passed on Linux (`python3 scripts/test-promotion.py -v`). Exact Git blob IDs verified: reuse-ci.py `751dc86feb2e2ec6d6d82bc360e6eb6ca6a49765`, test-promotion.py `0631113f2eb2c410d2b759762f448282e7a8a763`, verify-promotion.py `748ba1f325bb3895c3c26aee5879a7959cca76ca`. Installer tests unchanged and not rerun in this pass.

## Build 37 hosted result and Build 38 follow-up

Build 37 passed both macOS 15 architectures in [CI 48917735493](https://github.com/lgg/DesktopZones/actions/runs/48917735493) at `77bf1be001741145b87e60922725d06c0ce04a01`: 16 Python tests on ARM64, Swift self-tests on both, line/function/region coverage 45.68% / 51.53% / 46.26%, ZIP/DMG/signature validation and two unexpired artifact sets at verification. Build 38 corrects Q15–Q17; new exact-SHA hosted verification and native acceptance remain pending. No CI or publication requested in this change.
The explicitly changed `.github/ci-request` marker also triggers the main workflow; ordinary main pushes do not. Promotion remains separate and uses immutable exact-SHA artifacts. Node 20 action deprecation remains an informational maintenance item; no dependency or workflow changes in Build 38.

## Build 44 publication result

The verified [v0.7.3 preview release](https://github.com/lgg/DesktopZones/releases/tag/v0.7.3) was published in [promotion run 48927763610](https://github.com/lgg/DesktopZones/actions/runs/48927763610) on 2026-12-12. Its immutable tag points to `894984380e4be3a8e4bca0d296abb945365dfc13` (Build 44). All six assets were validated and uploaded without a new macOS build. The Node.js 24 checkout ran successfully in promotion; the upgraded upload action will run during the next normally required build. Native acceptance is separate.

## Normal release and latest policy

Use the existing promotion workflow filename for normal releases. Verify draft=false, prerelease=false, latest release ID and asset digests. An existing published exact-source release can be marked latest without changing the tag or replacing assets after all six digests match the verified CI packages. No macOS build is required.
