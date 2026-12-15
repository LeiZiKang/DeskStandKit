# Changelog

All notable changes to `DeskStandKit` are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.0] - 2026-12-15

### Added
- **iPhone Duo Foldable Support (iOS 27.1+)**: Hardware hinge observation via `UIHingeInteraction`, fold-crease splitting via `GeometryProxy.reservedRegions(kind: .division)` (`DeskStandTabletopSplit`), and corner camera punch-hole clearance via `GeometryProxy.reservedRegions(kind: .occlusion)` (`DeskStandOcclusionAvoidance`).
- **Dual-Posture Classifier (`DeskStandDuoPostureClassifier`)**: Pure, unit-testable hold-hysteresis detection for **Tent (`∧`)** outer-cover desk stand and **Tabletop (`L`)** split-screen stand postures.
- **Dual-Side Landscape & Portrait-Lock Bypass (`DeskStandOrientationController`)**: `requestAnyLandscape(preferredInitialSide:)` unlocks both `.landscapeLeft` and `.landscapeRight` so flat-hinge-on-top iPhone Duo covers and rotated slab iPhones stay right-side up, while `CoreMotion` gravity classification bypasses iOS Portrait Orientation Lock on stationary stands.
- **Full-Bleed Clipped OLED Stage (`DeskStandStage`)**: Swipeable multi-page `TabView(.page)` with burn-in pixel drift (`DeskStandBurnInDrift`), Night Red low-blue-light monochrome tint, dimming veil, auto-hiding floating HUD (`DeskStandHUD`), and blackout-to-reveal entrance ceremony (`DeskStandCeremony`).
- **Passive Portrait Touch Cooldown**: Non-interfering window gesture recognizer inhibits accidental StandBy triggers during portrait scrolling or long presses.
- **Zero-Dependency Swift 6.2 Architecture**: Removed legacy app-specific grid shims; ships cleanly with Apple system frameworks only and 17 unit tests.
