# DeskStandKit

[English](./README.md) | 简体中文 · [在线交互演示](https://leizikang.github.io/DeskStandKit/) · [更新日志](./CHANGELOG.md)

**零第三方依赖的 Swift 6.2 / SwiftUI 全屏 OLED 桌面待机（StandBy）引擎，原生适配标准 iPhone 与折叠屏 iPhone Duo（iOS 27.1+ `UIHinge`、`.division` 折痕与 `.occlusion` 挖孔避让）。**

> 在浏览器里直接体验标准横屏、iPhone Duo 帐篷（Tent `∧`）、笔记本立桌（Tabletop `L`）、夜间红屏与挖孔避让：**[leizikang.github.io/DeskStandKit](https://leizikang.github.io/DeskStandKit/)**

![DeskStandKit 标准 iPhone 与 iPhone Duo 多姿态总览](./assets/readme-hero.svg)

## 核心特性

- **原生 iPhone Duo 折叠屏感知（iOS 27.1+）**：通过 `UIHingeInteraction` 读取铰链状态，使用 `GeometryProxy.reservedRegions(kind: .division)` + `DeskStandTabletopSplit` 自动跨横折折痕上下分屏，并接入 `reservedRegions(kind: .occlusion)` 自动避让外屏角落摄像头挖孔。
- **双侧横屏 `.landscape` 与竖屏锁定穿透**：同时支持 `.landscapeLeft` 与 `.landscapeRight`（iPhone Duo 外屏默认平直铰链朝上 `.landscapeLeft`，杜绝倒置 180°），配合 `CoreMotion` 重力迟滞算法，即使系统开了「竖屏方向锁定」，稳放在支架上也能自动进入桌面模式。
- **开孔避让** — 旋转手机时，DeskStandKit 会等 UIKit 完成本轮视图更新，再按最新方向调整开孔一侧的留白。连续转向只应用最后一次结果。
- **纯黑 OLED 舞台（`DeskStandStage`）**：全屏裁切多页横向滑动（零相邻页漏边）、30 秒低功耗刷新、防烧屏像素漂移（`±4 pt`）、低蓝光夜间红屏（Night Red）、暗化遮罩与入场仪式动画。
- **轻触浮现 HUD（`DeskStandHUD`）**：轻触任意区域唤出翻页胶囊、夜间红屏、变暗、屏幕常亮（`isIdleTimerDisabled`）及 App 自定义快捷按钮，4.5 秒后自动隐退。
- **误触保护**：竖屏滑动、长按期间暂停自动触发，松手后保持 3.5 秒冷却。在配备加速度计的设备上，普通竖屏触摸直接更新运动监测器，不触发容器刷新。
- **纯 Swift 6.2 零依赖**：仅使用 Apple 系统框架（`SwiftUI`、`UIKit`、`CoreMotion`、`Observation`、`Foundation`），支持 iOS 26+ / macOS 26+。

## 架构概览

```mermaid
flowchart LR
    Hinge["UIHingeInteraction\n(.closed / .partiallyOpen / .fullyOpen)"] --> Container["DeskStandContainer\n姿态判定与方向编排"]
    Regions["GeometryProxy.reservedRegions\n(.division 折痕 · .occlusion 挖孔)"] --> Container
    Motion["CoreMotion 重力分类器\n(稳态迟滞 · 竖屏锁穿透)"] --> Container
    Container --> Stage["DeskStandStage\n裁切翻页 · 防烧屏漂移 · 夜间红屏"]
    Stage --> HUD["DeskStandHUD & DeskStandTabletopSplit\n自动隐藏浮层 · 上下折痕分屏"]
```

## 快速上手

在 `Package.swift` 或 Xcode Package Dependencies 中引入：

```swift
dependencies: [
    .package(url: "https://github.com/LeiZiKang/DeskStandKit.git", from: "1.1.3")
]
```

完整 Swift 接入代码、API 列表与 iPhone Duo 姿态矩阵请参考 [README.md](./README.md#quick-start)。

## 安全与已知边界

- **100% 本地运行、零网络请求**：仅读取本机加速度计、电池充电状态与 UIKit/SwiftUI 几何/铰链信号，无任何埋点与联网行为。
- **App 内全屏桌面模式**：系统锁屏级 StandBy 仍仅面向 `WidgetKit`；`DeskStandKit` 负责 App 前台运行时的全屏常亮 OLED 桌面控制台。
- **模拟器与真机差异**：iOS 模拟器无 `CMMotionManager` 硬件加速度计，会自动回退至窗口方向 + `UIHingeInteraction` + `reservedRegions` 判定。

## 更新日志与活跃度

详见 [CHANGELOG.md](./CHANGELOG.md)。

![DeskStandKit 更新节奏](./assets/changelog-activity.svg)

## 许可证

MIT + No Capture (`MITNC-1.1`) — 详见 [LICENSE](./LICENSE)。
