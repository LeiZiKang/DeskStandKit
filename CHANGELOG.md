# Changelog

All notable changes to `DeskStandKit` are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.1.3] - 2026-12-27

### Fixed
- Deliver the current cutout edge after UIKit finishes updating the view. This prevents a SwiftUI state mutation warning during rotation. The last edge wins when several changes arrive together, and detached views drop pending notifications.

### Changed
- This release includes the previously adopted [MIT + No Capture license (MITNC-1.1)](./LICENSE).

## [1.1.2] - 2026-12-17

### Fixed
- Arm dismissal before clearing manual presentation in both orientations. Simulator rotation and auto-open now observe the same 3.5-second cooldown, including when exiting a portrait stage.

## [1.1.1] - 2026-12-17

### Fixed
- Ordinary portrait taps and scrolls on devices with motion sensors now update the motion monitor without invalidating the SwiftUI container. Auto-open stays blocked while a finger is down and for 3.5 seconds after release, even across rotation and folding.
- Preserve the cooldown when manual presentation interrupts a gesture and restore automatic rotation after a manual Simulator exit.

## [1.1.0] - 2026-12-17

### Added
- **Asymmetric Dynamic Island Margin Resolution (`DeskStandCutoutEdge`, `DeskStandEdgeMarginResolver`)**: Observes the active window scene's interface orientation to detect which physical landscape edge holds the Dynamic Island / sensor housing (`.leading` vs `.trailing`), reserving tight clearance (`54pt`, safe under `±4pt` burn-in drift) only on the actual cutout edge and reclaiming the clean opposite edge down to `14pt` (+100pt usable OLED width on slab iPhones).
- **Opt-In Corner Exit Button (`DeskStandStage(..., showsCornerExitButton: Bool = false)`)**: Defaults to `false` so landscape StandBy stages present a pure, full-bleed desk console without a persistent corner `✕` button or `50pt` trailing gutter. Tapping anywhere still reveals the auto-hiding `DeskStandHUD` (with its accessible `deskstand.hud.exit` button), and rotating back to portrait or unfolding exits automatically.

### Fixed
- Kept `DeskStandTabletopSplit` and iPhone Duo half-fold (`Tent ∧` / `Tabletop L`) edge padding unaffected while preserving camera punch-hole `occlusionInsets`.

## [1.0.0] - 2026-12-15

### Added
- **iPhone Duo Foldable Support (iOS 27.1+)**: Hardware hinge observation via `UIHingeInteraction`, fold-crease splitting via `GeometryProxy.reservedRegions(kind: .division)` (`DeskStandTabletopSplit`), and corner camera punch-hole clearance via `GeometryProxy.reservedRegions(kind: .occlusion)` (`DeskStandOcclusionAvoidance`).
- **Dual-Posture Classifier (`DeskStandDuoPostureClassifier`)**: Pure, unit-testable hold-hysteresis detection for **Tent (`∧`)** outer-cover desk stand and **Tabletop (`L`)** split-screen stand postures.
- **Dual-Side Landscape & Portrait-Lock Bypass (`DeskStandOrientationController`)**: `requestAnyLandscape(preferredInitialSide:)` unlocks both `.landscapeLeft` and `.landscapeRight` so flat-hinge-on-top iPhone Duo covers and rotated slab iPhones stay right-side up, while `CoreMotion` gravity classification bypasses iOS Portrait Orientation Lock on stationary stands.
- **Full-Bleed Clipped OLED Stage (`DeskStandStage`)**: Swipeable multi-page `TabView(.page)` with burn-in pixel drift (`DeskStandBurnInDrift`), Night Red low-blue-light monochrome tint, dimming veil, auto-hiding floating HUD (`DeskStandHUD`), and blackout-to-reveal entrance ceremony (`DeskStandCeremony`).
- **Passive Portrait Touch Cooldown**: Non-interfering window gesture recognizer inhibits accidental StandBy triggers during portrait scrolling or long presses.
- **Zero-Dependency Swift 6.2 Architecture**: Removed legacy app-specific grid shims; ships cleanly with Apple system frameworks only and 17 unit tests.
