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

    private var isCompactDock: Bool {
        context.containerSize.width < 720
    }

    var body: some View {
        HStack(spacing: isCompactDock ? 3 : 6) {
            if pages.count > 1 && !context.posture.isDuoHalfFold {
                HStack(spacing: isCompactDock ? 2 : 3) {
                    let consoles = pages.filter(\.isConsole)
                    if let first = consoles.first {
                        let current = consoles.first { $0.id == selectedPageID }
                        Menu {
                            ForEach(consoles) { page in
                                Button(page.title) {
                                    selectedPageID = page.id
                                    onInteract()
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: first.symbol)
                                if !isCompactDock { Text((current ?? first).title).lineLimit(1) }
                            }
                            .font(.caption.bold()).foregroundStyle(.white)
                            .padding(7).background(accent.opacity(current == nil ? 0 : 0.32), in: Capsule())
                        }
                        .accessibilityLabel((current ?? first).title)
                    }
                    ForEach(pages.filter { !$0.isConsole }) { page in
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
                                if selected && !isCompactDock {
                                    Text(page.title)
                                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                                        .lineLimit(1)
                                }
                            }
                            .foregroundStyle(selected ? .white : .white.opacity(0.62))
                            .padding(.horizontal, (selected && !isCompactDock) ? 10 : 7)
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

            hudDivider
            Button {
                context.exit()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                    if !isCompactDock {
                        Text(copy.exitLabel)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, isCompactDock ? 7 : 10)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.14), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(copy.exitLabel)
            .accessibilityIdentifier("deskstand.hud.exit")
        }
        .padding(.horizontal, isCompactDock ? 7 : 10)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule())
        .background(Color.black.opacity(0.58), in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8)
        )
        .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
        .frame(maxWidth: max(220, context.containerSize.width - 16))
        .environment(\.colorScheme, .dark)
    }

    private var hudDivider: some View {
        Capsule()
            .fill(Color.white.opacity(0.16))
            .frame(width: 1, height: 18)
            .padding(.horizontal, isCompactDock ? 1 : 2)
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
                .frame(width: isCompactDock ? 26 : 30, height: 28)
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
            let index = pages.firstIndex { $0.id == selectedPageID } ?? 0
            let start = min(max(0, index - 3), max(0, pages.count - 7))
            ForEach(pages.dropFirst(start).prefix(7)) { page in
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
