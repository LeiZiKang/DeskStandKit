import XCTest
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif
@testable import DeskStandKit

@MainActor
final class DeskStandKitTests: XCTestCase {
    func testBurnInDriftStaysBoundedAndPausesWhenDisabled() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let base = Date(timeIntervalSince1970: 1_700_000_000)

        var seen: Set<String> = []
        for minute in 0..<24 {
            let date = base.addingTimeInterval(Double(minute) * 60)
            let offset = DeskStandBurnInDrift.offset(for: date, maxAmplitude: 4, enabled: true, calendar: calendar)
            XCTAssertLessThanOrEqual(abs(offset.width), 4)
            XCTAssertLessThanOrEqual(abs(offset.height), 4)
            seen.insert("\(Int(offset.width)),\(Int(offset.height))")
        }
        XCTAssertGreaterThanOrEqual(seen.count, 8)

        let paused = DeskStandBurnInDrift.offset(for: base.addingTimeInterval(120), maxAmplitude: 4, enabled: false, calendar: calendar)
        XCTAssertEqual(paused, .zero)
    }

    func testLayoutGateRequiresLandscapeAndMinimumWidth() {
        let gate = DeskStandLayoutGate(minLandscapeWidth: 500)

        XCTAssertTrue(gate.isLandscape(CGSize(width: 844, height: 390)))
        XCTAssertFalse(gate.isLandscape(CGSize(width: 390, height: 844)))
        // Narrow split-view pane wider than tall should not trigger Desk Mode.
        XCTAssertFalse(gate.isLandscape(CGSize(width: 420, height: 300)))

        XCTAssertTrue(gate.shouldAutoActivate(size: CGSize(width: 844, height: 390), isSuspended: false, autoLandscapeEnabled: true))
        XCTAssertFalse(gate.shouldAutoActivate(size: CGSize(width: 844, height: 390), isSuspended: true, autoLandscapeEnabled: true))
        XCTAssertFalse(gate.shouldAutoActivate(size: CGSize(width: 844, height: 390), isSuspended: false, autoLandscapeEnabled: false))
        // Unfolded iPhone Duo (regular width & regular height) must not auto-hijack into Desk Mode.
        XCTAssertFalse(gate.shouldAutoActivate(size: CGSize(width: 890, height: 626), isSuspended: false, autoLandscapeEnabled: true, isRegularCanvas: true))
    }

    func testCeremonyPhasesProgressAndBlurClearsOnReveal() {
        XCTAssertEqual(DeskStandCeremonyPhase.blackout.blackOpacity, 1)
        XCTAssertEqual(DeskStandCeremonyPhase.blackout.glassOpacity, 0)
        XCTAssertGreaterThan(DeskStandCeremonyPhase.blackout.contentBlur, 0)

        XCTAssertEqual(DeskStandCeremonyPhase.glass.blackOpacity, 0)
        XCTAssertEqual(DeskStandCeremonyPhase.glass.glassOpacity, 1)
        XCTAssertEqual(DeskStandCeremonyPhase.glass.titleOpacity, 1)

        XCTAssertEqual(DeskStandCeremonyPhase.reveal.contentBlur, 0)
        XCTAssertEqual(DeskStandCeremonyPhase.reveal.contentScale, 1)
        XCTAssertEqual(DeskStandCeremonyPhase.idle.titleOpacity, 0)
    }

    func testCeremonyPlayReportsAllPhasesInOrder() async {
        let fast = DeskStandCeremonyTiming(
            blackoutHold: 0.005,
            glassFadeIn: 0.005,
            glassHold: 0.005,
            revealFadeOut: 0.005,
            revealHold: 0.005
        )
        var recorded: [DeskStandCeremonyPhase] = []
        await DeskStandCeremonyPhase.play(timing: fast) { phase in
            recorded.append(phase)
        }
        XCTAssertEqual(recorded, [.blackout, .glass, .reveal, .idle])
    }

    func testPreferencesPersistAndResetCleanly() throws {
        let suite = "test.deskstand.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))

        let prefs1 = DeskStandPreferences(storageKey: "prefs", defaults: defaults, defaultPageID: "console")
        XCTAssertEqual(prefs1.tone, .oled)
        XCTAssertFalse(prefs1.isDimmed)
        XCTAssertTrue(prefs1.keepAwake)
        XCTAssertEqual(prefs1.selectedPageID, "console")

        prefs1.toggleNightRed()
        prefs1.isDimmed = true
        prefs1.keepAwake = false
        prefs1.selectedPageID = "focus"
        prefs1.autoLandscapeEnabled = false
        prefs1.clockSize = .large

        let prefs2 = DeskStandPreferences(storageKey: "prefs", defaults: defaults, defaultPageID: "console")
        XCTAssertEqual(prefs2.tone, .nightRed)
        XCTAssertTrue(prefs2.isDimmed)
        XCTAssertFalse(prefs2.keepAwake)
        XCTAssertEqual(prefs2.selectedPageID, "focus")
        XCTAssertFalse(prefs2.autoLandscapeEnabled)
        XCTAssertEqual(prefs2.clockSize, .large)

        prefs2.reset(defaultPageID: "console")
        XCTAssertEqual(prefs2.tone, .oled)
        XCTAssertFalse(prefs2.isDimmed)
        XCTAssertTrue(prefs2.keepAwake)
        XCTAssertEqual(prefs2.selectedPageID, "console")
        XCTAssertTrue(prefs2.autoLandscapeEnabled)
        XCTAssertEqual(prefs2.clockSize, .standard)
    }


    func testPhysicalLandscapeMapsToOppositeInterfaceSide() {
        let classifier = DeskStandMotionClassifier()
        let portRight = classifier.classify(x: -0.92, y: 0, z: -0.39)
        let portLeft = classifier.classify(x: 0.92, y: 0, z: -0.39)
        XCTAssertEqual(portRight, .landscapeLeft)
        XCTAssertEqual(portLeft, .landscapeRight)
        XCTAssertEqual(portRight.interfaceOrientationSide, .landscapeRight)
        XCTAssertEqual(portLeft.interfaceOrientationSide, .landscapeLeft)
        XCTAssertNil(DeskStandPhysicalOrientation.portrait.interfaceOrientationSide)
        XCTAssertNil(DeskStandPhysicalOrientation.ambiguous.interfaceOrientationSide)
        #if canImport(UIKit)
        XCTAssertEqual(DeskStandOrientationController.interfaceMask(for: portRight), .landscapeRight)
        XCTAssertEqual(DeskStandOrientationController.interfaceMask(for: portLeft), .landscapeLeft)
        // iPhone Duo outer cover defaults to flat-hinge-on-top (.landscapeLeft interface);
        // standard slab iPhones default to charging-port-right (.landscapeRight interface).
        XCTAssertEqual(
            DeskStandOrientationController.interfaceMask(
                for: DeskStandOrientationController.preferredManualLandscape(isOuterCoverScreen: true)
            ),
            .landscapeLeft
        )
        XCTAssertEqual(
            DeskStandOrientationController.interfaceMask(
                for: DeskStandOrientationController.preferredManualLandscape(isOuterCoverScreen: false)
            ),
            .landscapeRight
        )
        #endif
    }

    func testOcclusionAvoidanceClearsDuoCameraDotWithoutDoublePaddingSafeArea() {
        let duoCoverLandscape = CGSize(width: 678, height: 466)
        // Bottom-right camera punch-hole on Duo outer cover in flat-hinge-on-top landscape.
        let cameraDot = CGRect(x: 636, y: 424, width: 22, height: 22)
        let insets = DeskStandOcclusionAvoidance.extraEdgeInsets(
            for: [cameraDot],
            in: duoCoverLandscape,
            safeArea: SwiftUI.EdgeInsets()
        )
        XCTAssertEqual(insets.trailing, 44, accuracy: 0.5)
        XCTAssertEqual(insets.top, 0)
        XCTAssertEqual(insets.leading, 0)
        XCTAssertEqual(insets.bottom, 0)

        // Dynamic Island pill (> 56pt) on a slab iPhone is already handled by safeArea and must add 0 extra padding.
        let dynamicIsland = CGRect(x: 11, y: 138, width: 37, height: 126)
        let slabInsets = DeskStandOcclusionAvoidance.extraEdgeInsets(
            for: [dynamicIsland],
            in: CGSize(width: 874, height: 402),
            safeArea: SwiftUI.EdgeInsets(top: 0, leading: 62, bottom: 21, trailing: 62)
        )
        XCTAssertEqual(slabInsets.leading, 0)
        XCTAssertEqual(slabInsets.trailing, 0)
        XCTAssertEqual(slabInsets.top, 0)
        XCTAssertEqual(slabInsets.bottom, 0)
    }

    func testSteadyStandRequiresFullHoldAndCanReturnToPortrait() {
        var classifier = DeskStandMotionClassifier()
        let t0 = Date(timeIntervalSince1970: 1_765_000_000)
        XCTAssertEqual(classifier.holdDuration, 1.45)
        for step in 0...4 {
            let time = t0.addingTimeInterval(Double(step) * 0.35)
            XCTAssertNil(classifier.ingest(x: -0.92, y: 0, z: -0.39, at: time))
        }
        XCTAssertEqual(classifier.ingest(x: -0.93, y: 0.01, z: -0.38, at: t0.addingTimeInterval(1.75)), .landscapeLeft)
        XCTAssertNil(classifier.ingest(x: 0, y: -0.98, z: -0.20, at: t0.addingTimeInterval(2)))
        XCTAssertEqual(classifier.ingest(x: 0, y: -0.98, z: -0.20, at: t0.addingTimeInterval(3.5)), .portrait)
    }

    func testBedPitchAndFlatTableNeverSettle() {
        var classifier = DeskStandMotionClassifier()
        let t0 = Date(timeIntervalSince1970: 1_765_000_000)
        for z in [0.28, 0.141, -0.53, -0.95] {
            let x = (1 - z * z).squareRoot()
            XCTAssertEqual(classifier.classify(x: x, y: 0, z: z), .ambiguous)
            XCTAssertNil(classifier.ingest(x: x, y: 0, z: z, at: t0))
            XCTAssertNil(classifier.ingest(x: x, y: 0, z: z, at: t0.addingTimeInterval(2)))
        }
        XCTAssertEqual(classifier.classify(x: 0.99, y: 0, z: 0.14), .landscapeRight)
        XCTAssertEqual(classifier.classify(x: 0.85, y: 0, z: -0.52), .landscapeRight)
    }

    func testHandTremorResetsHoldEvenAtNormalGravity() {
        var classifier = DeskStandMotionClassifier()
        let t0 = Date(timeIntervalSince1970: 1_765_000_000)
        for step in 0...10 {
            let time = t0.addingTimeInterval(Double(step) * 0.35)
            let y = step.isMultiple(of: 2) ? 0.024 : -0.024
            XCTAssertNil(classifier.ingest(x: 0.98, y: y, z: -0.2, at: time))
        }
        XCTAssertNil(classifier.ingest(x: 0.98, y: 0.024, z: -0.2, at: t0.addingTimeInterval(4.9)))
        XCTAssertEqual(classifier.ingest(x: 0.98, y: 0.024, z: -0.2, at: t0.addingTimeInterval(5)), .landscapeRight)
    }

    func testConstantAccelerationOutsideGravityBandCannotSettle() {
        var classifier = DeskStandMotionClassifier()
        let t0 = Date(timeIntervalSince1970: 1_765_000_000)
        for x in [0.92, 1.06] {
            classifier.reset()
            XCTAssertNil(classifier.ingest(x: x, y: 0, z: 0, at: t0))
            XCTAssertNil(classifier.ingest(x: x, y: 0, z: 0, at: t0.addingTimeInterval(2)))
        }
    }

    func testTouchAndManualExitSuppressLandscapeUntilEligible() {
        var state = DeskStandLandscapeState()
        state.update(.landscapeLeft, coolingDown: true)
        XCTAssertNil(state.side)
        state.update(nil, coolingDown: false)
        XCTAssertNil(state.side)
        state.update(.landscapeLeft, coolingDown: false)
        state.update(nil, coolingDown: false)
        XCTAssertEqual(state.side, .landscapeLeft)
        state.dismiss()
        state.update(.landscapeLeft, coolingDown: false)
        XCTAssertNil(state.side)

        // Temporary monitoring pause (e.g. sheet presentation / backgrounding) must NOT forget explicit dismissal.
        state.clearSidePreservingDismissal()
        state.update(.landscapeLeft, coolingDown: false)
        XCTAssertNil(state.side)

        // Portrait pickup rearms automatic landscape entry.
        state.update(.portrait, coolingDown: true)
        state.update(.landscapeRight, coolingDown: false)
        XCTAssertEqual(state.side, .landscapeRight)

        // Explicit manual launch also clears a prior dismissal latch.
        state.dismiss()
        state.resetDismissal()
        state.update(.landscapeLeft, coolingDown: false)
        XCTAssertEqual(state.side, .landscapeLeft)
    }

    func testTiltedPortraitPickupExitsLandscapePromptly() {
        var classifier = DeskStandMotionClassifier()
        let t0 = Date(timeIntervalSince1970: 1_765_000_200)
        // Comfortable ~37° handheld reading tilt (|z| = 0.58 > maxFlatZ 0.52, |g| ~ 0.99) must still classify as portrait.
        XCTAssertEqual(classifier.classify(x: 0.04, y: -0.80, z: -0.58), .portrait)
        XCTAssertNil(classifier.ingest(x: 0.04, y: -0.80, z: -0.58, at: t0))
        XCTAssertEqual(classifier.ingest(x: 0.04, y: -0.80, z: -0.58, at: t0.addingTimeInterval(1.5)), .portrait)
        // Nearly flat on desk (|z| = 0.96) remains ambiguous.
        XCTAssertEqual(classifier.classify(x: 0.02, y: -0.25, z: -0.96), .ambiguous)
    }

    func testTriggerPolicyAndSimulatorFallback() {
        let prefs = DeskStandPreferences(inMemory: true)
        XCTAssertEqual(prefs.autoTriggerPolicy, .chargingOnly)
        XCTAssertFalse(prefs.autoTriggerPolicy.allowsAutoOpen(isCharging: false, hasAccelerometer: true))
        XCTAssertTrue(prefs.autoTriggerPolicy.allowsAutoOpen(isCharging: true, hasAccelerometer: true))
        XCTAssertTrue(prefs.autoTriggerPolicy.allowsAutoOpen(isCharging: false, hasAccelerometer: false))
        prefs.autoTriggerPolicy = .stationaryStand
        XCTAssertTrue(prefs.autoTriggerPolicy.allowsAutoOpen(isCharging: false, hasAccelerometer: true))
        prefs.autoLandscapeEnabled = true
        XCTAssertEqual(prefs.autoTriggerPolicy, .stationaryStand)
        prefs.autoLandscapeEnabled = false
        XCTAssertEqual(prefs.autoTriggerPolicy, .manualOnly)
        XCTAssertFalse(prefs.autoTriggerPolicy.allowsAutoOpen(isCharging: true, hasAccelerometer: true))
        XCTAssertFalse(prefs.autoTriggerPolicy.allowsAutoOpen(isCharging: false, hasAccelerometer: false))
        prefs.autoLandscapeEnabled = true
        XCTAssertEqual(prefs.autoTriggerPolicy, .chargingOnly)
    }

    func testLegacyTriggerMigrationAndPolicyRoundTrip() throws {
        let suite = "test.deskstand.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        for enabled in [false, true] {
            let legacy = """
            {"tone":"nightRed","isDimmed":true,"keepAwake":false,"selectedPageID":"clock",
             "autoLandscapeEnabled":\(enabled),"bypassPortraitLock":false,"clockSize":"large"}
            """
            defaults.set(Data(legacy.utf8), forKey: "prefs")
            let prefs = DeskStandPreferences(storageKey: "prefs", defaults: defaults)
            XCTAssertEqual(prefs.autoTriggerPolicy, enabled ? .chargingOnly : .manualOnly)
            XCTAssertEqual(prefs.autoLandscapeEnabled, enabled)
            XCTAssertEqual(prefs.tone, .nightRed)
            XCTAssertFalse(prefs.bypassPortraitLock)
            XCTAssertEqual(prefs.clockSize, .large)
            for policy in DeskStandAutoTriggerPolicy.allCases {
                prefs.autoTriggerPolicy = policy
                let restored = DeskStandPreferences(storageKey: "prefs", defaults: defaults)
                XCTAssertEqual(restored.autoTriggerPolicy, policy)
                let data = try XCTUnwrap(defaults.data(forKey: "prefs"))
                let snapshot = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
                XCTAssertEqual(snapshot["autoLandscapeEnabled"] as? Bool, policy != .manualOnly)
            }
            prefs.reset()
            XCTAssertEqual(prefs.autoTriggerPolicy, .chargingOnly)
        }
    }

    func testDuoPostureClassifierDistinguishesTentTabletopFlatAndJitter() {
        var classifier = DeskStandDuoPostureClassifier(holdDuration: 0.85, maxRestJitter: 0.08)
        let t0 = Date(timeIntervalSince1970: 1_765_000_100)

        // 0. Closed or fully open hinge NEVER triggers Tent or Tabletop.
        XCTAssertEqual(
            classifier.classify(hingeStatus: .closed, isHorizontalFoldActive: false, isOuterCoverScreen: true, x: -0.93, y: 0.05, z: -0.36),
            .inactive
        )
        XCTAssertEqual(
            classifier.classify(hingeStatus: .fullyOpen, isHorizontalFoldActive: true, isOuterCoverScreen: false, x: 0.02, y: -0.08, z: -0.99),
            .inactive
        )

        // 1. Tent ("扣在桌上" · ∧): partially open hinge + outer cover screen rotated to LANDSCAPE (hinge at top, |x| high, desk angle z).
        XCTAssertEqual(
            classifier.classify(hingeStatus: .partiallyOpen, isHorizontalFoldActive: false, isOuterCoverScreen: true, x: -0.93, y: 0.05, z: -0.36),
            .duoTent
        )
        XCTAssertEqual(
            classifier.classify(hingeStatus: .partiallyOpen, isHorizontalFoldActive: false, isOuterCoverScreen: true, x: 0.90, y: -0.05, z: 0.43),
            .duoTent
        )

        // Holding outer cover screen UPRIGHT in portrait (hinge on vertical side, |y| high) is NOT ∧ Tent.
        XCTAssertEqual(
            classifier.classify(hingeStatus: .partiallyOpen, isHorizontalFoldActive: false, isOuterCoverScreen: true, x: 0.0, y: -0.94, z: -0.34),
            .inactive
        )
        // Flat on desk (|z| > 0.70) on outer cover screen is NOT Tent.
        XCTAssertEqual(
            classifier.classify(hingeStatus: .partiallyOpen, isHorizontalFoldActive: false, isOuterCoverScreen: true, x: 0.05, y: -0.10, z: -0.99),
            .inactive
        )
        // Book mode (partially open inner screen with vertical crease, not horizontal) is NOT StandBy.
        XCTAssertEqual(
            classifier.classify(hingeStatus: .partiallyOpen, isHorizontalFoldActive: false, isOuterCoverScreen: false, x: -0.93, y: 0.05, z: -0.36),
            .inactive
        )

        // 2. Tabletop ("立在桌上" · L): partially open hinge + horizontal fold crease — works with IMU in flat base OR angled upper lid.
        XCTAssertEqual(
            classifier.classify(hingeStatus: .partiallyOpen, isHorizontalFoldActive: true, isOuterCoverScreen: false, x: 0.02, y: -0.08, z: -0.99),
            .duoTabletop
        )
        XCTAssertEqual(
            classifier.classify(hingeStatus: .partiallyOpen, isHorizontalFoldActive: true, isOuterCoverScreen: false, x: 0.03, y: -0.88, z: -0.47),
            .duoTabletop
        )

        // Hand-held shaking / acceleration jitter (|g| = 1.25) is rejected.
        XCTAssertEqual(
            classifier.classify(hingeStatus: .partiallyOpen, isHorizontalFoldActive: false, isOuterCoverScreen: true, x: -1.18, y: 0.0, z: -0.42),
            .inactive
        )

        // Hold-duration hysteresis prevents transient folds from flashing StandBy.
        XCTAssertNil(
            classifier.ingest(hingeStatus: .partiallyOpen, isHorizontalFoldActive: false, isOuterCoverScreen: true, x: -0.93, y: 0.05, z: -0.36, at: t0)
        )
        XCTAssertNil(
            classifier.ingest(hingeStatus: .partiallyOpen, isHorizontalFoldActive: false, isOuterCoverScreen: true, x: -0.93, y: 0.05, z: -0.36, at: t0.addingTimeInterval(0.5))
        )
        XCTAssertEqual(
            classifier.ingest(hingeStatus: .partiallyOpen, isHorizontalFoldActive: false, isOuterCoverScreen: true, x: -0.93, y: 0.05, z: -0.36, at: t0.addingTimeInterval(0.9)),
            .duoTent
        )
    }

    func testPreferencesPersistDuoHalfFoldStandBySetting() throws {
        let suite = "test.deskstand.duo.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))

        let prefs1 = DeskStandPreferences(storageKey: "prefs", defaults: defaults, defaultPageID: "console")
        XCTAssertTrue(prefs1.duoHalfFoldStandByEnabled)
        prefs1.duoHalfFoldStandByEnabled = false

        let prefs2 = DeskStandPreferences(storageKey: "prefs", defaults: defaults, defaultPageID: "console")
        XCTAssertFalse(prefs2.duoHalfFoldStandByEnabled)

        prefs2.reset(defaultPageID: "console")
        XCTAssertTrue(prefs2.duoHalfFoldStandByEnabled)
    }

    func testEdgeMarginResolverReclaimsOppositeDynamicIslandSideInLandscape() {
        let slabSafe = SwiftUI.EdgeInsets(top: 0, leading: 62, bottom: 21, trailing: 62)

        // Charging port on right (.landscapeRight -> Dynamic Island on .leading), no corner exit button:
        let leadingCutout = DeskStandEdgeMarginResolver.resolve(
            safeArea: slabSafe,
            occlusion: SwiftUI.EdgeInsets(),
            isLandscape: true,
            posture: .slabLandscape,
            cutoutEdge: .leading,
            reservesCornerExitGutter: false
        )
        XCTAssertEqual(leadingCutout.leading, 54, accuracy: 0.5)
        XCTAssertEqual(leadingCutout.trailing, 14, accuracy: 0.5)
        XCTAssertEqual(leadingCutout.top, 0)
        XCTAssertEqual(leadingCutout.bottom, 0)

        // Charging port on left (.landscapeLeft -> Dynamic Island on .trailing), no corner exit button:
        let trailingCutout = DeskStandEdgeMarginResolver.resolve(
            safeArea: slabSafe,
            occlusion: SwiftUI.EdgeInsets(),
            isLandscape: true,
            posture: .slabLandscape,
            cutoutEdge: .trailing,
            reservesCornerExitGutter: false
        )
        XCTAssertEqual(trailingCutout.leading, 14, accuracy: 0.5)
        XCTAssertEqual(trailingCutout.trailing, 54, accuracy: 0.5)

        // Opt-in corner exit button adds 50pt gutter on trailing edge only when requested:
        let withCornerExit = DeskStandEdgeMarginResolver.resolve(
            safeArea: slabSafe,
            occlusion: SwiftUI.EdgeInsets(),
            isLandscape: true,
            posture: .slabLandscape,
            cutoutEdge: .leading,
            reservesCornerExitGutter: true
        )
        XCTAssertEqual(withCornerExit.leading, 54, accuracy: 0.5)
        XCTAssertEqual(withCornerExit.trailing, 64, accuracy: 0.5)

        // iPhone Duo Tent outer cover (safeArea = 0, camera punch-hole occlusion = 44pt trailing):
        let duoTent = DeskStandEdgeMarginResolver.resolve(
            safeArea: SwiftUI.EdgeInsets(),
            occlusion: SwiftUI.EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 44),
            isLandscape: true,
            posture: .duoTent,
            cutoutEdge: .trailing,
            reservesCornerExitGutter: true
        )
        XCTAssertEqual(duoTent.leading, 0)
        XCTAssertEqual(duoTent.trailing, 44)

        // Unknown cutout edge falls back safely to symmetric safeArea insets:
        let fallback = DeskStandEdgeMarginResolver.resolve(
            safeArea: slabSafe,
            occlusion: SwiftUI.EdgeInsets(),
            isLandscape: true,
            posture: .slabLandscape,
            cutoutEdge: .none,
            reservesCornerExitGutter: false
        )
        XCTAssertEqual(fallback.leading, 62)
        XCTAssertEqual(fallback.trailing, 62)
    }

    #if canImport(UIKit) && os(iOS)
    func testCutoutEdgeMapsUIKitLandscapeOrientations() {
        XCTAssertEqual(DeskStandCutoutEdge.from(interfaceOrientation: .landscapeRight), .leading)
        XCTAssertEqual(DeskStandCutoutEdge.from(interfaceOrientation: .landscapeLeft), .trailing)
        XCTAssertEqual(DeskStandCutoutEdge.from(interfaceOrientation: .portrait), .none)
    }
    #endif
}
