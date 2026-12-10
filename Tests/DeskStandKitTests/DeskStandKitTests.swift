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

    func testSlotStoreAssignsSwapsPersistsAndEnforcesSizeCompatibility() throws {
        enum SampleWidget: String, DeskStandWidgetKind {
            case hrv, rhr, caffeine, sleep, hr
        }

        let slots: [DeskStandSlotSpec<SampleWidget>] = [
            .init(id: "leftMedium", title: "Side", size: .medium, defaultWidget: .caffeine),
            .init(id: "hero1", title: "Hero 1", size: .hero, defaultWidget: .hrv),
            .init(id: "hero2", title: "Hero 2", size: .hero, defaultWidget: .rhr),
            .init(id: "mini1", title: "Mini 1", size: .mini, defaultWidget: .hr)
        ]
        let descriptors: [DeskStandWidgetDescriptor<SampleWidget>] = [
            .init(kind: .hrv, title: "HRV", summary: "HRV", symbol: "waveform", tint: .teal),
            .init(kind: .rhr, title: "RHR", summary: "RHR", symbol: "heart", tint: .red),
            .init(kind: .caffeine, title: "Caffeine", summary: "Caffeine", symbol: "cup.and.saucer", tint: .brown, supportedSizes: [.medium, .hero]),
            .init(kind: .sleep, title: "Sleep", summary: "Sleep", symbol: "bed.double", tint: .indigo),
            .init(kind: .hr, title: "HR", summary: "HR", symbol: "heart.fill", tint: .pink)
        ]

        let suite = "test.deskstand.slots.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let store1 = DeskStandSlotStore(slots: slots, descriptors: descriptors, storageKey: "slots", defaults: defaults)

        // Swapping hero1 with hero2's existing widget swaps them cleanly without duplicating.
        store1.assign(.rhr, to: "hero1")
        XCTAssertEqual(store1.widget(for: "hero1"), .rhr)
        XCTAssertEqual(store1.widget(for: "hero2"), .hrv)

        // Assigning an incompatible size (.caffeine does not support .mini) is ignored safely.
        store1.assign(.caffeine, to: "mini1")
        XCTAssertEqual(store1.widget(for: "mini1"), .hr)

        // Assigning .sleep to leftMedium persists cleanly across reloads.
        store1.assign(.sleep, to: "leftMedium")
        let store2 = DeskStandSlotStore(slots: slots, descriptors: descriptors, storageKey: "slots", defaults: defaults)
        XCTAssertEqual(store2.widget(for: "leftMedium"), .sleep)
        XCTAssertEqual(store2.widget(for: "hero1"), .rhr)
        XCTAssertEqual(store2.widget(for: "hero2"), .hrv)

        store2.resetToDefaults()
        XCTAssertEqual(store2.widget(for: "leftMedium"), .caffeine)
        XCTAssertEqual(store2.widget(for: "hero1"), .hrv)
    }

    func testCrossSizeSwapAndDragSessionLifecycle() {
        enum SampleWidget: String, DeskStandWidgetKind {
            case hrv, caffeine, hr
        }
        let slots: [DeskStandSlotSpec<SampleWidget>] = [
            .init(id: "left", title: "Side", size: .medium, defaultWidget: .caffeine),
            .init(id: "hero1", title: "Hero 1", size: .hero, defaultWidget: .hrv),
            .init(id: "mini1", title: "Mini 1", size: .mini, defaultWidget: .hr)
        ]
        let descriptors: [DeskStandWidgetDescriptor<SampleWidget>] = [
            .init(kind: .hrv, title: "HRV", summary: "HRV", symbol: "waveform", tint: .teal),
            .init(kind: .caffeine, title: "Caffeine", summary: "Caffeine", symbol: "cup.and.saucer", tint: .brown, supportedSizes: [.medium, .hero]),
            .init(kind: .hr, title: "HR", summary: "HR", symbol: "heart.fill", tint: .pink)
        ]
        let store = DeskStandSlotStore(slots: slots, descriptors: descriptors, inMemory: true)

        XCTAssertTrue(store.canSwap("left", with: "hero1"))
        // .caffeine does not support .mini, so swapping left <-> mini1 is blocked.
        XCTAssertFalse(store.canSwap("left", with: "mini1"))

        let session = DeskStandSlotDragSession()
        session.updateFrame(CGRect(x: 0, y: 0, width: 220, height: 110), for: "left")
        session.updateFrame(CGRect(x: 240, y: 0, width: 260, height: 220), for: "hero1")
        session.updateFrame(CGRect(x: 240, y: 230, width: 120, height: 80), for: "mini1")

        session.beginDrag(slotID: "left", fingerInStage: CGPoint(x: 100, y: 50))
        XCTAssertEqual(session.draggedSlotID, "left")

        // Hovering incompatible mini1 does not highlight.
        session.updateDrag(slotID: "left", fingerInStage: CGPoint(x: 280, y: 260)) { s, t in
            store.canSwap(s, with: t)
        }
        XCTAssertNil(session.hoveredSlotID)

        // Hovering compatible hero1 highlights and swaps on release.
        session.updateDrag(slotID: "left", fingerInStage: CGPoint(x: 320, y: 100)) { s, t in
            store.canSwap(s, with: t)
        }
        XCTAssertEqual(session.hoveredSlotID, "hero1")

        session.endDrag(slotID: "left") { s, t in
            store.swapSlots(s, t)
        }
        XCTAssertNil(session.draggedSlotID)
        XCTAssertNil(session.hoveredSlotID)
        XCTAssertEqual(store.widget(for: "left"), .hrv)
        XCTAssertEqual(store.widget(for: "hero1"), .caffeine)
    }

    func testMotionClassifierRequiresHoldDurationAndIgnoresFlatTable() {
        var classifier = DeskStandMotionClassifier(holdDuration: 0.65)
        let t0 = Date(timeIntervalSince1970: 1_765_000_000)

        // Flat on desk (z = -0.95) is ignored as ambiguous.
        XCTAssertEqual(classifier.classify(x: 0.2, y: 0.1, z: -0.95), .ambiguous)

        // First landscape sample starts timer, does not settle yet.
        XCTAssertNil(classifier.ingest(x: -0.92, y: -0.1, z: -0.2, at: t0))
        XCTAssertNil(classifier.ingest(x: -0.91, y: -0.1, z: -0.2, at: t0.addingTimeInterval(0.40)))
        // Holding >= 0.65s settles to landscapeLeft.
        XCTAssertEqual(
            classifier.ingest(x: -0.93, y: -0.05, z: -0.15, at: t0.addingTimeInterval(0.70)),
            .landscapeLeft
        )

        // Returning upright settles to portrait after holdDuration.
        XCTAssertNil(classifier.ingest(x: 0.05, y: -0.95, z: -0.2, at: t0.addingTimeInterval(1.0)))
        XCTAssertEqual(
            classifier.ingest(x: 0.02, y: -0.96, z: -0.18, at: t0.addingTimeInterval(1.75)),
            .portrait
        )
    }
}
