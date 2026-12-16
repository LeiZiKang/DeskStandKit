import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Physical hardware hinge status observed from iOS 27.1+ `UIHingeInteraction`.
public enum DeskStandHingeStatus: Equatable, Hashable, Sendable {
    /// Device has no hinge or hinge telemetry is unavailable.
    case unavailable
    /// Hinge is folded shut (outer cover screen handheld).
    case closed
    /// Hinge is half-folded (Tent `∧`, Tabletop `L`, or Book pose).
    case partiallyOpen
    /// Hinge is unfolded flat (tablet-like inner canvas).
    case fullyOpen
}

/// Active display fold-crease division reported by iOS 27.1+ `GeometryProxy.reservedRegions(kind: .division)`.
public enum DeskStandFoldDivision: Equatable, Hashable, Sendable {
    /// Horizontal hinge crease splitting the inner screen into upper angled display and lower flat deck.
    case horizontal(splitY: CGFloat, gapHeight: CGFloat)
    /// Vertical hinge crease splitting the inner screen into left and right pages (Book pose).
    case vertical(splitX: CGFloat, gapWidth: CGFloat)

    public var isHorizontal: Bool {
        if case .horizontal = self { return true }
        return false
    }
}

/// Reusable hinge-crease-aware split container for Tabletop (`L`-shape) StandBy:
/// renders the upper OLED display safely above the crease and the lower interactive deck safely below it.
public struct DeskStandTabletopSplit<Top: View, Bottom: View>: View {
    private let splitY: CGFloat
    private let gapHeight: CGFloat
    private let totalHeight: CGFloat
    private let minPaneHeight: CGFloat
    private let top: (CGFloat) -> Top
    private let bottom: (CGFloat) -> Bottom

    public init(
        splitY: CGFloat,
        gapHeight: CGFloat,
        totalHeight: CGFloat,
        minPaneHeight: CGFloat = 130,
        @ViewBuilder top: @escaping (CGFloat) -> Top,
        @ViewBuilder bottom: @escaping (CGFloat) -> Bottom
    ) {
        self.splitY = splitY
        self.gapHeight = gapHeight
        self.totalHeight = totalHeight
        self.minPaneHeight = minPaneHeight
        self.top = top
        self.bottom = bottom
    }

    public var body: some View {
        let usable = max(minPaneHeight * 2, totalHeight - gapHeight)
        let topHeight = min(max(minPaneHeight, splitY - gapHeight / 2), usable - minPaneHeight)
        let bottomHeight = max(minPaneHeight, usable - topHeight)

        VStack(spacing: 0) {
            top(topHeight)
                .frame(maxWidth: .infinity, minHeight: topHeight, maxHeight: topHeight)
            Color.clear.frame(height: gapHeight)
            bottom(bottomHeight)
                .frame(maxWidth: .infinity, minHeight: bottomHeight, maxHeight: bottomHeight)
        }
    }
}

