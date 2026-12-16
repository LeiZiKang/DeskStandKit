import SwiftUI

/// Full-screen OLED desk stage providing swipeable pages, burn-in pixel shift,
/// Night Red monochrome tint, dimming veil, and a tap-to-reveal auto-hiding floating HUD.
public struct DeskStandStage<PageContent: View, ExtraControls: View>: View {
    private let pages: [DeskStandPage]
    private let preferences: DeskStandPreferences
    private let context: DeskStandContext
    private let accent: Color
    private let backgroundColor: Color
    private let ambientGlow: Color
    private let copy: DeskStandHUDCopy
    private let fixedClock: Date?
    private let tickInterval: TimeInterval
    private let burnInDriftEnabled: Bool
    private let maxDriftAmplitude: CGFloat
    private let hudAutoHideDelay: Duration
    private let isPagingDisabled: Bool
    private let isTimelinePaused: Bool
    private let showsCornerExitButton: Bool
    private let pageContent: (DeskStandPage, Date) -> PageContent
    private let extraControls: () -> ExtraControls

    @State private var selectedPageID: String
    @State private var hudVisible: Bool
    @State private var pageDotsVisible = false
    @State private var hudHideTask: Task<Void, Never>?
    @State private var dotsHideTask: Task<Void, Never>?

    public init(
        pages: [DeskStandPage],
        preferences: DeskStandPreferences,
        context: DeskStandContext,
        accent: Color = .blue,
        backgroundColor: Color = .black,
        ambientGlow: Color = .clear,
        copy: DeskStandHUDCopy = .default,
        fixedClock: Date? = nil,
        tickInterval: TimeInterval = 30,
        burnInDriftEnabled: Bool = true,
        maxDriftAmplitude: CGFloat = 4,
        hudInitiallyVisible: Bool = false,
        hudAutoHideDelay: Duration = .seconds(4.5),
        isPagingDisabled: Bool = false,
        isTimelinePaused: Bool = false,
        showsCornerExitButton: Bool = false,
        @ViewBuilder pageContent: @escaping (DeskStandPage, Date) -> PageContent,
        @ViewBuilder extraControls: @escaping () -> ExtraControls = { EmptyView() }
    ) {
        self.pages = pages
        self.preferences = preferences
        self.context = context
        self.accent = accent
        self.backgroundColor = backgroundColor
        self.ambientGlow = ambientGlow
        self.copy = copy
        self.fixedClock = fixedClock
        self.tickInterval = tickInterval
        self.burnInDriftEnabled = burnInDriftEnabled
        self.maxDriftAmplitude = maxDriftAmplitude
        self.hudAutoHideDelay = hudAutoHideDelay
        self.isPagingDisabled = isPagingDisabled
        self.isTimelinePaused = isTimelinePaused
        self.showsCornerExitButton = showsCornerExitButton
        self.pageContent = pageContent
        self.extraControls = extraControls

        let validID = pages.contains(where: { $0.id == preferences.selectedPageID })
            ? preferences.selectedPageID
            : (pages.first?.id ?? "")
        _selectedPageID = State(initialValue: validID)
        _hudVisible = State(initialValue: hudInitiallyVisible)
    }

