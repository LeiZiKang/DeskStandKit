import Foundation
import Observation
#if canImport(CoreMotion)
import CoreMotion
#endif
#if canImport(UIKit)
import UIKit
#endif

/// Active physical StandBy posture resolved by `DeskStandKit`.
public enum DeskStandPosture: String, Codable, Equatable, Hashable, Sendable {
    /// Not in an automatic StandBy posture.
    case inactive
    /// Standard sideways landscape StandBy (slab iPhone or full unfolded screen).
    case slabLandscape
    /// iPhone Duo inverted-V "tent" posture resting on a desk with only the outer cover screen active.
    case duoTent
    /// iPhone Duo L-shape "tabletop" posture with the inner screen split horizontally across the hinge crease.
    case duoTabletop

    public var isDuoHalfFold: Bool {
        self == .duoTent || self == .duoTabletop
    }
}

/// Pure, unit-testable classifier distinguishing iPhone Duo half-fold StandBy postures:
/// 1. Tent ("扣在桌上"): outer cover screen active, no inner horizontal fold crease, angled steadily on desk (~50–85°).
/// 2. Tabletop ("立在桌上"): inner screen active with horizontal fold crease (`DuoFoldAxis.horizontal`), resting steadily
///    regardless of whether the IMU sits in the flat base (`|z| >= 0.72`) or the angled upright half.
public struct DeskStandDuoPostureClassifier: Sendable {
    public var holdDuration: TimeInterval
    public var maxRestJitter: Double

    private var candidate: DeskStandPosture = .inactive
    private var candidateSince: Date?

    public init(holdDuration: TimeInterval = 0.85, maxRestJitter: Double = 0.08) {
        self.holdDuration = holdDuration
        self.maxRestJitter = maxRestJitter
    }

    /// Classifies a single instantaneous sample from hardware hinge status (`UIHinge.Status.partiallyOpen`),
    /// fold geometry (`reservedRegions(kind: .division)`), outer cover screen state, and accelerometer vector `(x, y, z)`.
    ///
    /// - Tent (`∧` "扣在桌上"): `hingeStatus == .partiallyOpen` + outer cover screen active + hinge rotated horizontally
    ///   at the top edge (`|x| >= 0.62`, `|y| < 0.55`) resting steadily at a desk angle (`0.08 <= |z| <= 0.68`).
    /// - Tabletop (`L` "立在桌上"): `hingeStatus == .partiallyOpen` + horizontal fold crease active, resting steadily
    ///   whether the IMU sits in the flat base (`|z| >= 0.72`) or the angled upper display (`|z| <= 0.68`).
    public func classify(
        hingeStatus: DeskStandHingeStatus,
        isHorizontalFoldActive: Bool,
        isOuterCoverScreen: Bool,
        x: Double,
        y: Double,
        z: Double
    ) -> DeskStandPosture {
        guard hingeStatus == .partiallyOpen else { return .inactive }
        let magnitude = (x * x + y * y + z * z).squareRoot()
        let jitter = abs(magnitude - 1.0)
        guard jitter <= maxRestJitter else { return .inactive }

        if isHorizontalFoldActive {
            let flatBase = abs(z) >= 0.72
            let angledLid = abs(z) <= 0.68 && (abs(y) >= 0.55 || abs(x) >= 0.55)
            return (flatBase || angledLid) ? .duoTabletop : .inactive
        }

        if isOuterCoverScreen {
            // Tent inverted-V ("扣在桌上"): the book hinge rotates to the TOP edge, placing the outer cover
            // screen in landscape (gravity primarily along ±x) at a steady desk angle (0.08 <= |z| <= 0.68).
            let angledTent = abs(z) >= 0.08 && abs(z) <= 0.68
            let hingeAtTopLandscape = abs(x) >= 0.62 && abs(y) < 0.55
            return (angledTent && hingeAtTopLandscape) ? .duoTent : .inactive
        }

        return .inactive
    }

