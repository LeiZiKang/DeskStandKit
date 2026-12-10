import Foundation
import Observation
#if canImport(CoreMotion)
import CoreMotion
#endif
#if canImport(UIKit)
import UIKit
#endif

/// Discrete physical orientation classified from accelerometer gravity vectors.
public enum DeskStandPhysicalOrientation: Equatable, Sendable {
    case portrait
    case landscapeLeft
    case landscapeRight
    case ambiguous

    public var isLandscape: Bool {
        self == .landscapeLeft || self == .landscapeRight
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

    public init(
        landscapeXThreshold: Double = 0.76,
        portraitYThreshold: Double = 0.70,
        maxFlatZ: Double = 0.58,
        holdDuration: TimeInterval = 0.65
    ) {
        self.landscapeXThreshold = landscapeXThreshold
        self.portraitYThreshold = portraitYThreshold
        self.maxFlatZ = maxFlatZ
        self.holdDuration = holdDuration
    }

    public func classify(x: Double, y: Double, z: Double) -> DeskStandPhysicalOrientation {
        // Ignore nearly flat-on-table orientations so picking up or setting down the phone doesn't jitter.
        guard abs(z) < maxFlatZ else { return .ambiguous }
        if abs(x) >= landscapeXThreshold && abs(y) < 0.48 {
            // Standard iOS accelerometer convention:
            // x > 0 means home indicator / charging port on the left (landscapeRight);
            // x < 0 means charging port on the right (landscapeLeft).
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
        guard reading != .ambiguous else {
            candidate = .ambiguous
            candidateSince = nil
            return nil
        }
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
        candidate = .ambiguous
        candidateSince = nil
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

    public func requestLandscape(_ orientation: DeskStandPhysicalOrientation) {
        let mask: UIInterfaceOrientationMask = orientation == .landscapeRight ? .landscapeRight : .landscapeLeft
        apply(mask: mask)
    }

    public func releaseToPortrait() {
        guard supportedMaskOverride != nil else { return }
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
            windowScene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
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

/// Low-power 4 Hz accelerometer observer that detects physical landscape placement
/// when iOS Portrait Orientation Lock prevents standard trait/geometry rotation.
@MainActor
final class DeskStandMotionMonitor {
    #if canImport(CoreMotion)
    private let motionManager = CMMotionManager()
    #endif
    private var classifier = DeskStandMotionClassifier()
    private var isRunning = false
    private(set) var forcedLandscape = false

    func update(enabled: Bool, isManuallyPresented: Bool) {
        if enabled {
            start(isManuallyPresented: isManuallyPresented)
        } else {
            stop(releaseOverride: !isManuallyPresented)
        }
    }

    private func start(isManuallyPresented: Bool) {
        #if canImport(CoreMotion)
        guard !isRunning, motionManager.isAccelerometerAvailable else { return }
        isRunning = true
        classifier.reset()
        motionManager.accelerometerUpdateInterval = 0.25
        motionManager.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
            guard let self, let accel = data?.acceleration else { return }
            Task { @MainActor [weak self] in
                self?.handleSample(x: accel.x, y: accel.y, z: accel.z, isManuallyPresented: isManuallyPresented)
            }
        }
        #endif
    }

    func stop(releaseOverride: Bool) {
        #if canImport(CoreMotion)
        if isRunning {
            motionManager.stopAccelerometerUpdates()
            isRunning = false
        }
        #endif
        classifier.reset()
        if releaseOverride && forcedLandscape {
            forcedLandscape = false
            DeskStandOrientationController.shared.releaseToPortrait()
        }
    }

    private func handleSample(x: Double, y: Double, z: Double, isManuallyPresented: Bool) {
        guard let settled = classifier.ingest(x: x, y: y, z: z, at: Date()) else { return }
        switch settled {
        case .landscapeLeft, .landscapeRight:
            forcedLandscape = true
            DeskStandOrientationController.shared.requestLandscape(settled)
        case .portrait:
            if forcedLandscape && !isManuallyPresented {
                forcedLandscape = false
                DeskStandOrientationController.shared.releaseToPortrait()
            }
        case .ambiguous:
            break
        }
    }
}
#endif