/// Computes minimal additional edge insets needed to clear small hardware corner occlusions
/// (such as iPhone Duo's outer-cover camera punch-hole reported via `reservedRegions(kind: .occlusion)`)
/// without double-padding edges already covered by system safe areas (such as Dynamic Island).
public enum DeskStandOcclusionAvoidance {
    public static func extraEdgeInsets(
        for regions: [CGRect],
        in size: CGSize,
        safeArea: EdgeInsets
    ) -> EdgeInsets {
        guard size.width > 0, size.height > 0 else { return EdgeInsets() }
        var top: CGFloat = 0
        var leading: CGFloat = 0
        var bottom: CGFloat = 0
        var trailing: CGFloat = 0

        for rect in regions {
            guard rect.width > 0, rect.height > 0 else { continue }
            // Restrict extra padding to compact punch-hole / corner occlusions (<= 56pt) so we never
            // over-inset large edge banners or double-pad Dynamic Island pills already in safeArea.
            guard max(rect.width, rect.height) <= 56 else { continue }
            let leftDist = rect.minX
            let rightDist = max(0, size.width - rect.maxX)
            let topDist = rect.minY
            let bottomDist = max(0, size.height - rect.maxY)

            let horizontalExtent: (isLeading: Bool, extent: CGFloat) = leftDist <= rightDist
                ? (true, rect.maxX + 6)
                : (false, size.width - rect.minX + 6)
            let verticalExtent: (isTop: Bool, extent: CGFloat) = topDist <= bottomDist
                ? (true, rect.maxY + 6)
                : (false, size.height - rect.minY + 6)

            // Nudge along the tighter axis (horizontally or vertically) so the layout stays generous.
            if horizontalExtent.extent <= verticalExtent.extent {
                if horizontalExtent.isLeading {
                    leading = max(leading, min(44, max(0, horizontalExtent.extent - safeArea.leading)))
                } else {
                    trailing = max(trailing, min(44, max(0, horizontalExtent.extent - safeArea.trailing)))
                }
            } else {
                if verticalExtent.isTop {
                    top = max(top, min(44, max(0, verticalExtent.extent - safeArea.top)))
                } else {
                    bottom = max(bottom, min(44, max(0, verticalExtent.extent - safeArea.bottom)))
                }
            }
        }
        return EdgeInsets(top: top, leading: leading, bottom: bottom, trailing: trailing)
    }
}

/// Physical display edge currently holding a Dynamic Island or sensor-housing cutout in landscape.
public enum DeskStandCutoutEdge: Equatable, Hashable, Sendable {
    /// Portrait, flat display without a side cutout, or cutout edge not yet known.
    case none
    /// Cutout sits along the leading edge (UIKit `.landscapeRight` — charging port on the right).
    case leading
    /// Cutout sits along the trailing edge (UIKit `.landscapeLeft` — charging port on the left).
    case trailing

    #if canImport(UIKit) && os(iOS)
    public static func from(interfaceOrientation: UIInterfaceOrientation) -> DeskStandCutoutEdge {
        switch interfaceOrientation {
        case .landscapeRight: return .leading
        case .landscapeLeft: return .trailing
        default: return .none
        }
    }
    #endif
}

/// Resolves asymmetric edge-to-edge padding for full-screen OLED StandBy stages so
/// Dynamic Island clearance is reserved only on the actual physical cutout side while
/// reclaiming the clean opposite edge in landscape.
public enum DeskStandEdgeMarginResolver {
    /// Safe-area insets above this threshold indicate a notch or Dynamic Island rather than
    /// a flat display edge or outer-cover bezel.
    public static let cutoutSafeAreaThreshold: CGFloat = 24

    /// Minimum horizontal clearance kept on the physical Dynamic Island side so cards stay
    /// clear of the ~48pt pill even during ±4pt burn-in pixel drift.
    public static let minimumCutoutClearance: CGFloat = 54

    /// Tight concentric margin kept along the opposite clean OLED edge in landscape.
    public static let cleanLandscapeEdgeInset: CGFloat = 14

    /// Computes final stage margins for a page given live safe areas, hardware occlusions,
    /// active posture, physical cutout edge, and whether a permanent corner exit button is shown.
    public static func resolve(
        safeArea: EdgeInsets,
        occlusion: EdgeInsets,
        isLandscape: Bool,
        posture: DeskStandPosture,
        cutoutEdge: DeskStandCutoutEdge,
        reservesCornerExitGutter: Bool
    ) -> EdgeInsets {
        let trailingGutter: CGFloat = (reservesCornerExitGutter && !posture.isDuoHalfFold) ? 50 : 0

        guard isLandscape, !posture.isDuoHalfFold else {
            return EdgeInsets(
                top: occlusion.top,
                leading: max(safeArea.leading, occlusion.leading),
                bottom: occlusion.bottom,
                trailing: max(safeArea.trailing + trailingGutter, occlusion.trailing)
            )
        }

        let leadingBase: CGFloat
        let trailingBase: CGFloat
        switch cutoutEdge {
        case .leading:
            leadingBase = trimmedCutoutInset(for: safeArea.leading)
            trailingBase = trimmedCleanEdgeInset(for: safeArea.trailing)
        case .trailing:
            leadingBase = trimmedCleanEdgeInset(for: safeArea.leading)
            trailingBase = trimmedCutoutInset(for: safeArea.trailing)
        case .none:
            leadingBase = safeArea.leading
            trailingBase = safeArea.trailing
        }

        return EdgeInsets(
            top: occlusion.top,
            leading: max(leadingBase, occlusion.leading),
            bottom: occlusion.bottom,
            trailing: max(trailingBase + trailingGutter, occlusion.trailing)
        )
    }

