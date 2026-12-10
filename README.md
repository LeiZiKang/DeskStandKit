# DeskStandKit

Reusable, zero-dependency SwiftUI desk-stand (StandBy-style) landscape mode kit for iOS apps.

## Features

- **`DeskStandContainer`** — Drop-in root wrapper that automatically enters landscape desk mode when the device rotates sideways (while keeping the portrait hierarchy alive underneath so tabs, scroll offsets, and state survive rotation) and also supports manual presentation with an Exit action.
- **`DeskStandCeremony`** — Smooth blackout → frosted glass emblem → blurred reveal entrance animation with zero first-frame flash and automatic `accessibilityReduceMotion` support.
- **`DeskStandStage` & `DeskStandHUD`** — Full-screen OLED desk stage with swipeable multi-page navigation, deterministic pixel-shift burn-in protection (`DeskStandBurnInDrift`), Night Red monochrome tint, dimming veil, `isIdleTimerDisabled` management, and a tap-to-reveal auto-hiding floating control dock with app-injectable quick actions.
- **`DeskStandSlotStore<Kind>` & `DeskStandSlotPickerSheet`** — Fixed-size StandBy widget slot catalog (`mini`, `medium`, `hero`) with persisted per-slot customization, size compatibility validation, automatic duplicate-swap, and an OLED Widget Store picker sheet.
- **`DeskStandPreferences`** — `@Observable` persisted preferences (`tone`, `isDimmed`, `keepAwake`, `selectedPageID`, `autoLandscapeEnabled`) with in-memory mode for previews and tests.

## Quick Start

```swift
DeskStandContainer(
    isManuallyPresented: $showDeskMode,
    isSuspended: isPresentingSheet,
    preferences: deskPreferences,
    ceremonyStyle: .init(title: "Desk Mode", symbol: "gauge.with.dots.needle.67percent", accent: .orange)
) {
    HomePortraitView()
} stand: { context in
    DeskStandStage(
        pages: [
            .init(id: "console", title: "Console", symbol: "rectangle.split.2x1"),
            .init(id: "focus", title: "Focus", symbol: "clock")
        ],
        preferences: deskPreferences,
        context: context,
        accent: .orange
    ) { page, clock in
        // Render page content
    } extraControls: {
        // Optional app-specific quick action buttons
    }
}
```
