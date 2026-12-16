import SwiftUI
#if canImport(UIKit)
import UIKit
import UIKit.UIGestureRecognizerSubclass
#endif

/// Root container that pairs an app hierarchy with a full-screen StandBy desk mode.
///
/// Automatically handles:
/// - Standard sideways landscape StandBy on slab iPhones (including Portrait Lock bypass via CoreMotion).
/// - iPhone Duo half-fold **Tent (`∧`)** StandBy (`UIHinge.Status.partiallyOpen` + outer cover screen landscape).
/// - iPhone Duo half-fold **Tabletop (`L`)** StandBy (`UIHinge.Status.partiallyOpen` + horizontal fold crease).
/// - Manual launch via `isManuallyPresented` while keeping the underlying app hierarchy alive.
public struct DeskStandContainer<Portrait: View, Stand: View>: View {
    @Binding private var isManuallyPresented: Bool
    private let isSuspended: Bool
    private let overridePosture: DeskStandPosture?
    private let preferences: DeskStandPreferences
    private let layoutGate: DeskStandLayoutGate
    private let ceremonyStyle: DeskStandCeremonyStyle
    private let ceremonyTiming: DeskStandCeremonyTiming
    private let playCeremony: Bool
    private let onActiveChange: ((Bool) -> Void)?
    private let portrait: () -> Portrait
    private let stand: (DeskStandContext) -> Stand

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var lastPortraitTouchAt: Date = .distantPast
    @State private var activePortraitTouching = false
    @State private var touchCooldownActive = false
    @State private var isCharging = false
    @State private var ceremonyPhase: DeskStandCeremonyPhase = .idle
    @State private var ceremonyStarted = false
    @State private var ceremonyTask: Task<Void, Never>?
    @State private var hingeStatus: DeskStandHingeStatus = .unavailable
    @State private var cutoutEdge: DeskStandCutoutEdge = .none
    @State private var dismissedDuoPosture: DeskStandPosture?
    @State private var rememberedOuterCover = false
    #if canImport(UIKit)
    @State private var motionMonitor = DeskStandMotionMonitor()
    #endif

    public init(
        isManuallyPresented: Binding<Bool> = .constant(false),
        isSuspended: Bool = false,
        overridePosture: DeskStandPosture? = nil,
        preferences: DeskStandPreferences,
        layoutGate: DeskStandLayoutGate = .init(),
        ceremonyStyle: DeskStandCeremonyStyle = .init(),
        ceremonyTiming: DeskStandCeremonyTiming = .default,
        playCeremony: Bool = true,
        onActiveChange: ((Bool) -> Void)? = nil,
        @ViewBuilder portrait: @escaping () -> Portrait,
        @ViewBuilder stand: @escaping (DeskStandContext) -> Stand
    ) {
        self._isManuallyPresented = isManuallyPresented
        self.isSuspended = isSuspended
        self.overridePosture = overridePosture
        self.preferences = preferences
        self.layoutGate = layoutGate
        self.ceremonyStyle = ceremonyStyle
        self.ceremonyTiming = ceremonyTiming
        self.playCeremony = playCeremony
        self.onActiveChange = onActiveChange
        self.portrait = portrait
        self.stand = stand
    }

    private var isRegularCanvas: Bool {
        horizontalSizeClass == .regular && verticalSizeClass == .regular
    }

    private var hasAccelerometer: Bool {
        #if canImport(UIKit)
        motionMonitor.isAccelerometerAvailable
        #else
        false
        #endif
    }

    private var canMonitorAutomatically: Bool {
        !isSuspended && preferences.autoTriggerPolicy.allowsAutoOpen(
            isCharging: isCharging, hasAccelerometer: hasAccelerometer
        )
    }

    private var canAutoOpen: Bool {
        canMonitorAutomatically && !activePortraitTouching && !touchCooldownActive
    }

    private var landscapeReady: Bool {
        #if canImport(UIKit)
        !hasAccelerometer || motionMonitor.settledLandscape != nil
        #else
        true
        #endif
    }

