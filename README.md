# DeskStandKit

English | [简体中文](./README.zh-CN.md) · [Interactive Playground](https://leizikang.github.io/DeskStandKit/) · [Changelog](./CHANGELOG.md)

**A zero-dependency Swift 6.2 & SwiftUI engine for full-screen OLED StandBy desk modes on standard iPhones and foldable iPhone Duo (iOS 27.1+ `UIHinge`, `.division`, and `.occlusion`).**

> Explore Slab, iPhone Duo Tent `∧`, Tabletop `L`, Night Red, and occlusion avoidance in your browser: **[leizikang.github.io/DeskStandKit](https://leizikang.github.io/DeskStandKit/)**

![DeskStandKit overview across slab iPhone and foldable iPhone Duo postures](./assets/readme-hero.svg)

## Features

- **Native iPhone Duo foldable intelligence (iOS 27.1+)** — observes hardware hinge telemetry via `UIHingeInteraction`, splits half-folded **Tabletop (`L`)** layouts across `GeometryProxy.reservedRegions(kind: .division)` via `DeskStandTabletopSplit`, and clears outer-cover camera punch-holes via `GeometryProxy.reservedRegions(kind: .occlusion)`.
- **Dual-side `.landscape` & Portrait-Lock bypass** — unlocks both `.landscapeLeft` and `.landscapeRight` (defaulting iPhone Duo's outer cover to flat-hinge-on-top `.landscapeLeft`) and uses `CoreMotion` gravity hysteresis to enter StandBy on a stationary desk stand even when iOS Portrait Orientation Lock is enabled.
- **Cutout alignment** — When the phone rotates, DeskStandKit applies the latest sensor-housing edge after UIKit finishes the current view update. Rapid orientation changes settle on one edge.
- **Pure-black OLED stage (`DeskStandStage`)** — full-bleed clipped multi-page `TabView(.page)` with 30-second timeline cadence, deterministic burn-in pixel drift (`±4 pt`), Night Red low-blue-light monochrome tint, dimming veil, and blackout-to-reveal entrance ceremony.
- **Auto-hiding floating HUD (`DeskStandHUD`)** — tap anywhere to reveal page pills, Night Red, Dim, Stay Awake (`isIdleTimerDisabled`), custom app controls, and automatic 4.5-second dismissal.
- **Accidental-trigger protection** — portrait gestures block auto-open until 3.5 seconds after release. On devices with motion sensors, ordinary portrait touches update the motion monitor without refreshing the container.
- **Zero dependencies & Swift 6.2 strict concurrency** — Apple system frameworks only (`SwiftUI`, `UIKit`, `CoreMotion`, `Observation`, `Foundation`), iOS 26+ / macOS 26+.

| Foldable Postures (`DeskStandPosture`) | OLED Protection & Controls |
|---|---|
| `.slabLandscape` (sideways stand) · `.duoTent` (`∧` outer cover flat-hinge-up) · `.duoTabletop` (`L` horizontal `.division` split) | `DeskStandBurnInDrift` (`±4 pt`) · `DeskStandTone.nightRed` · `DeskStandCeremony` blackout reveal · `DeskStandOcclusionAvoidance` |

## Architecture

```mermaid
flowchart LR
    Hinge["UIHingeInteraction\n(.closed / .partiallyOpen / .fullyOpen)"] --> Container["DeskStandContainer\nPosture & Orientation Orchestrator"]
    Regions["GeometryProxy.reservedRegions\n(.division · .occlusion)"] --> Container
    Motion["CoreMotion Gravity Classifier\n(Hold Hysteresis · Portrait-Lock Bypass)"] --> Container
    Container --> Stage["DeskStandStage\nClipped Paging · Burn-In Drift · Night Red"]
    Stage --> HUD["DeskStandHUD & DeskStandTabletopSplit\nAuto-Hiding Controls · Crease Split"]
```

## Quick Start

Add `DeskStandKit` to your `Package.swift` or Xcode Package Dependencies:

```swift
dependencies: [
    .package(url: "https://github.com/LeiZiKang/DeskStandKit.git", from: "1.1.3")
]
```

### 1. Forward orientation overrides from your `UIApplicationDelegate`

```swift
import UIKit
import DeskStandKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        if let mask = DeskStandOrientationController.shared.supportedMaskOverride {
            return mask
        }
        let traits = window?.traitCollection
        let isRegular = traits?.horizontalSizeClass == .regular && traits?.verticalSizeClass == .regular
        return UIDevice.current.userInterfaceIdiom == .pad || isRegular ? .allButUpsideDown : .portrait
    }
}
```

### 2. Wrap your root view in `DeskStandContainer` and `DeskStandStage`

```swift
import SwiftUI
import DeskStandKit

struct RootView: View {
    @State private var manualDesk = false
    @State private var preferences = DeskStandPreferences()

    var body: some View {
        DeskStandContainer(
            isManuallyPresented: $manualDesk,
            preferences: preferences
        ) {
            MainAppTabs(onOpenDesk: { manualDesk = true })
        } stand: { context in
            DeskStandStage(
                pages: [
                    DeskStandPage(id: "clock", title: "Clock", symbol: "clock", isConsole: true),
                    DeskStandPage(id: "focus", title: "Focus", symbol: "timer")
                ],
                preferences: preferences,
                context: context
            ) { page, now in
                if case .horizontal(let splitY, let gap) = context.foldDivision {
                    DeskStandTabletopSplit(splitY: splitY, gapHeight: gap, totalHeight: context.containerSize.height) { _ in
                        UpperClockView(now: now)
                    } bottom: { _ in
                        LowerInteractiveDeckView()
                    }
                } else {
                    MyDeskPageView(page: page, now: now)
                }
            }
        }
    }
}
```

<details>
<summary>API surface &amp; iPhone Duo posture detection matrix</summary>

| Component | Role |
|---|---|
| `DeskStandContainer` | Pairs portrait app content with full-screen StandBy without tearing down underlying navigation/state. |
| `DeskStandStage` | Full-bleed clipped `TabView(.page)`, Night Red filter, dimming veil, burn-in drift, occlusion-safe exit gutter, and auto-hiding HUD. |
| `DeskStandTabletopSplit` | Splits upper angled OLED display and lower flat touch deck safely across iOS 27.1 `reservedRegions(kind: .division)`. |
| `DeskStandOcclusionAvoidance` | Pure helper computing minimal extra edge insets from `reservedRegions(kind: .occlusion)` for corner punch-holes without double-padding Dynamic Island. |
| `DeskStandOrientationController` | Coordinates `UIWindowScene.requestGeometryUpdate` with `.landscape` dual-side support and Portrait-Lock bypass. |
| `DeskStandMotionClassifier` &amp; `DeskStandDuoPostureClassifier` | Pure, unit-testable hold-hysteresis gravity &amp; hinge classifiers (zero UIKit dependency). |
| `DeskStandPreferences` | `@Observable` UserDefaults-backed preferences (`tone`, `isDimmed`, `keepAwake`, `autoTriggerPolicy`, `bypassPortraitLock`, `duoHalfFoldStandByEnabled`). |

</details>

## Security &amp; Known Limits

- **100% local &amp; zero network** — `DeskStandKit` reads only on-device accelerometer samples (`CMMotionManager`), battery state, and UIKit/SwiftUI geometry/hinge events; it collects no telemetry and makes zero network requests.
- **In-app StandBy vs. System Lock-Screen StandBy** — Apple reserves Lock-Screen StandBy for `WidgetKit`. `DeskStandKit` powers in-app, full-screen OLED desk dashboards while the app is foregrounded.
- **Simulator hardware telemetry** — `CMMotionManager` is unavailable on iOS Simulator, so `DeskStandContainer` falls back to window orientation, `UIHingeInteraction`, and `reservedRegions(kind: .division)` in simulators while using full CoreMotion gravity hysteresis on physical devices.
- **iOS 27.1+ foldable APIs** — `UIHingeInteraction`, `reservedRegions`, and `toolbarVerticalBehavior` are availability-gated to `iOS 27.1+`; on iOS 26 devices `DeskStandKit` gracefully runs standard slab landscape StandBy.

## Testing

```bash
swift test
```

## Changelog &amp; Update Cadence

See [CHANGELOG.md](./CHANGELOG.md) for release notes.

![DeskStandKit update cadence](./assets/changelog-activity.svg)

## License

MIT + No Capture (`MITNC-1.1`) — see [LICENSE](./LICENSE).
