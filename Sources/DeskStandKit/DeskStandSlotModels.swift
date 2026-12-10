import Foundation
import Observation
import SwiftUI

/// Fixed size classes supported by a StandBy desk layout.
public enum DeskStandSlotSize: String, Codable, Hashable, Sendable, CaseIterable {
    /// Compact metric tile (e.g. bottom telemetry rail).
    case mini
    /// Medium auxiliary block (e.g. left-column card under the status ticket).
    case medium
    /// Tall hero card with primary numeral and trend graph.
    case hero
}

/// Identifier protocol for widgets that can occupy fixed-size StandBy desk slots.
public protocol DeskStandWidgetKind: RawRepresentable, CaseIterable, Codable, Hashable, Identifiable, Sendable
where RawValue == String {}

public extension DeskStandWidgetKind {
    var id: String { rawValue }
}

/// Static definition of one swappable slot on a StandBy console.
public struct DeskStandSlotSpec<Kind: DeskStandWidgetKind>: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let size: DeskStandSlotSize
    public let defaultWidget: Kind

    public init(id: String, title: String, size: DeskStandSlotSize, defaultWidget: Kind) {
        self.id = id
        self.title = title
        self.size = size
        self.defaultWidget = defaultWidget
    }
}

/// Static catalog metadata for one StandBy widget option.
public struct DeskStandWidgetDescriptor<Kind: DeskStandWidgetKind>: Identifiable, Sendable {
    public var id: Kind { kind }
    public let kind: Kind
    public let title: String
    public let summary: String
    public let symbol: String
    public let tint: Color
    public let supportedSizes: Set<DeskStandSlotSize>

    public init(
        kind: Kind,
        title: String,
        summary: String,
        symbol: String,
        tint: Color,
        supportedSizes: Set<DeskStandSlotSize> = Set(DeskStandSlotSize.allCases)
    ) {
        self.kind = kind
        self.title = title
        self.summary = summary
        self.symbol = symbol
        self.tint = tint
        self.supportedSizes = supportedSizes
    }

    public func supports(_ size: DeskStandSlotSize) -> Bool {
        supportedSizes.contains(size)
    }
}

/// Persisted slot-to-widget assignment store for customizable fixed-size StandBy blocks.
@Observable
@MainActor
public final class DeskStandSlotStore<Kind: DeskStandWidgetKind> {
    public let slots: [DeskStandSlotSpec<Kind>]
    public let descriptors: [DeskStandWidgetDescriptor<Kind>]
    public private(set) var assignments: [String: Kind]

    private let storageKey: String
    private let defaults: UserDefaults?
    private let descriptorByKind: [Kind: DeskStandWidgetDescriptor<Kind>]
    private let slotByID: [String: DeskStandSlotSpec<Kind>]

    public init(
        slots: [DeskStandSlotSpec<Kind>],
        descriptors: [DeskStandWidgetDescriptor<Kind>],
        storageKey: String = "deskstand.slots.v1",
        defaults: UserDefaults = .standard,
        inMemory: Bool = false,
        initialOverrides: [String: Kind] = [:]
    ) {
        self.slots = slots
        self.descriptors = descriptors
        self.storageKey = storageKey
        self.defaults = inMemory ? nil : defaults
        self.descriptorByKind = Dictionary(uniqueKeysWithValues: descriptors.map { ($0.kind, $0) })
        self.slotByID = Dictionary(uniqueKeysWithValues: slots.map { ($0.id, $0) })

        var resolved: [String: Kind] = [:]
        for slot in slots {
            resolved[slot.id] = slot.defaultWidget
        }

        if let data = self.defaults?.data(forKey: storageKey),
           let saved = try? JSONDecoder().decode([String: Kind].self, from: data) {
            for (slotID, kind) in saved {
                if let slot = self.slotByID[slotID],
                   self.descriptorByKind[kind]?.supports(slot.size) == true {
                    resolved[slotID] = kind
                }
            }
        }

        for (slotID, kind) in initialOverrides {
            if let slot = self.slotByID[slotID],
               self.descriptorByKind[kind]?.supports(slot.size) == true {
                resolved[slotID] = kind
            }
        }

        self.assignments = resolved
    }

    public func widget(for slotID: String) -> Kind {
        if let assigned = assignments[slotID] {
            return assigned
        }
        if let spec = slotByID[slotID] {
            return spec.defaultWidget
        }
        return descriptors.first!.kind
    }

    public func descriptor(for kind: Kind) -> DeskStandWidgetDescriptor<Kind>? {
        descriptorByKind[kind]
    }

    public func slot(id: String) -> DeskStandSlotSpec<Kind>? {
        slotByID[id]
    }

    public func compatibleWidgets(for slot: DeskStandSlotSpec<Kind>) -> [DeskStandWidgetDescriptor<Kind>] {
        descriptors.filter { $0.supports(slot.size) }
    }

    /// Assigns `kind` to `slotID`. If another slot of the same size already displays `kind` and
    /// supports the displaced widget, their contents swap cleanly to avoid accidental duplicates.
    public func assign(_ kind: Kind, to slotID: String) {
        guard let targetSlot = slotByID[slotID],
              let incomingDesc = descriptorByKind[kind],
              incomingDesc.supports(targetSlot.size) else {
            return
        }

        let previous = widget(for: slotID)
        guard previous != kind else { return }

        if let duplicateSlot = slots.first(where: {
            $0.id != slotID && $0.size == targetSlot.size && assignments[$0.id] == kind
        }), descriptorByKind[previous]?.supports(duplicateSlot.size) == true {
            assignments[duplicateSlot.id] = previous
        }

        assignments[slotID] = kind
        save()
    }

    /// Returns `true` if `sourceSlotID` and `targetSlotID` can legally exchange widgets.
    public func canSwap(_ sourceSlotID: String, with targetSlotID: String) -> Bool {
        guard sourceSlotID != targetSlotID,
              let sourceSlot = slotByID[sourceSlotID],
              let targetSlot = slotByID[targetSlotID] else {
            return false
        }
        let sourceWidget = widget(for: sourceSlotID)
        let targetWidget = widget(for: targetSlotID)
        return descriptorByKind[sourceWidget]?.supports(targetSlot.size) == true
            && descriptorByKind[targetWidget]?.supports(sourceSlot.size) == true
    }

    /// Swaps the widgets displayed by two slots (works across different sizes when both widgets support both sizes).
    @discardableResult
    public func swapSlots(_ sourceSlotID: String, _ targetSlotID: String) -> Bool {
        guard canSwap(sourceSlotID, with: targetSlotID) else { return false }
        let sourceWidget = widget(for: sourceSlotID)
        let targetWidget = widget(for: targetSlotID)
        assignments[sourceSlotID] = targetWidget
        assignments[targetSlotID] = sourceWidget
        save()
        return true
    }

    public func resetToDefaults() {
        var resolved: [String: Kind] = [:]
        for slot in slots {
            resolved[slot.id] = slot.defaultWidget
        }
        assignments = resolved
        save()
    }

    private func save() {
        guard let defaults else { return }
        if let data = try? JSONEncoder().encode(assignments) {
            defaults.set(data, forKey: storageKey)
        }
    }
}