    private static func trimmedCutoutInset(for safeSide: CGFloat) -> CGFloat {
        guard safeSide > cutoutSafeAreaThreshold else { return safeSide }
        return min(safeSide, max(minimumCutoutClearance, safeSide - 8))
    }

    private static func trimmedCleanEdgeInset(for safeSide: CGFloat) -> CGFloat {
        guard safeSide > cutoutSafeAreaThreshold else { return safeSide }
        return min(safeSide, cleanLandscapeEdgeInset)
    }
}

// MARK: - Internal Foldable Environment Readers

extension View {
    /// Reads active hinge crease division from iOS 27.1+ `GeometryProxy.reservedRegions(kind: .division)`.
    func deskStandFoldDivision(in proxy: GeometryProxy) -> DeskStandFoldDivision? {
        #if os(iOS)
        if #available(iOS 27.1, *) {
            let regions = proxy.reservedRegions(kind: .division)
            guard let active = regions.first(where: { $0.isActive }) else { return nil }
            let frame = active.frame
            if frame.width >= frame.height {
                return .horizontal(splitY: frame.midY, gapHeight: max(frame.height, 12))
            } else {
                return .vertical(splitX: frame.midX, gapWidth: max(frame.width, 12))
            }
        }
        #endif
        return nil
    }

    /// Reads active hardware occlusion rects from iOS 27.1+ `GeometryProxy.reservedRegions(kind: .occlusion)`
    /// (e.g. iPhone Duo outer-cover camera punch-hole).
    func deskStandOcclusionRegions(in proxy: GeometryProxy) -> [CGRect] {
        #if os(iOS)
        if #available(iOS 27.1, *) {
            return proxy.reservedRegions(kind: .occlusion)
                .filter(\.isActive)
                .map(\.frame)
        }
        #endif
        return []
    }

    /// Observes hardware hinge state (`UIHingeInteraction`, iOS 27.1+) with zero layout footprint.
    func onDeskStandHingeStatusChange(_ action: @escaping (DeskStandHingeStatus) -> Void) -> some View {
        #if canImport(UIKit) && os(iOS)
        background(DeskStandHingeObserverView(onStatusChange: action).allowsHitTesting(false))
        #else
        self
        #endif
    }

    /// Observes the active window scene's interface orientation to report which landscape edge holds
    /// the physical Dynamic Island / sensor cutout with zero layout footprint.
    func onDeskStandCutoutEdgeChange(_ action: @escaping (DeskStandCutoutEdge) -> Void) -> some View {
        #if canImport(UIKit) && os(iOS)
        background(DeskStandCutoutEdgeObserverView(onEdgeChange: action).allowsHitTesting(false))
        #else
        self
        #endif
    }
}

/// Reads whether iOS 27.1+ places toolbars in a vertical side bar (`EnvironmentValues.toolbarVerticalEdge != nil`),
/// which paired with non-regular size classes identifies an iPhone Duo outer cover screen.
struct DeskStandOuterCoverReader<Content: View>: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @ViewBuilder var content: (Bool) -> Content

    var body: some View {
        #if os(iOS)
        if #available(iOS 27.1, *) {
            IOS27VerticalEdgeProbe { hasVerticalEdge in
                let isRegularCanvas = horizontalSizeClass == .regular && verticalSizeClass == .regular
                content(hasVerticalEdge && !isRegularCanvas)
            }
        } else {
            content(false)
        }
        #else
        content(false)
        #endif
    }
}

