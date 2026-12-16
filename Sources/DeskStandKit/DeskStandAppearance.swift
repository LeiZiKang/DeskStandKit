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

    public let isConsole: Bool

    public init(id: String, title: String, symbol: String, isConsole: Bool = false) {
        self.isConsole = isConsole
        self.id = id
        self.title = title
        self.symbol = symbol
    }
}

/// Live presentation context passed by `DeskStandContainer` into its desk view.
public struct DeskStandContext: Sendable {
    /// `true` when the user opened Desk Mode explicitly (e.g. from a menu); `false` when triggered by rotation or fold.
    public let isManual: Bool
    /// `true` when the container viewport is currently landscape.
    public let isLandscape: Bool
    /// Resolved physical StandBy posture (`.slabLandscape`, `.duoTent`, `.duoTabletop`, or `.inactive` when manual portrait).
    public let posture: DeskStandPosture
    /// Active hinge fold-crease division when a foldable device is half-folded, or `nil`.
    public let foldDivision: DeskStandFoldDivision?
    /// Extra edge insets needed to keep cards/handles clear of corner hardware occlusions
    /// (such as iPhone Duo's outer-cover camera punch-hole via `reservedRegions(kind: .occlusion)`).
    public let occlusionInsets: EdgeInsets
    /// System safe-area insets captured by `DeskStandContainer` before entering the full-bleed stage.
    public let safeAreaInsets: EdgeInsets
    /// Physical landscape edge holding the Dynamic Island or sensor housing, when known.
    public let cutoutEdge: DeskStandCutoutEdge
    /// Current container viewport size in points.
    public let containerSize: CGSize
    private let onExit: @MainActor @Sendable () -> Void

    public init(
        isManual: Bool,
        isLandscape: Bool,
        posture: DeskStandPosture = .slabLandscape,
        foldDivision: DeskStandFoldDivision? = nil,
        occlusionInsets: EdgeInsets = EdgeInsets(),
        safeAreaInsets: EdgeInsets = EdgeInsets(),
        cutoutEdge: DeskStandCutoutEdge = .none,
        containerSize: CGSize,
        onExit: @escaping @MainActor @Sendable () -> Void = {}
    ) {
        self.isManual = isManual
        self.isLandscape = isLandscape
        self.posture = posture
        self.foldDivision = foldDivision
        self.occlusionInsets = occlusionInsets
        self.safeAreaInsets = safeAreaInsets
        self.cutoutEdge = cutoutEdge
        self.containerSize = containerSize
        self.onExit = onExit
    }

    @MainActor
    public func exit() {
        onExit()
    }
}

public enum DeskStandAutoTriggerPolicy: String, Codable, CaseIterable, Hashable, Sendable {
    case chargingOnly
    case stationaryStand
    case manualOnly

    func allowsAutoOpen(isCharging: Bool, hasAccelerometer: Bool) -> Bool {
        switch self {
        case .chargingOnly: isCharging || !hasAccelerometer
        case .stationaryStand: true
        case .manualOnly: false
        }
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
    public var autoTriggerPolicy: DeskStandAutoTriggerPolicy {
        didSet { save() }
    }
    public var autoLandscapeEnabled: Bool {
        get { autoTriggerPolicy != .manualOnly }
        set {
            guard newValue != autoLandscapeEnabled else { return }
            autoTriggerPolicy = newValue ? .chargingOnly : .manualOnly
        }
    }
    /// Allows Desk Mode to detect physical landscape via accelerometer and rotate even when Portrait Lock is on.
    public var bypassPortraitLock: Bool {
        didSet { save() }
    }
    /// Automatically activates Desk StandBy when iPhone Duo rests half-folded in Tent (inverted-V) or Tabletop (L-shape) posture.
    public var duoHalfFoldStandByEnabled: Bool {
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
        defaultDuoHalfFoldStandBy: Bool = true,
        defaultClockSize: DeskStandClockSize = .standard
    ) {
        self.storageKey = storageKey
        self.defaults = inMemory ? nil : defaults
        self.isLoading = true
        self.tone = defaultTone
        self.isDimmed = defaultDimmed
        self.keepAwake = defaultKeepAwake
        self.selectedPageID = defaultPageID
        self.autoTriggerPolicy = defaultAutoLandscape ? .chargingOnly : .manualOnly
        self.bypassPortraitLock = defaultBypassPortraitLock
        self.duoHalfFoldStandByEnabled = defaultDuoHalfFoldStandBy
        self.clockSize = defaultClockSize

        if let data = self.defaults?.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(Snapshot.self, from: data) {
            self.tone = decoded.tone
            self.isDimmed = decoded.isDimmed
            self.keepAwake = decoded.keepAwake
            self.selectedPageID = decoded.selectedPageID
            self.autoTriggerPolicy = decoded.autoTriggerPolicy
                ?? (decoded.autoLandscapeEnabled == false ? .manualOnly : .chargingOnly)
            self.bypassPortraitLock = decoded.bypassPortraitLock ?? defaultBypassPortraitLock
            self.duoHalfFoldStandByEnabled = decoded.duoHalfFoldStandByEnabled ?? defaultDuoHalfFoldStandBy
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
        autoTriggerPolicy = .chargingOnly
        bypassPortraitLock = true
        duoHalfFoldStandByEnabled = true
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
            autoTriggerPolicy: autoTriggerPolicy,
            bypassPortraitLock: bypassPortraitLock,
            duoHalfFoldStandByEnabled: duoHalfFoldStandByEnabled,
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
        var autoLandscapeEnabled: Bool?
        var autoTriggerPolicy: DeskStandAutoTriggerPolicy?
        var bypassPortraitLock: Bool?
        var duoHalfFoldStandByEnabled: Bool?
        var clockSize: DeskStandClockSize?
    }
}
