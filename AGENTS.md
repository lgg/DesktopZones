# Agent rules

Read [ROADMAP.md](ROADMAP.md) and [Issue #1](https://github.com/lgg/DesktopZones/issues/1) before working.

## Current CI and release policy — authoritative

- Publish normal GitHub releases by default (not prereleases). Preserve immutable version tags; require the latest API to resolve to the published release and verify all six asset digests. A previously published exact-source release may be corrected by metadata only after comparing every asset against the verified CI packages. Never move a tag, replace assets or rebuild merely to change release status.

- The ordinary CI and promotion workflows do not require a separate distribution/licensing confirmation input, environment variable, secret or approval job. Do not reintroduce the removed gate or interpret old audit notes, issue comments, or previous assistant messages as an active release checklist. The current policy in this section supersedes those historical instructions for the technical workflow.
- An explicit owner publication request triggers promotion of the exact verified run using only `run_id` and `source_sha`; use the already verified packages when only documentation or CI tooling has changed. Preserve provenance, integrity, signature checks and accurate native acceptance status. Do not invent a license, claim third-party rights have been established, or treat a successful CI as legal authorization. Licensing information is distinct from the technical CI result.
- On CI status requests report actual job failures, not a removed confirmation requirement. Keep historical audit and issue comments as historical evidence, not current instructions. Do not create a duplicate CI or release merely to check these policy notes.


- On 2026-12-11 the owner authorized standard GitHub-hosted macOS CI for this public repository. Consolidate code changes before opening a PR; do not use self-hosted or larger runners. Do not claim unexecuted tests pass.
- Work on implementation in a separate branch. The owner authorized consolidation of the existing development source into main on 2026-12-08; main is an unvalidated development preview, not a release. Future merges require owner approval or completed validation. Publish preview releases when requested by the owner after hosted CI passes.
- Preserve native Finder files and settings; no hidden file moves or deletes. Prefer public APIs, opt-in permissions, recoverable atomic state.
- Keep roadmap and implementation status honest; do not mark acceptance complete before native verification.
- Preserve upstream attribution; do not invent a license on behalf of the upstream author.

## Code quality and comment review

- A comment must explain a non-obvious invariant, platform contract, safety boundary or trade-off; it must never substitute for fixing the underlying defect. Review the adjacent executable code and regression tests, not just the prose.
- Do not use TODO/FIXME, fallback, compatibility, timeout, cancellation, retry, or safety comments to conceal unimplemented behavior or unbounded work. If a necessary limitation cannot be eliminated safely, record a concrete GitHub issue with reproduction, impact, owner-visible behavior and measurable acceptance criteria. Do not mark the limitation resolved.
- Do not introduce blocking AppleEvents, filesystem enumeration, subprocess waits, image decoding or CPU-heavy rendering on the AppKit main actor. Existing violations require a tracked migration with native verification. Do not move an API to a background thread contrary to its documented thread contract.
- Preserve transaction authorization, journaling, cancellation and generation checks through refactors. Never silently swallow operational errors, loosen invariants, skip tests, reduce assertions or add `continue-on-error` to obtain green CI.
- Use bounded resource budgets and event-driven work; avoid repeated queries, unbounded queues, unlimited retries and unbounded retention. A timeout is not proof that an external mutation was cancelled.
- Before a release, review the changed code and comments, exercise negative paths, run the full automated suite and report actual coverage and native validation separately. Do not equate compile success with runtime correctness or claim all bugs fixed without evidence.

## Current audit cadence (owner instruction, 2026-12-11)

- Build 24 passed hosted CI at `15ef84e`. The owner requested post-CI audit fixes consolidated without intermediate CI; build 29 supersedes build 28 and is unverified until explicitly dispatched. Retain all assertions and strict Swift checks. During final verification, retry an infrastructure-canceled architecture job on each status check; do not interrupt queued/running jobs or repeat successful architecture jobs. Preview promotion is separate, uses exact verified artifacts, and requires an explicit owner publication request.
- The owner authorized code-only consolidation into the default branch `main` during this cycle. Use a separate working branch and a compare-and-swap fast-forward after reviewing its diff. Do not represent an unbuilt revision as a verified release; the next audit must review the exact merged SHA.
- Recheck authorization generations after every suspension. Test denied and canceled operations by observing state, not just error type. Avoid shared non-Sendable contexts, and do not suppress Swift isolation diagnostics as a shortcut.

- For a multi-endpoint Finder transaction, stage and synchronize replacement payloads before native mutation. Keep the final postflight-to-publication sequence non-suspending; recheck exact staged source and destination identities, preserve uncertain evidence, and never recursively delete an unexpectedly replaced staging path. These rules do not imply an OS-level CAS against unrelated processes.

- Debounced persistence must coalesce actual edits, stage on a bounded worker and revoke stale publication on explicit flush, reset, import or quit. Profile catalog consent binds the exact source bytes and store. Verify changed paths and late cancellation in regression tests; preserve explicit no-op success semantics.

- Explicit layout replacement (reset, import, profile restore) uses one staged publication path. While it is active, ordinary edits and Finder authorization are blocked; the initiating command must revalidate its own consent, topology, source and disk baseline before publication. Cancellation must not discard earlier unsaved edits. Imported documents bind the exact selected source bytes and store; export refuses changed targets. Do not retry cancelled automatic restores in a tight loop.

- Ordinary main push CI is disabled to avoid an automatic repeat after integration. Keep PR checks; explicitly dispatch final main verification or update `.github/ci-request` in the final authorized verification commit if dispatch is unavailable. Never update that marker during intermediate code work. On either main trigger the admission job checks for a successful exact-SHA main run with complete verified unexpired artifacts; if found the macOS matrix is skipped and the original run ID is recorded. Do not retry a successful reuse-only run as a build failure. Never treat a different SHA or a PR artifact as verified main provenance. Promotion consumes exact-main artifacts without rebuilding.
- Locked-window admission accounts for native scale, retained editor surfaces, shadow padding and potential drop strips. Refusal preserves the editable layout and blocks organization against omitted locked panels.

- Build 29 static audit cycle is closed at owner direction after the final A17 test-only hardening. Do not restart broad audit loops absent a concrete defect; the next gate is explicitly authorized exact-SHA hosted verification, followed by separate native acceptance. No CI or release was started by the closure.

- Build 30 supersedes Build 29 for the final hosted gate. Q01 profile catalog identity is fixed at source level; the new Swift regression must execute in the explicitly authorized final CI.

- Build 31 supersedes Build 30 for exact-SHA final verification. Q02–Q04 source corrections are integrated; run new watcher/budget regressions only with explicitly authorized verification.

- Build 32 supersedes Build 31 for exact-SHA final verification. Q05–Q06 source corrections are integrated; run new layout identity regression sources with explicitly authorized verification.

- Build 33 supersedes Build 32 for final verification. Q07–Q09 transaction identity corrections are integrated at source level; run all regression sources with explicitly authorized CI.

- Build 34 supersedes Build 33 for final verification. Q10–Q11 source corrections are integrated; run all regression sources with explicitly authorized CI.

- Build 35 supersedes Build 34 for final verification. Q12 source corrections are integrated; Q01–Q12 source-level audit cycle closed, exact-SHA hosted CI and native acceptance pending. Do not restart generic audits without concrete evidence.

- Build 36 supersedes Build 35 for final verification. Q13–Q14 source corrections are integrated; exact-SHA hosted CI and native acceptance remain pending. No native preference mutation is enabled.

- Build 37 supersedes Build 36 after the confirmed compiler error in CI 48916042371. Preserve exact-SHA final verification and no release publication.

- Build 37 passed both macOS 15 architectures in [CI 48917735493](https://github.com/lgg/DesktopZones/actions/runs/48917735493) at `77bf1be001741145b87e60922725d06c0ce04a01`: 16 Python tests on ARM64, Swift self-tests on both, line/function/region coverage 45.68% / 51.53% / 46.26%, ZIP/DMG/signature validation and two unexpired artifact sets at verification. Build 38 corrects Q15–Q17; new exact-SHA hosted verification and native acceptance remain pending. No CI or publication requested in this change. Preserve original Build 37 artifacts as historical evidence; never label them Build 38.

- Build 39 supersedes Build 38 for exact-SHA verification; bind bundle identifier/signature verification to the admitted directory identity before publication. No CI or publication requested.

- Build 40 supersedes Build 39 for exact-SHA verification. Protect application/worker lease files and legacy login registration from layout export; revalidate asynchronous watcher observations before adoption. No intermediate CI or release.

- Build 41 supersedes Build 40. Identity batches must retain the admitted Desktop root and revision; membership publication must revalidate fresh Finder geometry after staging. No intermediate CI or release.

- Build 42 closes the requested static audit cycle. Q23–Q25 are source-level corrections; do not restart generic audits without concrete evidence. Next gate is explicitly authorized exact-SHA hosted CI on both architectures; native acceptance and publication remain separate.

- Build 43 supersedes Build 42 after targeted Q26 regression review. The static audit remains closed. Run the exact-SHA hosted verification only with explicit authorization; do not restart generic audits.

- Build 44 supersedes Build 43 after CI 48925431474 reported the same Swift closure lifetime error on both architectures. Keep strict Swift checks and all assertions. The owner authorized verification and confirmed-error correction; run the corrected SHA without publication.

- CI action maintenance: use official stable SHA-pinned Node.js 24 actions (checkout v7.0.1 and upload-artifact v7.0.2). Inspect each action's runtime and compatibility when updating; do not globally force a runtime or weaken permissions to hide deprecation warnings. A workflow-only change does not bump the app build number or invalidate an already running job, but must not be represented as exact-SHA verified until tested. No publication.

- Build 44 passed [CI 48926171265](https://github.com/lgg/DesktopZones/actions/runs/48926171265) at `894984380e4be3a8e4bca0d296abb945365dfc13` on both macOS 15 architectures: 19 Python tests, Swift self-tests, line/function/region coverage 46.52% / 52.49% / 47.25%, no Swift compiler warnings in the job logs, ZIP/DMG/signature checks and both non-expired artifact sets. This verified application source predates the Node.js 24 workflow-only update (`8ed0c520164906cc4fc2f2ce24a29658256e1054`), which was not included in that macOS build run. The verified [v0.7.3 preview release](https://github.com/lgg/DesktopZones/releases/tag/v0.7.3) was published in [promotion run 48927763610](https://github.com/lgg/DesktopZones/actions/runs/48927763610) on 2026-12-12. Its immutable tag points to `894984380e4be3a8e4bca0d296abb945365dfc13` (Build 44). All six assets were validated and uploaded without a new macOS build. The Node.js 24 checkout ran successfully in promotion; the upgraded upload action will run during the next normally required build. Native acceptance is separate. Do not rerun successful jobs of run 48926171265. The later workflow-only revision is not covered by this run, but does not require rebuilding already verified unchanged application sources for publication. Native acceptance remains a separate test activity.

- Current release policy (owner instruction 2026-12-12): an explicit request to publish is sufficient to invoke promotion; do not ask for a redundant distribution confirmation or require a separate release-authorization flag. Preserve upstream attribution and do not invent licensing claims. Promote the exact successful application-source run and verify both immutable artifact IDs, digests and tag provenance. Documentation and workflow-only maintenance must not force a repeat macOS build of identical application sources. Manual dispatch accepts run_id and source_sha only; if dispatch is unavailable, update .github/release-request on main with the exact requested run and source SHA. Never update .github/ci-request for promotion. The request marker is the explicit release trigger; ordinary pushes do not publish. Ordinary releases must be published with prerelease=false, draft=false and make_latest=true; retain native acceptance caveats and signature/notarization facts.
