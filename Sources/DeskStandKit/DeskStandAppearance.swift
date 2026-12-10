import Foundation
import Observation
import SwiftUI

/// Visual display tone for an OLED desk stand session.
public enum DeskStandTone: String, Codable, CaseIterable, Hashable, Sendable {
    /// Full-color themed OLED surface.
    case oled
    /// Low-blue-light deep crimson monochrome filter for night desks and nightstands.
    case nightRed

    public var toggled: DeskStandTone {
        self == .oled ? .nightRed : .oled
    }
}

/// Size preset for the pinned clock block on a StandBy console.
public enum DeskStandClockSize: String, Codable, CaseIterable, Hashable, Sendable {
    /// Compact single-line header clock maximizing space for two side widgets.
    case compact
    /// Balanced two-line clock with date and two side widgets.
    case standard
    /// Monumental StandBy clock occupying the upper half of the side column above one widget.
    case large
}

/// Descriptor for one swipeable page inside `DeskStandStage`.
public struct DeskStandPage: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let symbol: String

    public init(id: String, title: String, symbol: String) {
        self.id = id
        self.title = title
        self.symbol = symbol
    }
}

/// Live presentation context passed by `DeskStandContainer` into its desk view.
public struct DeskStandContext: Sendable {
    /// `true` when the user opened Desk Mode explicitly (e.g. from a menu); `false` when triggered by rotation.
    public let isManual: Bool
    /// `true` when the container viewport is currently landscape.
    public let isLandscape: Bool
    /// Current container viewport size in points.
    public let containerSize: CGSize
    private let onExit: @MainActor @Sendable () -> Void

    public init(
        isManual: Bool,
        isLandscape: Bool,
        containerSize: CGSize,
        onExit: @escaping @MainActor @Sendable () -> Void = {}
    ) {
        self.isManual = isManual
        self.isLandscape = isLandscape
        self.containerSize = containerSize
        self.onExit = onExit
    }

    @MainActor
    public func exit() {
        onExit()
    }
}

/// Persisted user preferences for a `DeskStandKit` session.
@Observable
@MainActor
public final class DeskStandPreferences {
    public var tone: DeskStandTone {
        didSet { save() }
    }
    public var isDimmed: Bool {
        didSet { save() }
    }
    public var keepAwake: Bool {
        didSet { save() }
    }
    public var selectedPageID: String {
        didSet { save() }
    }
    public var autoLandscapeEnabled: Bool {
        didSet { save() }
    }
    /// Allows Desk Mode to detect physical landscape via accelerometer and rotate even when Portrait Lock is on.
    public var bypassPortraitLock: Bool {
        didSet { save() }
    }
    public var clockSize: DeskStandClockSize {
        didSet { save() }
    }

    private let storageKey: String
    private let defaults: UserDefaults?
    private var isLoading: Bool

    public init(
        storageKey: String = "deskstand.preferences.v1",
        defaults: UserDefaults = .standard,
        inMemory: Bool = false,
        defaultTone: DeskStandTone = .oled,
        defaultDimmed: Bool = false,
        defaultKeepAwake: Bool = true,
        defaultPageID: String = "",
        defaultAutoLandscape: Bool = true,
        defaultBypassPortraitLock: Bool = true,
        defaultClockSize: DeskStandClockSize = .standard
    ) {
        self.storageKey = storageKey
        self.defaults = inMemory ? nil : defaults
        self.isLoading = true
        self.tone = defaultTone
        self.isDimmed = defaultDimmed
        self.keepAwake = defaultKeepAwake
        self.selectedPageID = defaultPageID
        self.autoLandscapeEnabled = defaultAutoLandscape
        self.bypassPortraitLock = defaultBypassPortraitLock
        self.clockSize = defaultClockSize

        if let data = self.defaults?.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(Snapshot.self, from: data) {
            self.tone = decoded.tone
            self.isDimmed = decoded.isDimmed
            self.keepAwake = decoded.keepAwake
            self.selectedPageID = decoded.selectedPageID
            self.autoLandscapeEnabled = decoded.autoLandscapeEnabled
            self.bypassPortraitLock = decoded.bypassPortraitLock ?? defaultBypassPortraitLock
            self.clockSize = decoded.clockSize ?? defaultClockSize
        }
        self.isLoading = false
    }

    public func toggleNightRed() {
        tone = tone.toggled
    }

    public func reset(defaultPageID: String = "") {
        tone = .oled
        isDimmed = false
        keepAwake = true
        selectedPageID = defaultPageID
        autoLandscapeEnabled = true
        bypassPortraitLock = true
        clockSize = .standard
    }

    private func save() {
        guard !isLoading, let defaults else { return }
        let snapshot = Snapshot(
            tone: tone,
            isDimmed: isDimmed,
            keepAwake: keepAwake,
            selectedPageID: selectedPageID,
            autoLandscapeEnabled: autoLandscapeEnabled,
            bypassPortraitLock: bypassPortraitLock,
            clockSize: clockSize
        )
        if let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: storageKey)
        }
    }

    private struct Snapshot: Codable {
        var tone: DeskStandTone
        var isDimmed: Bool
        var keepAwake: Bool
        var selectedPageID: String
        var autoLandscapeEnabled: Bool
        var bypassPortraitLock: Bool?
        var clockSize: DeskStandClockSize?
    }
}