    /// Feeds one sample with hold-duration hysteresis so brief hand folds never flash StandBy.
    public mutating func ingest(
        hingeStatus: DeskStandHingeStatus,
        isHorizontalFoldActive: Bool,
        isOuterCoverScreen: Bool,
        x: Double,
        y: Double,
        z: Double,
        at now: Date
    ) -> DeskStandPosture? {
        let reading = classify(
            hingeStatus: hingeStatus,
            isHorizontalFoldActive: isHorizontalFoldActive,
            isOuterCoverScreen: isOuterCoverScreen,
            x: x,
            y: y,
            z: z
        )
        if reading != candidate {
            candidate = reading
            candidateSince = now
            return nil
        }
        guard let since = candidateSince, now.timeIntervalSince(since) >= holdDuration else {
            return nil
        }
        return reading
    }

    public mutating func reset() {
        candidate = .inactive
        candidateSince = nil
    }
}

/// Discrete physical orientation classified from accelerometer gravity vectors.
public enum DeskStandPhysicalOrientation: Equatable, Sendable {
    case portrait
    case landscapeLeft
    case landscapeRight
    case ambiguous

    public var isLandscape: Bool {
        self == .landscapeLeft || self == .landscapeRight
    }

    public enum InterfaceOrientationSide: Sendable {
        case landscapeLeft, landscapeRight
    }

    /// UIKit names the interface rotation opposite to the physical device rotation.
    public var interfaceOrientationSide: InterfaceOrientationSide? {
        switch self {
        case .landscapeLeft: .landscapeRight
        case .landscapeRight: .landscapeLeft
        case .portrait, .ambiguous: nil
        }
    }
}

/// Pure, unit-testable gravity classifier with hold-duration hysteresis to ignore brief hand tilts.
public struct DeskStandMotionClassifier: Sendable {
    public var landscapeXThreshold: Double
    public var portraitYThreshold: Double
    public var maxFlatZ: Double
    public var holdDuration: TimeInterval

    private var candidate: DeskStandPhysicalOrientation = .ambiguous
    private var candidateSince: Date?
    private var previousSample: (x: Double, y: Double, z: Double)?

    public init(
        landscapeXThreshold: Double = 0.76,
        portraitYThreshold: Double = 0.70,
        maxFlatZ: Double = 0.52,
        holdDuration: TimeInterval = 1.45
    ) {
        self.landscapeXThreshold = landscapeXThreshold
        self.portraitYThreshold = portraitYThreshold
        self.maxFlatZ = maxFlatZ
        self.holdDuration = holdDuration
    }

    public func classify(x: Double, y: Double, z: Double) -> DeskStandPhysicalOrientation {
        // Recognize portrait pickup first across comfortable handheld reading tilts (up to ~53° from vertical)
        // so lifting the phone off a stand always exits StandBy promptly, while landscape entry stays conservative.
        if y <= -0.60 && abs(x) < 0.45 && abs(z) <= 0.80 {
            return .portrait
        }
        // Ignore nearly flat-on-table orientations for landscape entry so picking up or setting down doesn't jitter.
        guard abs(z) <= maxFlatZ else { return .ambiguous }
        if abs(x) >= landscapeXThreshold && abs(y) < 0.48 {
            guard z <= 0.14 && z >= -0.52 else { return .ambiguous }
            // Negative x puts the charging port on the right.
            return x < 0 ? .landscapeLeft : .landscapeRight
        }
        if y <= -portraitYThreshold && abs(x) < 0.45 {
            return .portrait
        }
        return .ambiguous
    }

    /// Feeds one gravity sample and returns a settled orientation only after it holds for `holdDuration`.
    public mutating func ingest(x: Double, y: Double, z: Double, at now: Date) -> DeskStandPhysicalOrientation? {
        let reading = classify(x: x, y: y, z: z)
        let previous = previousSample
        previousSample = (x, y, z)
        guard reading != .ambiguous else {
            candidate = .ambiguous
            candidateSince = nil
            return nil
        }
        let magnitude = (x * x + y * y + z * z).squareRoot()
        let delta = previous.map { abs(x - $0.x) + abs(y - $0.y) + abs(z - $0.z) } ?? 0
        guard reading == candidate, abs(magnitude - 1) <= 0.05, delta <= 0.045 else {
            candidate = reading
            candidateSince = now
            return nil
        }
        guard let since = candidateSince, now.timeIntervalSince(since) >= holdDuration else {
            return nil
        }
        return reading
    }

