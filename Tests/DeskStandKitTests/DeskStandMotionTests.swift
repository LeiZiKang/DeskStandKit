import XCTest
#if canImport(UIKit)
import UIKit
#endif
@testable import DeskStandKit

@MainActor
final class DeskStandMotionTests: XCTestCase {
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
}
