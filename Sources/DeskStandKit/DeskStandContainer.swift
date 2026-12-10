import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Root container that pairs a portrait app hierarchy with a full-screen landscape desk mode.
///
/// Rotating the device sideways activates `stand` automatically while keeping `portrait` alive
/// underneath (preserving selected tabs, scroll offsets, and transient navigation state).
/// Apps can also trigger `stand` manually via `isManuallyPresented`.
public struct DeskStandContainer<Portrait: View, Stand: View>: View {
    @Binding private var isManuallyPresented: Bool
    private let isSuspended: Bool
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
    @State private var ceremonyPhase: DeskStandCeremonyPhase = .idle
    @State private var ceremonyStarted = false
    @State private var ceremonyTask: Task<Void, Never>?
    #if canImport(UIKit)
    @State private var motionMonitor = DeskStandMotionMonitor()
    #endif

    public init(
        isManuallyPresented: Binding<Bool> = .constant(false),
        isSuspended: Bool = false,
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
        self.preferences = preferences
        self.layoutGate = layoutGate
        self.ceremonyStyle = ceremonyStyle
        self.ceremonyTiming = ceremonyTiming
        self.playCeremony = playCeremony
        self.onActiveChange = onActiveChange
        self.portrait = portrait
        self.stand = stand
    }

    public var body: some View {
        GeometryReader { geo in
            let isLandscape = layoutGate.isLandscape(geo.size)
            let autoActive = layoutGate.shouldAutoActivate(
                size: geo.size,
                isSuspended: isSuspended,
                autoLandscapeEnabled: preferences.autoLandscapeEnabled
            )
            let isActive = isManuallyPresented || autoActive
            let shouldPlayCeremony = playCeremony && !reduceMotion && !Self.isRunningForPreviews
            // Cover the very first landscape frame with black before the task runs to prevent a 1-frame flash.
            let effectivePhase: DeskStandCeremonyPhase =
                (autoActive && !isManuallyPresented && !ceremonyStarted && shouldPlayCeremony)
                ? .blackout
                : ceremonyPhase

            let context = DeskStandContext(
                isManual: isManuallyPresented,
                isLandscape: isLandscape,
                containerSize: geo.size,
                onExit: {
                    withAnimation(.easeInOut(duration: 0.22)) {
                        isManuallyPresented = false
                    }
                    #if canImport(UIKit)
                    motionMonitor.stop(releaseOverride: true)
                    #endif
                }
            )

            ZStack {
                portrait()
                    .opacity(isActive ? 0 : 1)
                    .allowsHitTesting(!isActive)
                    .accessibilityHidden(isActive)

                if isActive {
                    DeskStandCeremony(phase: effectivePhase, style: ceremonyStyle) {
                        stand(context)
                    }
                    .transition(shouldPlayCeremony && !isManuallyPresented ? .identity : .opacity)
                }
            }
            .animation(.easeInOut(duration: 0.22), value: isActive)
            .onAppear {
                syncMotionMonitor()
                if isActive {
                    updateIdleTimer(active: true)
                    onActiveChange?(true)
                    if autoActive && !isManuallyPresented {
                        startCeremony(shouldPlay: shouldPlayCeremony)
                    }
                }
            }
            .onChange(of: scenePhase) { _, _ in
                syncMotionMonitor()
            }
            .onChange(of: isSuspended) { _, _ in
                syncMotionMonitor()
            }
            .onChange(of: preferences.autoLandscapeEnabled) { _, _ in
                syncMotionMonitor()
            }
            .onChange(of: preferences.bypassPortraitLock) { _, _ in
                syncMotionMonitor()
            }
            .onChange(of: isManuallyPresented) { _, _ in
                syncMotionMonitor()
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
                motionMonitor.stop(releaseOverride: true)
                #endif
                if isActive {
                    onActiveChange?(false)
                }
            }
        }
    }

    private func syncMotionMonitor() {
        #if canImport(UIKit)
        guard !Self.isRunningForPreviews else { return }
        let shouldMonitor = scenePhase == .active
            && !isSuspended
            && preferences.autoLandscapeEnabled
            && preferences.bypassPortraitLock
        motionMonitor.update(enabled: shouldMonitor, isManuallyPresented: isManuallyPresented)
        #endif
    }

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