    public mutating func reset() {
        candidate = .ambiguous
        candidateSince = nil
        previousSample = nil
    }
}

/// Keep the chosen side through brief motion, but never reopen after an explicit exit.
struct DeskStandLandscapeState: Equatable {
    private(set) var side: DeskStandPhysicalOrientation?
    private(set) var isDismissed = false

    mutating func dismiss() {
        side = nil
        isDismissed = true
    }

    mutating func clearSidePreservingDismissal() {
        side = nil
    }

    mutating func resetDismissal() {
        isDismissed = false
    }

    mutating func update(_ orientation: DeskStandPhysicalOrientation?, coolingDown: Bool) {
        if orientation == .portrait { isDismissed = false }
        if coolingDown || isDismissed || orientation == .portrait {
            side = nil
        } else if let orientation, orientation.isLandscape {
            side = orientation
        }
    }
}

#if canImport(UIKit)
/// Coordinates temporary window-scene orientation overrides so Desk Mode can rotate to landscape
/// even when the user has iOS Portrait Orientation Lock enabled in Control Center.
@MainActor
public final class DeskStandOrientationController {
    public static let shared = DeskStandOrientationController()

    /// Optional mask returned by `UIApplicationDelegate.application(_:supportedInterfaceOrientationsFor:)`.
    public private(set) var supportedMaskOverride: UIInterfaceOrientationMask?

    private init() {}

    nonisolated public static func interfaceMask(for orientation: DeskStandPhysicalOrientation) -> UIInterfaceOrientationMask? {
        switch orientation.interfaceOrientationSide {
        case .landscapeLeft: .landscapeLeft
        case .landscapeRight: .landscapeRight
        case nil: nil
        }
    }

    public func requestLandscape(_ orientation: DeskStandPhysicalOrientation) {
        if let mask = Self.interfaceMask(for: orientation) { apply(mask: mask) }
    }

    /// Allows both landscape orientations (`.landscapeLeft` and `.landscapeRight`) so physical
    /// rotation and iPhone Duo's flat-hinge-on-top posture stay right-side up. If the active scene
    /// is still portrait, requests `preferredInitialSide` as the starting landscape direction.
    public func requestAnyLandscape(preferredInitialSide: DeskStandPhysicalOrientation = .landscapeLeft) {
        let initialMask = Self.interfaceMask(for: preferredInitialSide) ?? .landscapeRight
        let maskChanged = supportedMaskOverride != .landscape
        supportedMaskOverride = .landscape
        if maskChanged {
            notifySupportedOrientationsChanged()
        }
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            if !windowScene.effectiveGeometry.interfaceOrientation.isLandscape {
                windowScene.requestGeometryUpdate(.iOS(interfaceOrientations: initialMask))
            }
        }
    }

    /// Returns the preferred physical orientation for an initial landscape jump from portrait:
    /// iPhone Duo outer cover defaults to flat-hinge-on-top (`.landscapeRight` physical -> `.landscapeLeft` interface),
    /// while slab iPhones default to charging-port-right (`.landscapeLeft` physical -> `.landscapeRight` interface).
    nonisolated public static func preferredManualLandscape(isOuterCoverScreen: Bool) -> DeskStandPhysicalOrientation {
        isOuterCoverScreen ? .landscapeRight : .landscapeLeft
    }

    func allowRotation() {
        guard supportedMaskOverride != .allButUpsideDown else { return }
        supportedMaskOverride = .allButUpsideDown
        notifySupportedOrientationsChanged()
    }

    public func releaseToPortrait() {
        guard supportedMaskOverride != nil, supportedMaskOverride != .portrait else { return }
        apply(mask: .portrait)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard let self, self.supportedMaskOverride == .portrait else { return }
            self.supportedMaskOverride = nil
            self.notifySupportedOrientationsChanged()
        }
    }

    public func clearOverride() {
        guard supportedMaskOverride != nil else { return }
        supportedMaskOverride = nil
        notifySupportedOrientationsChanged()
    }

    private func apply(mask: UIInterfaceOrientationMask) {
        guard supportedMaskOverride != mask else { return }
        supportedMaskOverride = mask
        notifySupportedOrientationsChanged()
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            windowScene.requestGeometryUpdate(.iOS(interfaceOrientations: mask))
        }
    }

    private func notifySupportedOrientationsChanged() {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            }
        }
    }
}

