import SwiftUI

/// Localizable copy strings for `DeskStandSlotPickerSheet`.
public struct DeskStandPickerCopy: Sendable {
    public var title: String
    public var pinnedBanner: String
    public var clockSectionTitle: String
    public var clockCompactLabel: String
    public var clockStandardLabel: String
    public var clockLargeLabel: String
    public var heroSectionTitle: String
    public var mediumSectionTitle: String
    public var miniSectionTitle: String
    public var resetButton: String
    public var doneButton: String
    public var chooseWidgetPrefix: String

    public init(
        title: String = "Desk Widgets",
        pinnedBanner: String = "Only the clock stays pinned. Choose its block size above, then tap any slot below to swap its widget.",
        clockSectionTitle: String = "Clock Block (Pinned)",
        clockCompactLabel: String = "Compact",
        clockStandardLabel: String = "Standard",
        clockLargeLabel: String = "Large",
        heroSectionTitle: String = "Hero Panels",
        mediumSectionTitle: String = "Side Blocks",
        miniSectionTitle: String = "Bottom Rail",
        resetButton: String = "Reset Defaults",
        doneButton: String = "Done",
        chooseWidgetPrefix: String = "Choose widget for"
    ) {
        self.title = title
        self.pinnedBanner = pinnedBanner
        self.clockSectionTitle = clockSectionTitle
        self.clockCompactLabel = clockCompactLabel
        self.clockStandardLabel = clockStandardLabel
        self.clockLargeLabel = clockLargeLabel
        self.heroSectionTitle = heroSectionTitle
        self.mediumSectionTitle = mediumSectionTitle
        self.miniSectionTitle = miniSectionTitle
        self.resetButton = resetButton
        self.doneButton = doneButton
        self.chooseWidgetPrefix = chooseWidgetPrefix
    }

    public static let `default` = DeskStandPickerCopy()
}

/// Reusable dark OLED sheet for customizing fixed-size StandBy desk slots and the pinned clock size.
public struct DeskStandSlotPickerSheet<Kind: DeskStandWidgetKind>: View {
    private let store: DeskStandSlotStore<Kind>
    private let preferences: DeskStandPreferences?
    private let hiddenSlotIDs: (DeskStandClockSize) -> Set<String>
    private let accent: Color
    private let copy: DeskStandPickerCopy
    private let initialSlotID: String?
    private let onDone: () -> Void

    @State private var activeSlotID: String?

    public init(
        store: DeskStandSlotStore<Kind>,
        preferences: DeskStandPreferences? = nil,
        hiddenSlotIDs: @escaping (DeskStandClockSize) -> Set<String> = { _ in [] },
        accent: Color = .blue,
        copy: DeskStandPickerCopy = .default,
        focusedSlotID: String? = nil,
        onDone: @escaping () -> Void
    ) {
        self.store = store
        self.preferences = preferences
        self.hiddenSlotIDs = hiddenSlotIDs
        self.accent = accent
        self.copy = copy
        self.initialSlotID = focusedSlotID
        self.onDone = onDone
        _activeSlotID = State(initialValue: focusedSlotID)
    }

    public var body: some View {
        NavigationStack {
            Group {
                if let activeSlotID, let slot = store.slot(id: activeSlotID) {
                    singleSlotList(slot)
                } else {
                    allSlotsList
                }
            }
            .navigationTitle(activeSlot.map { $0.title } ?? copy.title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                if initialSlotID == nil && activeSlotID != nil {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(copy.title) {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                activeSlotID = nil
                            }
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(copy.doneButton, action: onDone)
                        .fontWeight(.semibold)
                }
            }
        }
        .tint(accent)
        .preferredColorScheme(.dark)
    }

    private var activeSlot: DeskStandSlotSpec<Kind>? {
        activeSlotID.flatMap { store.slot(id: $0) }
    }

    private func clockSizeSelector(_ preferences: DeskStandPreferences) -> some View {
        let items: [(DeskStandClockSize, String)] = [
            (.compact, copy.clockCompactLabel),
            (.standard, copy.clockStandardLabel),
            (.large, copy.clockLargeLabel)
        ]
        return HStack(spacing: 4) {
            ForEach(items, id: \.0) { size, label in
                let selected = preferences.clockSize == size
                Button {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                        preferences.clockSize = size
                    }
                } label: {
                    Text(label)
                        .font(.subheadline.weight(selected ? .semibold : .medium))
                        .foregroundStyle(selected ? .white : .secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(
                            selected ? accent.opacity(0.32) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(selected ? accent.opacity(0.65) : Color.clear, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private var allSlotsList: some View {
        let hidden = preferences.map { hiddenSlotIDs($0.clockSize) } ?? []

        return List {
            if let preferences {
                Section {
                    clockSizeSelector(preferences)

                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "pin.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(accent)
                            .padding(.top, 2)
                        Text(copy.pinnedBanner)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text(copy.clockSectionTitle)
                }
            } else {
                Section {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "pin.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(accent)
                            .padding(.top, 2)
                        Text(copy.pinnedBanner)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                }
            }

            slotSection(size: .medium, title: copy.mediumSectionTitle, hidden: hidden)
            slotSection(size: .hero, title: copy.heroSectionTitle, hidden: hidden)
            slotSection(size: .mini, title: copy.miniSectionTitle, hidden: hidden)

            Section {
                Button(role: .destructive) {
                    store.resetToDefaults()
                    preferences?.clockSize = .standard
                } label: {
                    Label(copy.resetButton, systemImage: "arrow.counterclockwise")
                }
            }
        }
    }

    @ViewBuilder
    private func slotSection(size: DeskStandSlotSize, title: String, hidden: Set<String>) -> some View {
        let matching = store.slots.filter { $0.size == size && !hidden.contains($0.id) }
        if !matching.isEmpty {
            Section(title) {
                ForEach(matching) { slot in
                    let kind = store.widget(for: slot.id)
                    let desc = store.descriptor(for: kind)
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            activeSlotID = slot.id
                        }
                    } label: {
                        HStack(spacing: 12) {
                            if let desc {
                                Image(systemName: desc.symbol)
                                    .font(.callout.weight(.semibold))
                                    .foregroundStyle(desc.tint)
                                    .frame(width: 30, height: 30)
                                    .background(desc.tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(slot.title)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Text(desc?.title ?? kind.rawValue)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.primary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func singleSlotList(_ slot: DeskStandSlotSpec<Kind>) -> some View {
        let current = store.widget(for: slot.id)
        let options = store.compatibleWidgets(for: slot)

        return List {
            Section {
                ForEach(options) { option in
                    let selected = option.kind == current
                    Button {
                        store.assign(option.kind, to: slot.id)
                        if initialSlotID != nil {
                            onDone()
                        } else {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                activeSlotID = nil
                            }
                        }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: option.symbol)
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(option.tint)
                                .frame(width: 32, height: 32)
                                .background(option.tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                            VStack(alignment: .leading, spacing: 2) {
                                Text(option.title)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text(option.summary)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }

                            Spacer()

                            if selected {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.title3)
                                    .foregroundStyle(accent)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("\(copy.chooseWidgetPrefix) \(slot.title)")
            }
        }
    }
}