    public var body: some View {
        DeskStandOuterCoverReader { detectedOuterCover in
            let isOuterCoverScreen = !isRegularCanvas && (detectedOuterCover || rememberedOuterCover)
            GeometryReader { geo in
                let foldDivision = deskStandFoldDivision(in: geo)
                let occlusionInsets = DeskStandOcclusionAvoidance.extraEdgeInsets(
                    for: deskStandOcclusionRegions(in: geo),
                    in: geo.size,
                    safeArea: geo.safeAreaInsets
                )
                let isHorizontalFoldActive = foldDivision?.isHorizontal == true
                let effectiveHinge: DeskStandHingeStatus = isHorizontalFoldActive ? .partiallyOpen : hingeStatus
                let isLandscape = layoutGate.isLandscape(geo.size)
                let isWideScreen = geo.size.width > geo.size.height

                let liveDuoPosture: DeskStandPosture = {
                    if let overridePosture, overridePosture != .inactive {
                        return overridePosture
                    }
                    guard canAutoOpen, preferences.duoHalfFoldStandByEnabled else { return .inactive }
                    guard effectiveHinge == .partiallyOpen else { return .inactive }
                    #if canImport(UIKit)
                    if motionMonitor.isAccelerometerAvailable {
                        if motionMonitor.detectedDuoPosture != .inactive {
                            return motionMonitor.detectedDuoPosture
                        }
                        // Horizontal hinge crease guarantees Tabletop L-shape even before motion settles.
                        return isHorizontalFoldActive ? .duoTabletop : .inactive
                    }
                    #endif
                    // Simulator fallback (no CoreMotion): respond directly to UIHinge + fold crease + landscape cover screen.
                    if isHorizontalFoldActive { return .duoTabletop }
                    if isOuterCoverScreen && isWideScreen { return .duoTent }
                    return .inactive
                }()

                let effectiveDuoPosture: DeskStandPosture = (liveDuoPosture != .inactive && liveDuoPosture == dismissedDuoPosture)
                    ? .inactive
                    : liveDuoPosture

                // Never hijack into slabLandscape when a foldable is in a half-fold Duo posture or dismissed from one.
                let autoLandscape = !isManuallyPresented && liveDuoPosture == .inactive && landscapeReady
                    && layoutGate.shouldAutoActivate(
                        size: geo.size,
                        isSuspended: isSuspended,
                        autoLandscapeEnabled: canAutoOpen,
                        isRegularCanvas: isRegularCanvas
                    )

                let resolvedPosture: DeskStandPosture = {
                    if effectiveDuoPosture != .inactive { return effectiveDuoPosture }
                    if autoLandscape || (isManuallyPresented && isLandscape) { return .slabLandscape }
                    return .inactive
                }()

                let autoActive = autoLandscape || effectiveDuoPosture != .inactive
                let isActive = isManuallyPresented || autoActive
                let shouldPlayCeremony = playCeremony && !reduceMotion && !Self.isRunningForPreviews && overridePosture == nil
                let effectivePhase: DeskStandCeremonyPhase =
                    (autoActive && !isManuallyPresented && !ceremonyStarted && shouldPlayCeremony)
                    ? .blackout
                    : ceremonyPhase

                let context = DeskStandContext(
                    isManual: isManuallyPresented,
                    isLandscape: isWideScreen,
                    posture: resolvedPosture,
                    foldDivision: foldDivision,
                    occlusionInsets: occlusionInsets,
                    safeAreaInsets: geo.safeAreaInsets,
                    cutoutEdge: cutoutEdge,
                    containerSize: geo.size,
                    onExit: {
                        withAnimation(.easeInOut(duration: 0.22)) {
                            isManuallyPresented = false
                            if liveDuoPosture != .inactive {
                                dismissedDuoPosture = liveDuoPosture
                            }
                        }
                        #if canImport(UIKit)
                        if isLandscape {
                            if hasAccelerometer {
                                motionMonitor.dismissLandscape()
                            } else {
                                recordPortraitTouch()
                            }
                        }
                        DeskStandOrientationController.shared.releaseToPortrait()
                        #endif
                    }
                )

                ZStack {
                    portrait()
                        #if canImport(UIKit)
                        .background(
                            DeskStandPassiveTouchObserver(isEnabled: !isActive) { touching in
                                handlePortraitTouchState(touching)
                            }
                        )
                        #endif
                        .opacity(isActive ? 0 : 1)
                        .allowsHitTesting(!isActive)
                        .accessibilityHidden(isActive)

                    if isActive {
                        DeskStandCeremony(phase: effectivePhase, style: ceremonyStyle) {
                            stand(context)
                        }
                        .ignoresSafeArea()
                        .accessibilityElement(children: .contain)
                        .transition(shouldPlayCeremony && !isManuallyPresented ? .identity : .opacity)
                    }
                }
                .animation(.easeInOut(duration: 0.22), value: isActive)
                .modifier(DeskStandVerticalBarModifier(isDeskActive: isActive))
                #if canImport(UIKit)
                .onChange(of: monitoringMode(hinge: effectiveHinge, horizontalFold: isHorizontalFoldActive,
                                             outerCover: isOuterCoverScreen), initial: true) { _, mode in
                    motionMonitor.update(mode)
                }
                .onChange(of: (activePortraitTouching || touchCooldownActive) && !isManuallyPresented, initial: true) { _, coolingDown in
                    motionMonitor.coolingDown = coolingDown
                }
                .onChange(of: isManuallyPresented) { _, presented in
                    if presented {
                        motionMonitor.resetDismissal()
                    }
                }
                .onChange(of: rotation(for: effectiveDuoPosture, isOuterCoverScreen: isOuterCoverScreen), initial: true) { _, rotation in
                    applyRotation(rotation)
                }
                .onChange(of: detectedOuterCover, initial: true) { _, isCover in
                    if isCover {
                        rememberedOuterCover = true
                    } else if isRegularCanvas {
                        rememberedOuterCover = false
                    }
                }
                .onChange(of: isRegularCanvas, initial: true) { _, regular in
                    if regular { rememberedOuterCover = false }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryStateDidChangeNotification)) { _ in
                    updateBatteryState()
                }
                .onChange(of: scenePhase, initial: true) { _, phase in
                    if phase == .active { updateBatteryState() }
                }
                #endif
                .onAppear {
                    if isActive {
                        updateIdleTimer(active: true)
                        onActiveChange?(true)
                        if autoActive && !isManuallyPresented {
                            startCeremony(shouldPlay: shouldPlayCeremony)
                        }
                    }
                }
                .onChange(of: effectiveHinge) { _, status in
                    if status != .partiallyOpen { dismissedDuoPosture = nil }
                }
                .onChange(of: isHorizontalFoldActive) { _, active in
                    if !active { dismissedDuoPosture = nil }
                }
                .onChange(of: isOuterCoverScreen) { _, active in
                    if !active { dismissedDuoPosture = nil }
                }
                .onChange(of: isActive) { _, active in
                    updateIdleTimer(active: active)
                    onActiveChange?(active)
                    if active {
                        if autoActive && !isManuallyPresented {
                            startCeremony(shouldPlay: shouldPlayCeremony)
                        }
                    } else {
                        stopCeremony()
                    }
                }
                .onChange(of: preferences.keepAwake) { _, _ in
                    updateIdleTimer(active: isActive)
                }
                .onDisappear {
                    stopCeremony()
                    updateIdleTimer(active: false)
                    #if canImport(UIKit)
                    motionMonitor.stop()
                    DeskStandOrientationController.shared.releaseToPortrait()
                    #endif
                    if isActive {
                        onActiveChange?(false)
                    }
                }
            }
        }
        .onDeskStandHingeStatusChange { hingeStatus = $0 }
        .onDeskStandCutoutEdgeChange { cutoutEdge = $0 }
        .task(id: touchCooldownActive) {
            guard touchCooldownActive else { return }
            // Extend one timer during a drag instead of scheduling work for every event.
            while !Task.isCancelled {
                let remaining = 3.5 - Date().timeIntervalSince(lastPortraitTouchAt)
                guard remaining > 0 else {
                    touchCooldownActive = false
                    return
                }
                try? await Task.sleep(for: .seconds(remaining))
            }
        }
    }

    private func recordPortraitTouch() {
        lastPortraitTouchAt = Date()
        touchCooldownActive = true
    }

    private func handlePortraitTouchState(_ isTouching: Bool) {
        activePortraitTouching = isTouching
        if !isTouching {
            recordPortraitTouch()
        }
    }

    #if canImport(UIKit)
    private func updateBatteryState() {
        guard !Self.isRunningForPreviews else { return }
        UIDevice.current.isBatteryMonitoringEnabled = true
        let state = UIDevice.current.batteryState
        isCharging = state == .charging || state == .full
    }

    private func monitoringMode(
        hinge: DeskStandHingeStatus, horizontalFold: Bool, outerCover: Bool
    ) -> DeskStandMotionMonitor.Mode {
        guard scenePhase == .active, !Self.isRunningForPreviews, hasAccelerometer else { return .off }
        if canMonitorAutomatically, preferences.duoHalfFoldStandByEnabled, hinge == .partiallyOpen,
           horizontalFold || outerCover {
            return .duo(horizontalFold: horizontalFold, outerCover: outerCover)
        }
        guard !isRegularCanvas, isManuallyPresented || canMonitorAutomatically else { return .off }
        return .landscape
    }

    private enum Rotation: Equatable {
        case system
        case unlocked
        case anyLandscape(preferredInitialSide: DeskStandPhysicalOrientation)
        case landscape(DeskStandPhysicalOrientation)
    }

    private func rotation(for duoPosture: DeskStandPosture, isOuterCoverScreen: Bool) -> Rotation {
        guard !Self.isRunningForPreviews, scenePhase == .active, !isRegularCanvas else { return .system }
        if duoPosture.isDuoHalfFold { return .unlocked }
        if isManuallyPresented {
            // Allow BOTH landscape orientations so iPhone Duo (flat hinge at top = `.landscapeLeft`)
            // and standard iPhones flipped either way always stay right-side up.
            let initial = motionMonitor.settledLandscape
                ?? DeskStandOrientationController.preferredManualLandscape(isOuterCoverScreen: isOuterCoverScreen)
            return .anyLandscape(preferredInitialSide: initial)
        }
        guard canAutoOpen else { return .system }
        if let settled = motionMonitor.settledLandscape {
            return preferences.bypassPortraitLock ? .landscape(settled) : .unlocked
        }
        return !hasAccelerometer ? .unlocked : .system
    }

    private func applyRotation(_ rotation: Rotation) {
        guard !Self.isRunningForPreviews else { return }
        let controller = DeskStandOrientationController.shared
        switch rotation {
        case .system:
            if isRegularCanvas {
                controller.clearOverride()
            } else {
                controller.releaseToPortrait()
            }
        case .unlocked: controller.allowRotation()
        case .anyLandscape(let initial): controller.requestAnyLandscape(preferredInitialSide: initial)
        case .landscape(let side): controller.requestLandscape(side)
        }
    }
    #endif

    private func startCeremony(shouldPlay: Bool) {
        ceremonyTask?.cancel()
        ceremonyStarted = true
        guard shouldPlay else {
            ceremonyPhase = .idle
            return
        }
        ceremonyPhase = .blackout
        ceremonyTask = Task {
            await DeskStandCeremonyPhase.play(timing: ceremonyTiming) { phase in
                ceremonyPhase = phase
            }
        }
    }

    private func stopCeremony() {
        ceremonyTask?.cancel()
        ceremonyTask = nil
        ceremonyStarted = false
        ceremonyPhase = .idle
    }

    private func updateIdleTimer(active: Bool) {
        #if os(iOS)
        guard !Self.isRunningForPreviews else { return }
        UIApplication.shared.isIdleTimerDisabled = active && preferences.keepAwake
        #endif
    }

    private static var isRunningForPreviews: Bool {
        ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
    }
}