    public var body: some View {
        Group {
            if let fixedClock {
                stageBody(now: fixedClock)
            } else if isTimelinePaused {
                stageBody(now: Date())
            } else {
                // 30s cadence avoids per-second full-tree rebuilds during horizontal swipes and sheet scrolling
                // while keeping HH:mm clocks and burn-in pixel shift accurate.
                TimelineView(.periodic(from: .now, by: tickInterval)) { timeline in
                    stageBody(now: timeline.date)
                }
            }
        }
        .environment(\.colorScheme, .dark)
        .deskStandSystemChromeHidden()
        .onAppear {
            if preferences.selectedPageID != selectedPageID {
                preferences.selectedPageID = selectedPageID
            }
            if context.isManual && !hudVisible && fixedClock == nil {
                hudVisible = true
                scheduleHUDHide()
            }
        }
        .onChange(of: pages.map(\.id)) {
            if !pages.contains(where: { $0.id == selectedPageID }) {
                selectedPageID = pages.first?.id ?? ""
            }
        }
        .onChange(of: isPagingDisabled) {
            hudVisible = false
            pageDotsVisible = false
        }
        .onChange(of: selectedPageID) { _, newValue in
            preferences.selectedPageID = newValue
            flashPageDots()
        }
        .onChange(of: preferences.selectedPageID) { _, newValue in
            if pages.contains(where: { $0.id == newValue }), selectedPageID != newValue {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                    selectedPageID = newValue
                }
            }
        }
        .onDisappear {
            hudHideTask?.cancel()
            dotsHideTask?.cancel()
        }
    }

    private func stageBody(now: Date) -> some View {
        let drift = DeskStandBurnInDrift.offset(
            for: now,
            maxAmplitude: maxDriftAmplitude,
            enabled: burnInDriftEnabled && fixedClock == nil
        )

        return ZStack {
            effectiveBackground
                .ignoresSafeArea()

            if ambientGlow != .clear {
                RadialGradient(
                    colors: [
                        preferences.tone == .nightRed
                            ? Color(red: 1.0, green: 0.22, blue: 0.18).opacity(0.11)
                            : ambientGlow,
                        Color.clear
                    ],
                    center: .topLeading,
                    startRadius: 24,
                    endRadius: 480
                )
                .ignoresSafeArea()
                .allowsHitTesting(false)
            }

            pagedSurface(now: now)
                .contentShape(Rectangle())
                .offset(drift)
                .modifier(NightRedModifier(active: preferences.tone == .nightRed))
                .simultaneousGesture(
                    TapGesture().onEnded {
                        guard !isPagingDisabled || context.posture.isDuoHalfFold else { return }
                        toggleHUD()
                    }
                )

            if preferences.isDimmed {
                Color.black
                    .opacity(0.44)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }

            if showsHUD { overlayStack }
        }
        .overlay(alignment: .topTrailing) {
            if showsCornerExit {
                Button { context.exit() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(.white.opacity(0.18), in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(copy.exitLabel)
                .accessibilityIdentifier("deskstand.exit.landscapeCorner")
                .opacity(hudVisible ? 0.92 : 0.48)
                .padding(.top, max(12, context.occlusionInsets.top + 8))
                .padding(.trailing, max(resolvedPageMargins.trailing - 46, 8))
                .offset(drift)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: preferences.tone)
        .animation(.easeInOut(duration: 0.25), value: preferences.isDimmed)
        .animation(.spring(response: 0.30, dampingFraction: 0.86), value: hudVisible)
    }

    private var showsHUD: Bool { !isPagingDisabled || context.posture.isDuoHalfFold }
    private var showsCornerExit: Bool { showsCornerExitButton && showsHUD }

    private var resolvedPageMargins: EdgeInsets {
        DeskStandEdgeMarginResolver.resolve(
            safeArea: context.safeAreaInsets,
            occlusion: context.occlusionInsets,
            isLandscape: context.isLandscape,
            posture: context.posture,
            cutoutEdge: context.cutoutEdge,
            reservesCornerExitGutter: showsCornerExit
        )
    }

    private var effectiveBackground: Color {
        preferences.tone == .nightRed ? .black : backgroundColor
    }

    @ViewBuilder
    private func pagedSurface(now: Date) -> some View {
        if pages.count <= 1, let only = pages.first {
            paddedPage(only, now: now)
        } else if isPagingDisabled {
            if let current = pages.first(where: { $0.id == selectedPageID }) ?? pages.first {
                paddedPage(current, now: now)
            }
        } else {
            #if os(iOS)
            TabView(selection: $selectedPageID) {
                ForEach(pages) { page in
                    paddedPage(page, now: now)
                        .tag(page.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea()
            .clipped()
            #else
            if let current = pages.first(where: { $0.id == selectedPageID }) ?? pages.first {
                paddedPage(current, now: now)
            }
            #endif
        }
    }

    private func paddedPage(_ page: DeskStandPage, now: Date) -> some View {
        let margins = resolvedPageMargins
        return pageContent(page, now)
            .padding(.top, margins.top)
            .padding(.bottom, margins.bottom)
            .padding(.leading, margins.leading)
            .padding(.trailing, margins.trailing)
    }

    private var overlayStack: some View {
        VStack(spacing: 8) {
            Spacer(minLength: 0)

            if hudVisible {
                DeskStandHUD(
                    pages: pages,
                    selectedPageID: $selectedPageID,
                    preferences: preferences,
                    context: context,
                    accent: preferences.tone == .nightRed ? Color(red: 1.0, green: 0.30, blue: 0.26) : accent,
                    copy: copy,
                    onInteract: scheduleHUDHide,
                    extraControls: extraControls
                )
                .padding(.bottom, 12)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if pages.count > 1 && pageDotsVisible && !isPagingDisabled {
                DeskStandPageDots(
                    pages: pages,
                    selectedPageID: selectedPageID,
                    accent: preferences.tone == .nightRed ? Color(red: 1.0, green: 0.30, blue: 0.26) : accent
                )
                .padding(.bottom, 10)
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 16)
    }

    private func toggleHUD() {
        withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
            hudVisible.toggle()
        }
        if hudVisible {
            scheduleHUDHide()
        } else {
            hudHideTask?.cancel()
        }
    }

    private func scheduleHUDHide() {
        hudHideTask?.cancel()
        guard fixedClock == nil else { return }
        hudHideTask = Task { @MainActor in
            try? await Task.sleep(for: hudAutoHideDelay)
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.28)) {
                hudVisible = false
            }
        }
    }

    private func flashPageDots() {
        dotsHideTask?.cancel()
        withAnimation(.easeOut(duration: 0.18)) {
            pageDotsVisible = true
        }
        guard fixedClock == nil else { return }
        dotsHideTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.8))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.35)) {
                pageDotsVisible = false
            }
        }
    }
}

private struct NightRedModifier: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        if active {
            content
                .saturation(0)
                .colorMultiply(Color(red: 1.0, green: 0.24, blue: 0.20))
        } else {
            content
        }
    }
}

private extension View {
    @ViewBuilder
    func deskStandSystemChromeHidden() -> some View {
        #if os(iOS)
        self
            .statusBarHidden(true)
            .persistentSystemOverlays(.hidden)
        #else
        self
        #endif
    }
}
