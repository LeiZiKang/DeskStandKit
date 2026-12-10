import SwiftUI

/// Stages of the entrance ceremony played when docking sideways into Desk Mode:
/// true-black curtain → frosted glass badge with mode title → crisp reveal of the live console.
public enum DeskStandCeremonyPhase: Equatable, Sendable {
    case idle
    case blackout
    case glass
    case reveal

    public var contentBlur: CGFloat { self == .blackout || self == .glass ? 26 : 0 }
    public var contentScale: CGFloat { self == .blackout || self == .glass ? 1.04 : 1 }
    public var blackOpacity: Double { self == .blackout ? 1 : 0 }
    public var glassOpacity: Double { self == .glass ? 1 : 0 }
    public var titleOpacity: Double { self == .glass ? 1 : 0 }
    public var titleScale: CGFloat {
        switch self {
        case .blackout: return 0.92
        case .glass: return 1.0
        case .reveal, .idle: return 1.05
        }
    }

    /// Runs the full entrance timeline on the main actor, stopping cleanly if cancelled.
    @MainActor
    public static func play(
        timing: DeskStandCeremonyTiming = .default,
        _ apply: @escaping @MainActor (DeskStandCeremonyPhase) -> Void
    ) async {
        apply(.blackout)
        guard await pause(timing.blackoutHold) else { return }
        withAnimation(.easeOut(duration: timing.glassFadeIn)) { apply(.glass) }
        guard await pause(timing.glassHold) else { return }
        withAnimation(.easeInOut(duration: timing.revealFadeOut)) { apply(.reveal) }
        guard await pause(timing.revealHold) else { return }
        apply(.idle)
    }

    private static func pause(_ seconds: Double) async -> Bool {
        guard seconds > 0 else { return !Task.isCancelled }
        try? await Task.sleep(for: .seconds(seconds))
        return !Task.isCancelled
    }
}

/// Configurable stage durations (in seconds) for `DeskStandCeremonyPhase.play`.
public struct DeskStandCeremonyTiming: Equatable, Sendable {
    public var blackoutHold: Double
    public var glassFadeIn: Double
    public var glassHold: Double
    public var revealFadeOut: Double
    public var revealHold: Double

    public init(
        blackoutHold: Double = 0.28,
        glassFadeIn: Double = 0.42,
        glassHold: Double = 0.85,
        revealFadeOut: Double = 0.55,
        revealHold: Double = 0.58
    ) {
        self.blackoutHold = blackoutHold
        self.glassFadeIn = glassFadeIn
        self.glassHold = glassHold
        self.revealFadeOut = revealFadeOut
        self.revealHold = revealHold
    }

    public static let `default` = DeskStandCeremonyTiming()
}

/// Visual styling for the entrance ceremony overlay so each host app matches its own brand/theme.
public struct DeskStandCeremonyStyle: Sendable {
    public var title: String
    public var subtitle: String?
    public var symbol: String
    public var accent: Color
    public var titleDesign: Font.Design
    public var uppercaseSubtitle: Bool

    public init(
        title: String = "Desk Mode",
        subtitle: String? = nil,
        symbol: String = "rectangle.landscape.rotate",
        accent: Color = .blue,
        titleDesign: Font.Design = .rounded,
        uppercaseSubtitle: Bool = true
    ) {
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.accent = accent
        self.titleDesign = titleDesign
        self.uppercaseSubtitle = uppercaseSubtitle
    }
}

/// Wraps the desk dashboard and renders the docking entrance ceremony on top of it.
public struct DeskStandCeremony<Content: View>: View {
    private let phase: DeskStandCeremonyPhase
    private let style: DeskStandCeremonyStyle
    private let content: Content

    public init(
        phase: DeskStandCeremonyPhase,
        style: DeskStandCeremonyStyle = .init(),
        @ViewBuilder content: () -> Content
    ) {
        self.phase = phase
        self.style = style
        self.content = content()
    }

    public var body: some View {
        ZStack {
            content
                .blur(radius: phase.contentBlur)
                .scaleEffect(phase.contentScale)

            if phase != .idle {
                ZStack {
                    Rectangle()
                        .fill(.ultraThinMaterial)
                        .overlay(
                            RadialGradient(
                                colors: [style.accent.opacity(0.22), Color.black.opacity(0.62)],
                                center: .center,
                                startRadius: 20,
                                endRadius: 360
                            )
                        )
                        .opacity(phase.glassOpacity)

                    Color.black.opacity(phase.blackOpacity)

                    VStack(spacing: 10) {
                        Image(systemName: style.symbol)
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundStyle(style.accent)
                        Text(style.title)
                            .font(.system(size: 36, weight: .semibold, design: style.titleDesign))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        if let subtitle = style.subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .tracking(1.1)
                                .textCase(style.uppercaseSubtitle ? .uppercase : nil)
                                .foregroundStyle(.white.opacity(0.62))
                                .lineLimit(1)
                        }
                    }
                    .padding(.horizontal, 28)
                    .scaleEffect(phase.titleScale)
                    .opacity(phase.titleOpacity)
                }
                .environment(\.colorScheme, .dark)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }
}