#if os(iOS)
@available(iOS 27.1, *)
private struct IOS27VerticalEdgeProbe<Content: View>: View {
    @Environment(\.toolbarVerticalEdge) private var edge
    @ViewBuilder var content: (Bool) -> Content

    var body: some View {
        content(edge != nil)
    }
}

private struct DeskStandHingeObserverView: UIViewRepresentable {
    let onStatusChange: (DeskStandHingeStatus) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onStatusChange: onStatusChange)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        if #available(iOS 27.1, *) {
            view.addInteraction(Self.makeInteraction(coordinator: context.coordinator))
        }
        return view
    }

    @available(iOS 27.1, *)
    nonisolated private static func makeInteraction(coordinator: Coordinator) -> UIHingeInteraction {
        let handler: @Sendable (UIHingeInteraction, UIHingeInteraction.Update) -> Void = { [weak coordinator] _, update in
            Task { @MainActor [weak coordinator] in
                let status: DeskStandHingeStatus
                switch update.hinge?.status {
                case .closed: status = .closed
                case .partiallyOpen: status = .partiallyOpen
                case .fullyOpen: status = .fullyOpen
                default: status = .unavailable
                }
                coordinator?.report(status)
            }
        }
        // makeUIView runs on the main actor. Only the initializer requires isolation.
        return MainActor.assumeIsolated { UIHingeInteraction(updateHandler: handler) }
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onStatusChange = onStatusChange
    }

    @MainActor
    final class Coordinator {
        var onStatusChange: (DeskStandHingeStatus) -> Void
        private var lastReported: DeskStandHingeStatus?

        init(onStatusChange: @escaping (DeskStandHingeStatus) -> Void) {
            self.onStatusChange = onStatusChange
        }

        func report(_ status: DeskStandHingeStatus) {
            guard lastReported != status else { return }
            lastReported = status
            onStatusChange(status)
        }
    }
}

private struct DeskStandCutoutEdgeObserverView: UIViewRepresentable {
    let onEdgeChange: (DeskStandCutoutEdge) -> Void

    func makeUIView(context: Context) -> CutoutEdgeProbeView {
        let view = CutoutEdgeProbeView(frame: .zero)
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.onEdgeChange = onEdgeChange
        return view
    }

    func updateUIView(_ uiView: CutoutEdgeProbeView, context: Context) {
        uiView.onEdgeChange = onEdgeChange
        uiView.refreshEdge()
    }

    static func dismantleUIView(_ uiView: CutoutEdgeProbeView, coordinator: ()) {
        uiView.stopObserving()
    }
}

private final class CutoutEdgeProbeView: UIView {
    var onEdgeChange: ((DeskStandCutoutEdge) -> Void)?
    private var lastReported: DeskStandCutoutEdge?
    private var orientationObserver: NSObjectProtocol?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            startObservingIfNeeded()
            refreshEdge()
        } else {
            stopObserving()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        refreshEdge()
    }

    private func startObservingIfNeeded() {
        guard orientationObserver == nil else { return }
        orientationObserver = NotificationCenter.default.addObserver(
            forName: UIDevice.orientationDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshEdge()
            }
        }
    }

    func stopObserving() {
        if let orientationObserver {
            NotificationCenter.default.removeObserver(orientationObserver)
            self.orientationObserver = nil
        }
    }

    func refreshEdge() {
        guard let scene = window?.windowScene else { return }
        let edge = DeskStandCutoutEdge.from(interfaceOrientation: scene.effectiveGeometry.interfaceOrientation)
        guard edge != lastReported else { return }
        lastReported = edge
        onEdgeChange?(edge)
    }
}
#endif