private struct DeskStandVerticalBarModifier: ViewModifier {
    let isDeskActive: Bool

    func body(content: Content) -> some View {
        #if os(iOS)
        if #available(iOS 27.1, *) {
            content.toolbarVerticalBehavior(isDeskActive ? .disabled : .automatic)
        } else {
            content
        }
        #else
        content
        #endif
    }
}

#if canImport(UIKit)
/// Tracks active window touches across their entire touch->move->lift lifecycle without ever transitioning
/// to `.began`/`.changed` or preventing other recognizers, so prolonged scrolls, drags, or `Quick Switch`
/// long presses inhibit StandBy continuously and start the 3.5s cooldown only after finger release.
private struct DeskStandPassiveTouchObserver: UIViewRepresentable {
    let isEnabled: Bool
    let onTouchStateChange: (Bool) -> Void

    func makeUIView(context: Context) -> TouchObserverHostView {
        let view = TouchObserverHostView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.update(isEnabled: isEnabled, onTouchStateChange: onTouchStateChange)
        return view
    }

    func updateUIView(_ uiView: TouchObserverHostView, context: Context) {
        uiView.update(isEnabled: isEnabled, onTouchStateChange: onTouchStateChange)
    }

    static func dismantleUIView(_ uiView: TouchObserverHostView, coordinator: ()) {
        uiView.detachRecognizer()
    }
}

