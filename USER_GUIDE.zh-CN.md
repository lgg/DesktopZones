# Desktop Zones 用户手册

> 本文主要记录上游 0.7.0 的历史用法。分支 0.7.3 Build 37 已通过 [ARM64 和 Intel 托管 CI](https://github.com/lgg/DesktopZones/actions/runs/48917735493)；Build 44 修复 CI 48925431474 在两种架构上确认的 Swift 编译错误，保留此前的安全检查，修正后的版本已通过 [双架构 CI](https://github.com/lgg/DesktopZones/actions/runs/48926171265)，[v0.7.3 Build 44 已发布](https://github.com/lgg/DesktopZones/releases/tag/v0.7.3)，未重新构建；Node.js 24 checkout 已在发布流程中成功运行。真实 macOS 环境的验收仍未完成；按所有者明确请求直接发布已验证的构建产物，无须重新构建或额外确认。当前状态见 [开发状态](docs/current-status.md)、[俄语分支指南](USER_GUIDE.ru.md) 和 [验证清单](docs/native-validation.md)。分支下载见 [fork releases](https://github.com/lgg/DesktopZones/releases)。

## 1. 下载、安装与首次运行

普通用户从 [GitHub Releases](https://github.com/wrj525315338-source/DesktopZones/releases/latest) 下载 macOS Apple Silicon DMG 即可，不需要使用终端，也不需要安装 Xcode、Swift 或其他开发环境。

1. 双击打开下载的 `.dmg`；
2. 将 **Desktop Zones.app** 拖到 **Applications**；
3. 首次运行时，在“应用程序”中按住 Control 点击 **Desktop Zones**，选择 **打开**，并再次确认。这是当前未经过 Apple 公证的测试版所需的一次性步骤；
4. Finder 文件整理功能默认关闭。主动开启后，macOS 会询问是否允许控制 Finder，同意后才能使用图标整理功能。

打开 App 后，菜单栏会出现 Desktop Zones 图标。App 每次启动都默认进入 Locked Mode。

关闭时，从菜单栏选择 **Quit Desktop Zones**。退出前会立即保存布局。

## 2. 日常模式

- **Locked Mode**：Zone 完全点击穿透，Finder 文件与文件夹保持原生操作。
- **Edit Layout**：允许移动、缩放、新增和删除 Zone。
- **Lock Layout**：退出编辑并恢复点击穿透。
- **Appearance…**：调整全局 Transparency、Glass Presence 和 Background Blur。
- **Refresh Wallpaper**：更换壁纸后手动刷新所有 Zone，快捷键为 `Cmd + Option + R`。

Zone 默认仍是视觉背景。0.7 可由用户显式开启 Finder Integration，读取桌面项目名称、公开类型和图标坐标，并只调整 Finder 图标坐标；它不移动、重命名、删除、标记、打开或监听真实文件。

## 3. 编辑布局

进入 **Edit Layout** 后：

- 拖动 Zone 空白区域可移动；
- 拖动右下角控制点可缩放；
- 点击右上角 `×` 可删除；
- 菜单 **Add Zone** 可新增；
- **Reset Layout** 恢复单个默认 Zone。

布局自动保存到：

```text
~/Library/Application Support/DesktopZones/layout.json
```

## 4. 文件图标整理

使用前请在 Finder 桌面右键菜单中关闭 **Use Stacks**，并将 **Sort By** 设为 **None**。macOS 不提供可靠的公开方式供 App 自动检查这两项。

在菜单的 **File Organization (Experimental)** 中：

- **Enable Finder Integration**：显式开启或关闭 Finder 能力，默认关闭；
- **Group Similar File Types**：让同一公开文件类型在各自 Zone 内连续排列；
- **Preview Zone Membership…**：只读查看当前 Zone 成员、坐标和类型；
- **Arrange Icons in Zones…**：先显示完整计划，确认后仅修改图标坐标，并保存 Undo；
- **Resize Zones & Reflow Icons…**：先临时捕获当前成员，调整 Zone 并 Lock Layout 后对同一批成员重排；
- **Undo Last Icon Arrangement**：仅在已保存项目仍完整且坐标未被其他操作改变时恢复。

排列不会自动改变 Zone 大小。Zone 太小无法安全容纳全部成员时，整次操作会在写入前停止。

## 5. 外观参数

- **Wallpaper Tone**：由用户手动选择 **Light Wallpaper** 或 **Dark Wallpaper**，App 不自动分析壁纸明暗。Light 适合浅色壁纸，使用极弱中性轮廓和白色内反射；Dark 适合深色壁纸，使用更明显的白色反射。选择会实时预览、自动保存并在重启后恢复。
- **Transparency**：控制整块表面薄膜；100% 最透明。
- **Glass Presence**：控制亮边、内高光和顶部反射，不改变壁纸饱和度。0.6.10 将量程扩展了 25%，升级前的 100% 会显示为新版 80% 并保持原有效果，80%–100% 可继续增强。
- **Background Blur**：只控制 Wallpaper Glass 的背景模糊。

0.7 继续使用已通过人工验收的0.6.10 Wallpaper Glass 冻结视觉基线。Finder 功能不进入外观或 Overlay 渲染路径。Native 保留为系统材质回退。

更换静态壁纸后，从菜单栏选择 **Refresh Wallpaper**。刷新后，已有 Zone 和之后新建的 Zone 都使用新壁纸。App 不再每两秒检查，也不监听壁纸内容变化。锁屏、睡眠、Finder 重启和 Space 切换只恢复显示层级，不会自动重读壁纸。只有屏幕尺寸或缩放变化时会为适配新几何自动重建快照。

如果当前壁纸原图本身保存在 macOS 的“桌面”文件夹，系统可能显示“Desktop Zones 想访问桌面文件”的权限提示。App 只会打开 `NSWorkspace` 返回的当前壁纸图片，不会枚举或管理其他桌面文件。如不希望授予“桌面”目录权限，可将壁纸原图移到“图片”目录后重新设为壁纸。

**Glass Presence** 控制当前 Wallpaper Tone 下的“玻璃边缘存在感”：一条完整轮廓，加上从圆角边缘向内柔和衰减的反射。反射在左上较明显、中部较弱、右下淡出，边缘几何在完整圆角路径上连续。不使用厚描边或阴影。

## 6. 登录启动

从菜单选择 **Launch at Login** 即可开启或关闭。

- 正式 Developer-signed 构建优先使用 `SMAppService`；
- 当前个人 ad-hoc 构建自动使用由 App 管理的用户级 LaunchAgent；
- 默认关闭；关闭选项时会自动卸载登录任务。

登录后 App 只启动一个实例，并默认 Locked。

## 7. 升级与回退

运行：

```sh
./scripts/install-app.sh
```

此分支的安装脚本要求先退出 Desktop Zones，验证新应用后再替换旧版，并在 `~/Applications` 的独立隐藏目录中保留旧应用。脚本会输出回退路径，不会删除已有备份。该脚本尚未在 macOS 上验证。

布局和外观偏好不会随升级删除。

## 8. 故障恢复

如果布局文件损坏，App 会先保存唯一的 `layout.corrupt-*.json` 原始备份，再恢复默认布局。

如果 Zone 未恢复：

1. 从菜单退出 App；
2. 重新打开 `~/Applications/Desktop Zones.app`；
3. 确认处于 Locked Mode；
4. 如仍异常，保留 `layout.json` 和最新 `layout.corrupt-*.json` 供排查。

## 9. 卸载

1. 在菜单中关闭 **Launch at Login**；
2. 退出 Desktop Zones；
3. 将当前 App 和不需要的回退 App 移到废纸篓；
4. 可选删除 `~/Library/Application Support/DesktopZones`；
5. 可选清除 `com.steven.DesktopZones` 偏好。

旧 `desktop-zones.widget` 是 Übersicht 技术验证与回退参考，不属于原生 App 运行依赖。

## 10. 当前限制

- 正式支持单个主屏幕；
- 动态或视频壁纸不会逐帧同步；
- 静态壁纸更换后需要手动选择 **Refresh Wallpaper**；
- 当前为个人使用的 ad-hoc 签名版本；
- Finder Integration 需要用户明确允许 Finder Automation；
- 必须手动保持 Stacks 关闭、Sort By 为 None；
- 不包含文件移动、重命名、删除、监听或永久 Zone 成员绑定。
