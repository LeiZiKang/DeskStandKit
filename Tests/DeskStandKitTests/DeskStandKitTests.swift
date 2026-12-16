import XCTest
import Observation
import Synchronization
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif
@testable import DeskStandKit

@MainActor
final class DeskStandKitTests: XCTestCase {
    private func touchContext(
        wide: Bool = false, hinge: Bool = false, fold: Bool = false,
        manual: Bool = false, motion: Bool = true, enabled: Bool = true
    ) -> DeskStandTouchGate.Context {
        .init(canMonitor: enabled, isManual: manual, hasAccelerometer: motion,
              isWideScreen: wide, isPartiallyOpen: hinge, isHorizontalFoldActive: fold)
    }

    private func changesSuppression(_ gate: DeskStandTouchGate, during action: () -> Void) -> Bool {
        let changed = Mutex(false)
        withObservationTracking {
            _ = gate.isSuppressingAutoOpen
        } onChange: {
            changed.withLock { $0 = true }
        }
        action()
        return changed.withLock { $0 }
    }

    func testPortraitTouchesSuppressMotionWithoutObservationChanges() {
        var now = ContinuousClock.now
        let gate = DeskStandTouchGate(now: { now })
        var motion: [Bool] = []
        gate.configure(touchContext()) { motion.append($0) }

        XCTAssertFalse(changesSuppression(gate) {
            gate.touchChanged(true)
            now += .seconds(12)
            XCTAssertNil(gate.refreshCooldown())
            XCTAssertTrue(gate.isSuppressingAutoOpen)
            gate.touchChanged(false)
            now += .milliseconds(3499)
            XCTAssertEqual(gate.refreshCooldown(), .milliseconds(1))
            XCTAssertTrue(gate.isSuppressingAutoOpen)
            now += .milliseconds(1)
            XCTAssertNil(gate.refreshCooldown())
            XCTAssertFalse(gate.isSuppressingAutoOpen)
        })
        XCTAssertEqual(motion, [false, true, false])
    }

    func testScheduledTimerClearsMotionAfterDeadline() async {
        var now = ContinuousClock.now
        let gate = DeskStandTouchGate(now: { now })
        var motion: [Bool] = []
        gate.configure(touchContext()) { motion.append($0) }
        gate.recordPortraitTouch()
        now += .milliseconds(3500)
        let timeout = ContinuousClock.now.advanced(by: .seconds(2))
        while gate.isSuppressingAutoOpen && ContinuousClock.now < timeout {
            await Task.yield()
        }
        XCTAssertEqual(motion, [false, true, false])
        XCTAssertFalse(gate.isSuppressingAutoOpen)
    }

    func testRotationAndFoldsUseLiveCooldownAndNotifyOnceOnExpiry() {
        for context in [touchContext(wide: true), touchContext(hinge: true), touchContext(fold: true)] {
            var now = ContinuousClock.now
            let gate = DeskStandTouchGate(now: { now })
            gate.configure(touchContext()) { _ in }
            gate.touchChanged(true)
            gate.touchChanged(false)
            now += .seconds(3)
            // The first eligible frame precedes the geometry change callback.
            XCTAssertTrue(gate.isSuppressingAutoOpen)
            XCTAssertFalse(changesSuppression(gate) {
                gate.configure(context) { _ in }
                gate.touchChanged(true)
                now += .seconds(1)
                XCTAssertNil(gate.refreshCooldown())
                XCTAssertTrue(gate.isSuppressingAutoOpen)
                gate.touchChanged(false)
                XCTAssertEqual(gate.refreshCooldown(), .milliseconds(3500))
            })
            now += .milliseconds(3500)
            XCTAssertTrue(changesSuppression(gate) { XCTAssertNil(gate.refreshCooldown()) })
            XCTAssertFalse(gate.isSuppressingAutoOpen)
            XCTAssertTrue(changesSuppression(gate) { gate.touchChanged(true) })
        }
    }

    func testLeavingEligibleGeometryOrDisablingPolicySilencesExpiry() {
        for context in [touchContext(), touchContext(wide: true, enabled: false)] {
            var now = ContinuousClock.now
            let gate = DeskStandTouchGate(now: { now })
            gate.configure(touchContext(wide: true)) { _ in }
            gate.recordPortraitTouch()
            gate.configure(context) { _ in }
            now += .seconds(4)
            XCTAssertFalse(changesSuppression(gate) { XCTAssertNil(gate.refreshCooldown()) })
            XCTAssertFalse(gate.isSuppressingAutoOpen)
        }
    }

    func testManualPresentationBypassesMotionCooldownAndSimulatorExitRestartsIt() {
        var now = ContinuousClock.now
        let gate = DeskStandTouchGate(now: { now })
        var coolingDown = false
        gate.configure(touchContext()) { coolingDown = $0 }
        gate.touchChanged(true)
        XCTAssertTrue(coolingDown)
        gate.configure(touchContext(wide: true, manual: true)) { coolingDown = $0 }
        XCTAssertFalse(coolingDown)
        gate.touchChanged(false)
        now += .seconds(2)
        gate.recordPortraitTouch()
        gate.configure(touchContext(wide: true, motion: false)) { coolingDown = $0 }
        XCTAssertTrue(coolingDown)
        XCTAssertEqual(gate.refreshCooldown(), .milliseconds(3500))
        gate.configure(touchContext(motion: false)) { coolingDown = $0 }
        now += .milliseconds(3500)
        let rotationChanged = Mutex(false)
        withObservationTracking {
            XCTAssertTrue(gate.isSuppressingSimulatedRotation)
        } onChange: {
            rotationChanged.withLock { $0 = true }
        }
        XCTAssertFalse(changesSuppression(gate) { XCTAssertNil(gate.refreshCooldown()) })
        XCTAssertTrue(rotationChanged.withLock { $0 })
        XCTAssertFalse(gate.isSuppressingSimulatedRotation)
        XCTAssertFalse(coolingDown)
        XCTAssertFalse(gate.isSuppressingAutoOpen)
    }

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