private final class TouchObserverHostView: UIView {
    private var isEnabled = true
    private var onTouchStateChange: ((Bool) -> Void)?
    private weak var observedWindow: UIWindow?
    private lazy var recognizer: PassiveTouchGestureRecognizer = {
        let gesture = PassiveTouchGestureRecognizer(target: nil, action: nil)
        gesture.cancelsTouchesInView = false
        gesture.delaysTouchesBegan = false
        gesture.delaysTouchesEnded = false
        return gesture
    }()

    func update(isEnabled: Bool, onTouchStateChange: @escaping (Bool) -> Void) {
        self.isEnabled = isEnabled
        self.onTouchStateChange = onTouchStateChange
        if !isEnabled {
            recognizer.clearTrackedTouches()
        }
        recognizer.isEnabled = isEnabled
        recognizer.onTouchStateChange = { [weak self] touching in
            guard let self, self.isEnabled else { return }
            self.onTouchStateChange?(touching)
        }
        attachIfNeeded()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        attachIfNeeded()
    }

    func detachRecognizer() {
        recognizer.clearTrackedTouches()
        observedWindow?.removeGestureRecognizer(recognizer)
        observedWindow = nil
    }

    private func attachIfNeeded() {
        if observedWindow !== window {
            observedWindow?.removeGestureRecognizer(recognizer)
            observedWindow = window
            if let window {
                window.addGestureRecognizer(recognizer)
            }
        }
    }
}

private final class PassiveTouchGestureRecognizer: UIGestureRecognizer, UIGestureRecognizerDelegate {
    var onTouchStateChange: ((Bool) -> Void)?
    private var activeTouches: Set<ObjectIdentifier> = []

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        self.delegate = self
    }

    func clearTrackedTouches() {
        guard !activeTouches.isEmpty else { return }
        activeTouches.removeAll()
        onTouchStateChange?(false)
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        let wasEmpty = activeTouches.isEmpty
        for touch in touches {
            activeTouches.insert(ObjectIdentifier(touch))
        }
        if wasEmpty && !activeTouches.isEmpty {
            onTouchStateChange?(true)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        removeTouches(touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        removeTouches(touches)
    }

    override func reset() {
        super.reset()
        clearTrackedTouches()
    }

    private func removeTouches(_ touches: Set<UITouch>) {
        for touch in touches {
            activeTouches.remove(ObjectIdentifier(touch))
        }
        if activeTouches.isEmpty {
            onTouchStateChange?(false)
            state = .failed
        }
    }
}
#endif