/// Detects stable landscape and half-fold postures while Desk Mode is eligible.
@Observable
@MainActor
final class DeskStandMotionMonitor {
    #if canImport(CoreMotion)
    @ObservationIgnored private var motionManager: CMMotionManager?
    #endif
    enum Mode: Equatable {
        case off
        case landscape
        case duo(horizontalFold: Bool, outerCover: Bool)
    }

    @ObservationIgnored private var classifier: DeskStandMotionClassifier
    @ObservationIgnored private var duoClassifier: DeskStandDuoPostureClassifier
    private var mode: Mode
    private var landscape: DeskStandLandscapeState
    var settledLandscape: DeskStandPhysicalOrientation? { landscape.side }
    @ObservationIgnored var coolingDown: Bool
    private(set) var detectedDuoPosture: DeskStandPosture

    init() {
        #if canImport(CoreMotion)
        self.motionManager = nil
        #endif
        self.classifier = DeskStandMotionClassifier()
        self.duoClassifier = DeskStandDuoPostureClassifier()
        self.mode = .off
        self.landscape = DeskStandLandscapeState()
        self.coolingDown = false
        self.detectedDuoPosture = .inactive
    }

    var isAccelerometerAvailable: Bool {
        #if targetEnvironment(simulator)
        return false
        #elseif canImport(CoreMotion)
        return motionManager?.isAccelerometerAvailable ?? true
        #else
        return false
        #endif
    }

    func update(_ newMode: Mode) {
        guard mode != newMode else { return }
        stop()
        guard newMode != .off, isAccelerometerAvailable else { return }
        mode = newMode
        start()
    }

    func dismissLandscape() {
        landscape.dismiss()
        classifier.reset()
    }

    private func start() {
        #if canImport(CoreMotion)
        guard ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1" else { return }
        let manager = motionManager ?? CMMotionManager()
        motionManager = manager
        guard manager.isAccelerometerAvailable else { return }
        manager.accelerometerUpdateInterval = 0.35
        Self.startUpdates(on: manager, monitor: self)
        #endif
    }

    #if canImport(CoreMotion)
    nonisolated private static func startUpdates(on manager: CMMotionManager, monitor: DeskStandMotionMonitor) {
        manager.startAccelerometerUpdates(to: .main) { [weak monitor] data, _ in
            guard let accel = data?.acceleration else { return }
            Task { @MainActor [weak monitor] in
                monitor?.handleSample(x: accel.x, y: accel.y, z: accel.z)
            }
        }
    }
    #endif

    func resetDismissal() {
        landscape.resetDismissal()
    }

    func stop() {
        #if canImport(CoreMotion)
        if mode != .off { motionManager?.stopAccelerometerUpdates() }
        #endif
        mode = .off
        classifier.reset()
        duoClassifier.reset()
        landscape.clearSidePreservingDismissal()
        detectedDuoPosture = .inactive
    }

    private func handleSample(x: Double, y: Double, z: Double) {
        switch mode {
        case .off:
            return
        case .duo(let horizontalFold, let outerCover):
            if let posture = duoClassifier.ingest(
                hingeStatus: .partiallyOpen,
                isHorizontalFoldActive: horizontalFold,
                isOuterCoverScreen: outerCover,
                x: x, y: y, z: z, at: Date()
            ) {
                detectedDuoPosture = posture
            }
        case .landscape:
            let settled = classifier.ingest(x: x, y: y, z: z, at: Date())
            // Avoid invalidating the whole container on every accelerometer tick.
            var next = landscape
            next.update(settled, coolingDown: coolingDown)
            if next != landscape { landscape = next }
        }
    }
}
#endif
