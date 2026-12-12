# Desktop Zones Release Notes

> Fork candidate notes followed by historical upstream release notes. The upstream rollback/permission claims do not describe the current journal-based implementation. See [current fork status](docs/current-status.md) and [audit ledger](docs/static-audit-log.md).

## 0.7.3 (build 44) — CI compilation correction

- Correct the capture callback lifetime reported by Swift 6.1.2 on both macOS architectures in CI 48925431474. Geometry, identity and cancellation checks and test assertions are unchanged.
- Corrected Build 44 passed CI 48926171265 on both architectures. The verified [v0.7.3 preview release](https://github.com/lgg/DesktopZones/releases/tag/v0.7.3) was published in [promotion run 48927763610](https://github.com/lgg/DesktopZones/actions/runs/48927763610) on 2026-12-12. Its immutable tag points to `894984380e4be3a8e4bca0d296abb945365dfc13` (Build 44). All six assets were validated and uploaded without a new macOS build. The Node.js 24 checkout ran successfully in promotion; the upgraded upload action will run during the next normally required build. Native acceptance is separate.

## 0.7.3 (build 43) — Acceptance report regression

- A known command on a Finder-disabled build publishes a blocked report instead of leaving previous success evidence. Invalid or ambiguous arguments do not authorize a report destination.
- The static audit remains closed; exact-SHA hosted verification and native acceptance remain pending.

## 0.7.3 (build 42) — Final static audit follow-up

- Reject duplicate, unknown and conflicting preview CLI flags without launching the normal UI.
- Preserve exact report-file identity and refuse aliased or unsafe report directories; run acceptance identity batches on the existing background worker.
- Make missing mandatory watcher/native-hide test fixtures fail rather than return silently.
- Close the requested static audit cycle; hosted verification and native acceptance remain pending.

## 0.7.3 (build 41) — Membership evidence continuity

- Bind every identity batch to a single Desktop root and revision, including best-effort reads.
- Require fresh Finder geometry after membership staging for explicit capture, native drag and visible synchronization; no-op capture also revalidates.
- Add source regressions; hosted verification and native acceptance remain pending.

## 0.7.3 (build 40) — Export and directory observation safety

- Refuse layout export to the app/worker lock files or legacy login-agent endpoint, including directory aliases.
- Revalidate normal watcher observations before adopting their baseline; reobserve a newer revision or invalidate a changed root. Preserve cancellation and pending delivery semantics.
- Add regression sources for both findings. Hosted/native verification remains pending; no release.

## 0.7.3 (build 39) — Bundle validation identity

- Bind bundle identifier/signature verification to the same directory identity throughout build and installation; refuse a substituted bundle rather than adopting it.
- Add offline fixtures for wrong identifiers, successful validation, and replacement during signature verification. Hosted and native verification remain pending; no release.

## 0.7.3 (build 38) — Archive confirmation and test fixture follow-up

- Retain the admitted recovery journal and Undo identities throughout manual archive, including late context validation; preserve independent replacements. Add deterministic archive substitution and fresh-confirmation fixtures.
- Isolate mutable failure-injection flags on the main actor and reconcile documentation with the successful Build 37 CI. Build 38 verification is deferred; no new release.

## 0.7.3 (build 37) — Swift compilation repair

- Both hosted architectures passed [CI 48917735493](https://github.com/lgg/DesktopZones/actions/runs/48917735493) with 45.68% line, 51.53% function and 46.26% region coverage.

- Fix nonoptional AppleScript result handling in the Finder worker; preserve all admission and result checks.

## 0.7.3 (build 36) — Native Hide and import confirmation

- Retain the confirmed journal and import source file identities; stale same-byte replacements are refused. Regression sources added; hosted/native verification pending. [Audit](docs/code-quality-audit-build36.md).

## 0.7.3 (build 35) — final watcher admission follow-up

- Share initial and repeated watcher endpoint validation; reject stale initial admission and verify fresh startup. Regression sources added; hosted/native verification pending. [Audit](docs/code-quality-audit-build35.md).

## 0.7.3 (build 34) — confirmation and membership identity

- Retain exact membership and interactive Undo/recovery/archive confirmation endpoint versions. Regression sources added; hosted/native verification pending. [Audit](docs/code-quality-audit-build34.md).

## 0.7.3 (build 33) — transaction endpoint identity

- Retain prepared group and active Undo identity, check committed endpoints through journal retirement. Regression sources added; hosted/native verification pending. [Audit](docs/code-quality-audit-build33.md).

## 0.7.3 (build 32) — layout identity and command admission

- Retain the main layout's exact file version across reads and writes; reject stale export prompts and consolidate profile errors. Regression sources added; hosted/native verification pending. [Audit](docs/code-quality-audit-build32.md).

## 0.7.3 (build 31) — watcher and presentation lifecycle

- Revalidate Desktop watcher restart after asynchronous reads; bound native Quick Hide cover surfaces independently of wallpaper resolution; close permanently retired windows. Regression sources added; hosted/native verification pending. [Audit](docs/code-quality-audit-build31.md).

## 0.7.3 (build 30) — code-quality follow-up

- Bind profile catalog consent to file identity and exact bytes; reject same-byte replacements before publication. Regression source added. Hosted and native validation pending. [Audit](docs/code-quality-audit-build30.md).

## 0.7.3 (build 29) — control-audit follow-up candidate

- Fix optional CI reuse fallback, uncertain legacy login mutation handling, durable journal identity continuity and simulated post-write/retirement fault coverage. See [build 29 ledger](docs/audit-ledger-build29.md). Eight offline promotion/reuse tests passed against exact Git blobs. Final A17 test-only hardening closes the static audit cycle at owner direction. The fixture requires the exact retirement failure and complete committed/recovered endpoints. Build number retained; no hosted CI or release; Swift and native verification pending.

## 0.7.3 (build 28) — historical control-audit candidate

- Consolidates the nine source reliability correction passes: bounded Finder worker and authorization, journal and state staging, wallpaper/AX work, profile lifecycle and safe worker-directory cleanup.
- First hosted verification (build 21) failed during Swift 6.1 compilation on Intel; ARM64 was canceled. Build 22 fixed journal and membership staging isolation and the incorrect Undo error enum, but compilation revealed additional membership identity-reader isolation, throwing-call and callback conversion errors. Build 23 fixed those compiler diagnostics; ARM64 then reached self-test compilation, revealing two missing async adaptations. Build 24 fixes both test call sites and clarifies the checked AX cast without weakening assertions or concurrency. Both architecture checks passed on build 24 ([run 48856306867, attempt 7](https://github.com/lgg/DesktopZones/actions/runs/48856306867), commit `15ef84e51b5428b5606e423198f56ebf6069ad83`); measured line coverage 43.67%, function coverage 50.26%, region coverage 43.88% on both runners.
- Build 25 reconsiders automatic profile restoration after a revoked reader drains, moves initial membership baseline reads onto the state queue, removes duplicate final baseline reads, adds slow-state-boundary diagnostics and 4,096/4,097-entry regression fixtures. Separate artifact promotion avoids repeat builds, verifies provenance and hashes, and at that historical checkpoint required an extra confirmation (superseded by the current explicit-release-request policy). Six offline Python promotion tests passed, including fail-closed artifact and draft digest checks. New Swift tests, hosted build and actual promotion remain unexecuted.
- Build 26 binds routine backup selection, publication, displacement and cleanup to file identity as well as bytes. Independently replaced slots and hard-linked active files are preserved or refused. A cancelled idempotent watcher restart no longer reports success. New Swift regressions cover these cases; execution is deferred to final CI.
- Build 28 implements A02 and A11–A18 follow-ups: exact-SHA CI admission, transitional surface limits, common rollback, identity-bound archive/login/export, durable journal admission, partial-write simulation and per-item identity checks. Fourteen offline Python tests passed (seven promotion/reuse, seven rollback), one Darwin-specific fixture skipped locally, new Swift fixtures not executed. See [build 28 ledger](docs/audit-ledger-build28.md).
- Build 27 consolidated A01–A11; thirteen offline Python tests passed (six promotion, seven installer), with one Darwin-specific test and all new Swift tests pending. Corrections cover file identity, redundant reads, login cleanup, queued clicks, installation rollback, rule lookup, localization, late worker cleanup, watcher cancellation, window budgets and main CI triggers. See [ledger](docs/audit-ledger-build27.md).
- No native Finder/Accessibility, mixed-display or latency acceptance claimed. Packages are ad-hoc signed, not notarized. Preview publication is separate from the verification build.
- The previously published preview is 0.7.1. See [reliability audit](docs/reliability-audit-0.7.2.md) for the correction history.

## 0.7.0

- 新增显式启用、默认关闭的 Finder 集成，仅使用公开 Finder Automation。
- 新增基于 Finder `desktop position` 的只读 Zone 成员报告。
- 新增带原子预检、回滚、持久 Undo 和过期 Undo 阻止的图标排列。
- 项目在用户定义 Zone 中按等视觉留白分布，支持自适应行列、末行居中和容量阻止。
- 新增 Resize Reflow：调整 Zone 时临时保留同一批已捕获成员。
- 新增可选的同文件类型连续分组，组内保持稳定顺序。
- 不移动、重命名、删除、标记、打开或监听文件；不使用私有 API、Accessibility、Screen Recording 或 Full Disk Access。
- 需要用户手动关闭 Stacks，并将 Finder Sort By 设为 None。
- 保留0.6.10冻结玻璃视觉和 layout JSON v1 兼容性。

## 0.6.10 Stable

冻结日期：2026-08-21
稳定版确认日期：2026-08-23

## 已完成

- 原生 macOS 菜单栏 App；
- 正确的 Desktop 层级与 Finder 点击穿透；
- Zone 新增、删除、拖动、缩放和自动持久化；
- Wallpaper Glass 与冻结的 0.4.8 视觉基线；
- 锁屏、睡眠、会话、Finder、Space 和显示参数生命周期恢复；
- 单实例保护；
- Developer-signed `SMAppService` 与 ad-hoc LaunchAgent 双路径登录启动；
- 损坏布局原始备份；
- 正式应用图标、升级、回退和卸载流程。

## RC1 范围

0.6.x RC1 功能冻结。除阻塞性缺陷外，不增加 Finder 管理、多显示器、动画、每 Zone 外观、设置页、Liquid Glass 或新 Renderer。

0.6.10 已于 2026-08-21 通过用户视觉验收并冻结为当前视觉基线。冻结不禁止未来显式开启独立视觉修订；在当前真实使用观察期内不再调整玻璃参数。

## RC1 缺陷修复

- 0.6.1：修复更换静态壁纸后 Wallpaper Glass 仍沿用启动时旧缓存的问题，人工复测通过。
- 0.6.2：取消壁纸轮询和内容自动检查，改为菜单 **Refresh Wallpaper**（`Cmd-Option-R`）；锁屏、睡眠、Finder 和 Space 事件只恢复显示与层级。
- 0.6.2：在浅色壁纸上增加受 Glass Presence 控制的均匀一像素中性对比边，不使用阴影，不改变壁纸颜色。
- 0.6.3：修复浅色壁纸上左上白边过强、右下边界消失的不对称问题；方向高光随背景变亮而衰减，四边使用统一中性细边。
- 0.6.4：删除 Wallpaper Glass 叠加的外边、内边和 L 形方向高光，改为唯一的屏幕像素级渐变圆角边线；右上和左下平滑淡出，其余区域保持稳定玻璃感。
- 0.6.5：保留 0.6.4 单层边线结构，扩大 Glass Presence 的边线强度范围；深色壁纸浅色线由 8%–40%，浅色壁纸中性线由 3%–24%，右上/左下淡出最低值由 10% 提高到 20%。
- 0.6.6：将分段绘制的单像素线替换为连续 `CAGradientLayer` 圆锥渐变边带，宽度为两个实际屏幕像素；左上/右下使用宽阔均匀区，右上/左下平滑淡出。
- 0.6.7：删除显眼的 conic gradient border，将 Glass Presence 内部语义改为 `edgePresence`；新 Edge Composition 只使用极弱完整轮廓，以及通过边缘距离 mask 向内衰减的左上反射。无暗边、厚边、阴影、饱和度或颜色修改。
- 0.6.8：Appearance 新增用户手动选择的 **Light Wallpaper** / **Dark Wallpaper** 全局双模式，不自动分析壁纸。Light 使用 4%–10% 极弱中性轮廓和 6%–18% 白色内反射；Dark 使用 4%–14% 白色轮廓和 10%–28% 白色内反射。选择实时预览、自动保存，旧版升级默认 Dark。
- 0.6.9：仅增强 **Dark Wallpaper** 的连续玻璃反射：白色轮廓范围调整为 4%–16%，左上内反射调整为 10%–34%，中段反射调整为 3%–13%。边宽、完整圆角路径、6px 边缘距离渐隐、方向和无阴影原则保持不变；Light Wallpaper 参数完全不变。
- 0.6.10：Glass Presence 的 Wallpaper Glass 量程扩大 25%。旧 `appearance.v2.glassPresence` 只读迁移到新 `appearance.v4.glassPresence`，旧 100% 对应新 80%，从而保留原视觉并增加 80%–100% 调节空间；旧键不覆盖，0.6.9 回退仍能恢复原强度。Light/Dark 分别扩大原有 contour 与内反射斜率，Blur、Transparency、颜色、边宽、渐隐和阴影均不变。

## 已知限制

- 只正式支持主屏幕；
- Wallpaper Glass 使用当前壁纸文件，动态/视频壁纸不能逐帧同步；
- 当前构建 ad-hoc 签名，仅面向本机个人使用；
- 对外发布需要完整 Xcode、Developer ID 签名和 notarization。

## 稳定版结论

用户在 2026-08-21 至 2026-08-23 的实际使用中未发现问题，并于 2026-08-23 明确决定提前结束原定七天观察。核心 Finder、桌面层级、生命周期、持久化和回退验收此前均已通过，因此 0.6.10 记录为单主屏个人日常可用稳定版本。未执行的剩余观察天数在 `RC_CHECKLIST.md` 中保持未勾选。
