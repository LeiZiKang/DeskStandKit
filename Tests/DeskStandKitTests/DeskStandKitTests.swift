import XCTest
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

        let prefs2 = DeskStandPreferences(storageKey: "prefs", defaults: defaults, defaultPageID: "console")
        XCTAssertEqual(prefs2.tone, .nightRed)
        XCTAssertTrue(prefs2.isDimmed)
        XCTAssertFalse(prefs2.keepAwake)
        XCTAssertEqual(prefs2.selectedPageID, "focus")
        XCTAssertFalse(prefs2.autoLandscapeEnabled)

        prefs2.reset(defaultPageID: "console")
        XCTAssertEqual(prefs2.tone, .oled)
        XCTAssertFalse(prefs2.isDimmed)
        XCTAssertTrue(prefs2.keepAwake)
        XCTAssertEqual(prefs2.selectedPageID, "console")
        XCTAssertTrue(prefs2.autoLandscapeEnabled)
    }
}
