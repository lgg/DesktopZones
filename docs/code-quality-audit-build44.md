# Build 44 — confirmed CI compiler correction

Build 43 [run 48925431474](https://github.com/lgg/DesktopZones/actions/runs/48925431474) at `dd19695fd1958f4814f91b64c2c1fa66423f242e`: admission passed, ARM64 Python promotion (8) and installation (11) tests passed, both macOS 15 Swift 6.1.2 jobs failed at PersistentMembershipStore.swift:438:62 with "escaping closure captures non-escaping parameter 'readCurrent'". Swift self-tests, coverage, signatures and packages did not execute. No artifacts. Checkout also emitted a runner-level Node.js 20 deprecation warning, not a Swift compiler warning.

Correction: explicitly declare the capture callback escaping and MainActor-isolated; the local revalidation closure is only used for the current capture and is not stored. No checks, tests, or other runtime logic changed. A minimal equivalent Swift 6 closure pattern type-checked locally on Linux; the actual macOS compilation must be verified by the corrected run. All 937 existing assertion lines retained (test file unchanged). No release authorized.

## Hosted verification result

Build 44 passed [CI 48926171265](https://github.com/lgg/DesktopZones/actions/runs/48926171265) at `894984380e4be3a8e4bca0d296abb945365dfc13` on both macOS 15 architectures: 19 Python tests, Swift self-tests, line/function/region coverage 46.52% / 52.49% / 47.25%, no Swift compiler warnings in the job logs, ZIP/DMG/signature checks and both non-expired artifact sets. This verified application source predates the Node.js 24 workflow-only update (`8ed0c520164906cc4fc2f2ce24a29658256e1054`), which has not been run. Native acceptance remains pending; no release publication.

Artifact IDs: ARM64 `16595387911`, Intel `16595243157`; both expire 2026-12-19. Logs confirm three uploaded files per artifact and matching server-side archive SHA-256 digests. The old upload action emitted DEP0040/DEP0169 warnings; the old checkout/upload runtime deprecation is addressed by the subsequent action upgrade, not verified by this run. No independent artifact archive extraction performed here.

## Build 44 publication result

The verified [v0.7.3 preview release](https://github.com/lgg/DesktopZones/releases/tag/v0.7.3) was published in [promotion run 48927763610](https://github.com/lgg/DesktopZones/actions/runs/48927763610) on 2026-12-12. Its immutable tag points to `894984380e4be3a8e4bca0d296abb945365dfc13` (Build 44). All six assets were validated and uploaded without a new macOS build. The Node.js 24 checkout ran successfully in promotion; the upgraded upload action will run during the next normally required build. Native acceptance is separate.
