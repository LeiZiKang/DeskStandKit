import CoreGraphics
import Foundation

/// Deterministic OLED pixel-shift offset calculator.
/// Moves static typography and card borders gently once per minute within `[-maxAmplitude, +maxAmplitude]`
/// so long desk sessions avoid burn-in without distracting motion.
public enum DeskStandBurnInDrift {
    private static let unitSteps: [CGSize] = [
        .zero,
        CGSize(width: 0.75, height: 0.25),
        CGSize(width: 1.00, height: 0.75),
        CGSize(width: 0.50, height: 1.00),
        CGSize(width: -0.25, height: 0.75),
        CGSize(width: -0.75, height: 0.50),
        CGSize(width: -1.00, height: 0.00),
        CGSize(width: -0.75, height: -0.50),
        CGSize(width: -0.25, height: -1.00),
        CGSize(width: 0.50, height: -0.75),
        CGSize(width: 0.75, height: -0.25),
        CGSize(width: 0.25, height: 0.25)
    ]

    /// Returns a bounded drift offset for the given timestamp.
    public static func offset(
        for date: Date,
        maxAmplitude: CGFloat = 4,
        enabled: Bool = true,
        calendar: Calendar = .current
    ) -> CGSize {
        guard enabled, maxAmplitude > 0 else { return .zero }
        let minute = calendar.component(.minute, from: date)
        let index = ((minute % unitSteps.count) + unitSteps.count) % unitSteps.count
        let step = unitSteps[index]
        return CGSize(
            width: (step.width * maxAmplitude).rounded(.toNearestOrAwayFromZero),
            height: (step.height * maxAmplitude).rounded(.toNearestOrAwayFromZero)
        )
    }
}

/// Pure geometry gate determining when a container size qualifies for automatic landscape desk mode.
public struct DeskStandLayoutGate: Equatable, Sendable {
    /// Minimum width (in points) required to treat a wider-than-tall viewport as a desk landscape dock.
    /// Guards against narrow split-screen panes or transient compact frames.
    public var minLandscapeWidth: CGFloat

    public init(minLandscapeWidth: CGFloat = 500) {
        self.minLandscapeWidth = minLandscapeWidth
    }

    public func isLandscape(_ size: CGSize) -> Bool {
        size.width > size.height && size.width >= minLandscapeWidth
    }

    public func shouldAutoActivate(
        size: CGSize,
        isSuspended: Bool,
        autoLandscapeEnabled: Bool,
        isRegularCanvas: Bool = false
    ) -> Bool {
        // Never hijack unfolded foldable/tablet regular-width regular-height canvases into Desk Mode on rotation.
        guard !isRegularCanvas else { return false }
        return autoLandscapeEnabled && !isSuspended && isLandscape(size)
    }
}
