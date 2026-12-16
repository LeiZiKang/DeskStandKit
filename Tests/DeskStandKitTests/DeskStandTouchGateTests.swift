import XCTest
import Observation
import Synchronization
@testable import DeskStandKit

@MainActor
final class DeskStandTouchGateTests: XCTestCase {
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
        XCTAssertTrue(changesSuppression(gate) { XCTAssertNil(gate.refreshCooldown()) })
        XCTAssertTrue(rotationChanged.withLock { $0 })
        XCTAssertFalse(gate.isSuppressingSimulatedRotation)
        XCTAssertFalse(coolingDown)
        XCTAssertFalse(gate.isSuppressingAutoOpen)
    }

    func testManualExitNotifiesBothObserversBeforeLayoutChanges() {
        for wide in [false, true] {
            var now = ContinuousClock.now
            let gate = DeskStandTouchGate(now: { now })
            gate.configure(touchContext(wide: wide, manual: true, motion: false)) { _ in }
            let rotationChanged = Mutex(false)
            withObservationTracking {
                _ = gate.isSuppressingSimulatedRotation
            } onChange: {
                rotationChanged.withLock { $0 = true }
            }
            XCTAssertTrue(changesSuppression(gate) {
                gate.prepareForExit(isManual: true, isLandscape: wide, hasAccelerometer: false) {
                    XCTFail("Unexpected motion dismissal")
                }
            })
            XCTAssertTrue(rotationChanged.withLock { $0 })
            XCTAssertTrue(gate.isSuppressingSimulatedRotation)
            gate.configure(touchContext(motion: false)) { _ in }
            now += .milliseconds(3499)
            XCTAssertEqual(gate.refreshCooldown(), .milliseconds(1))
            now += .milliseconds(1)
            XCTAssertTrue(changesSuppression(gate) { XCTAssertNil(gate.refreshCooldown()) })
            XCTAssertFalse(gate.isSuppressingSimulatedRotation)
        }
    }

    func testMotionDevicePortraitTouchNeverInvalidatesEitherObserver() {
        var now = ContinuousClock.now
        let gate = DeskStandTouchGate(now: { now })
        gate.configure(touchContext()) { _ in }
        let notifications = Mutex(0)
        withObservationTracking {
            _ = gate.isSuppressingSimulatedRotation
            _ = gate.isSuppressingAutoOpen
        } onChange: {
            notifications.withLock { $0 += 1 }
        }
        for _ in 0..<10 {
            gate.touchChanged(true)
            gate.touchChanged(false)
            now += .seconds(4)
            XCTAssertNil(gate.refreshCooldown())
        }
        XCTAssertEqual(notifications.withLock { $0 }, 0)
    }

    func testManualExitUsesMotionDismissalOnDevice() {
        for wide in [false, true] {
            let gate = DeskStandTouchGate()
            var dismissed = false
            gate.prepareForExit(isManual: true, isLandscape: wide, hasAccelerometer: true) { dismissed = true }
            XCTAssertTrue(dismissed)
            XCTAssertFalse(gate.isSuppressingAutoOpen)
        }
    }
}
