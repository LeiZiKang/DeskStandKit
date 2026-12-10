import SwiftUI

/// Localizable copy strings for the floating `DeskStandHUD` control dock.
/// Defaults to English so `DeskStandKit` works standalone out of the box.
public struct DeskStandHUDCopy: Sendable {
    public var nightRedLabel: String
    public var dimLabel: String
    public var keepAwakeLabel: String
    public var exitLabel: String
    public var rotateHint: String

    public init(
        nightRedLabel: String = "Night Tint",
        dimLabel: String = "Dim",
        keepAwakeLabel: String = "Stay Awake",
        exitLabel: String = "Exit",
        rotateHint: String = "Rotate sideways for full Desk Mode"
    ) {
        self.nightRedLabel = nightRedLabel
        self.dimLabel = dimLabel
        self.keepAwakeLabel = keepAwakeLabel
        self.exitLabel = exitLabel
        self.rotateHint = rotateHint
    }

    public static let `default` = DeskStandHUDCopy()
}

/// Compact floating OLED control dock revealed on tap and auto-hidden when idle.
struct DeskStandHUD<ExtraControls: View>: View {
    let pages: [DeskStandPage]
    @Binding var selectedPageID: String
    let preferences: DeskStandPreferences
    let context: DeskStandContext
    let accent: Color
    let copy: DeskStandHUDCopy
    let onInteract: () -> Void
    @ViewBuilder let extraControls: () -> ExtraControls

    var body: some View {
        HStack(spacing: 6) {
            if pages.count > 1 {
                HStack(spacing: 3) {
                    ForEach(pages) { page in
                        let selected = page.id == selectedPageID
                        Button {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                selectedPageID = page.id
                            }
                            onInteract()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: page.symbol)
                                    .font(.system(size: 11, weight: .semibold))
                                if selected && context.isLandscape {
                                    Text(page.title)
                                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                                        .lineLimit(1)
                                }
                            }
                            .foregroundStyle(selected ? .white : .white.opacity(0.62))
                            .padding(.horizontal, (selected && context.isLandscape) ? 10 : 8)
                            .padding(.vertical, 6)
                            .background(
                                selected ? accent.opacity(0.32) : Color.clear,
                                in: Capsule()
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(page.title)
                    }
                }

                hudDivider
            }

            extraControls()

            hudToggleButton(
                symbol: preferences.tone == .nightRed ? "moon.stars.fill" : "moon.stars",
                label: copy.nightRedLabel,
                active: preferences.tone == .nightRed,
                activeTint: Color(red: 1.0, green: 0.30, blue: 0.26)
            ) {
                withAnimation(.easeInOut(duration: 0.25)) {
                    preferences.toggleNightRed()
                }
                onInteract()
            }

            hudToggleButton(
                symbol: preferences.isDimmed ? "sun.min.fill" : "sun.max",
                label: copy.dimLabel,
                active: preferences.isDimmed,
                activeTint: accent
            ) {
                withAnimation(.easeInOut(duration: 0.25)) {
                    preferences.isDimmed.toggle()
                }
                onInteract()
            }

            hudToggleButton(
                symbol: preferences.keepAwake ? "bolt.badge.clock.fill" : "moon.zzz",
                label: copy.keepAwakeLabel,
                active: preferences.keepAwake,
                activeTint: accent
            ) {
                preferences.keepAwake.toggle()
                onInteract()
            }

            if context.isManual {
                hudDivider
                Button {
                    context.exit()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                        if context.isLandscape {
                            Text(copy.exitLabel)
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, context.isLandscape ? 10 : 8)
                    .padding(.vertical, 6)
                    .background(Color.white.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(copy.exitLabel)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(.ultraThinMaterial, in: Capsule())
        .background(Color.black.opacity(0.58), in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8)
        )
        .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
        .environment(\.colorScheme, .dark)
    }

    private var hudDivider: some View {
        Capsule()
            .fill(Color.white.opacity(0.16))
            .frame(width: 1, height: 18)
            .padding(.horizontal, 2)
    }

    private func hudToggleButton(
        symbol: String,
        label: String,
        active: Bool,
        activeTint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(active ? activeTint : .white.opacity(0.68))
                .frame(width: 30, height: 28)
                .background(
                    active ? activeTint.opacity(0.20) : Color.clear,
                    in: Circle()
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(active ? "On" : "Off")
    }
}

/// Subtle bottom page dots that briefly illuminate when swiping pages or inspecting the HUD.
struct DeskStandPageDots: View {
    let pages: [DeskStandPage]
    let selectedPageID: String
    let accent: Color

    var body: some View {
        HStack(spacing: 6) {
            ForEach(pages) { page in
                let selected = page.id == selectedPageID
                Capsule()
                    .fill(selected ? accent : Color.white.opacity(0.26))
                    .frame(width: selected ? 16 : 6, height: 5)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color.black.opacity(0.38), in: Capsule())
        .animation(.spring(response: 0.28, dampingFraction: 0.84), value: selectedPageID)
        .accessibilityHidden(true)
    }
}
