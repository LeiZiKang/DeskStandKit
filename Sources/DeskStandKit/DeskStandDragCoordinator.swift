import Observation
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Manages Desk Mode slot drag-and-drop state, target hover highlighting, and floating lifted slot coordinates.
@MainActor
@Observable
public final class DeskStandSlotDragSession {
    public var draggedSlotID: String?
    public var hoveredSlotID: String?
    public var floatingOrigin: CGPoint
    public var draggedSize: CGSize

    @ObservationIgnored public var slotFrames: [String: CGRect] = [:]
    @ObservationIgnored private var grabOffset: CGSize = .zero
    #if canImport(UIKit)
    @ObservationIgnored weak var stageView: UIView?
    #endif

    public init() {
        self.draggedSlotID = nil
        self.hoveredSlotID = nil
        self.floatingOrigin = .zero
        self.draggedSize = .zero
    }

    public var isDragging: Bool { draggedSlotID != nil }

    public func updateFrame(_ frame: CGRect, for slotID: String) {
        if slotFrames[slotID] != frame {
            slotFrames[slotID] = frame
        }
    }

    public func beginDrag(slotID: String, fingerInStage: CGPoint) {
        guard draggedSlotID == nil else { return }
        let rect = slotFrames[slotID] ?? CGRect(origin: fingerInStage, size: CGSize(width: 160, height: 110))
        draggedSlotID = slotID
        hoveredSlotID = nil
        draggedSize = rect.size
        grabOffset = CGSize(width: fingerInStage.x - rect.minX, height: fingerInStage.y - rect.minY)
        floatingOrigin = rect.origin
        DeskDragHaptics.mediumImpact()
    }

    public func updateDrag(
        slotID: String,
        fingerInStage: CGPoint,
        canSwap: (String, String) -> Bool
    ) {
        guard draggedSlotID == slotID else { return }
        floatingOrigin = CGPoint(
            x: fingerInStage.x - grabOffset.width,
            y: fingerInStage.y - grabOffset.height
        )

        let nextHover = Self.hitTestTarget(
            draggedSlotID: slotID,
            fingerPoint: fingerInStage,
            frames: slotFrames,
            canSwap: canSwap
        )
        if nextHover != hoveredSlotID {
            hoveredSlotID = nextHover
            if nextHover != nil {
                DeskDragHaptics.selection()
            }
        }
    }

    public func endDrag(slotID: String, onSwap: (String, String) -> Void) {
        guard draggedSlotID == slotID else { return }
        let target = hoveredSlotID
        draggedSlotID = nil
        hoveredSlotID = nil
        draggedSize = .zero
        if let target {
            onSwap(slotID, target)
            DeskDragHaptics.lightImpact()
        }
    }

    public func cancelDrag() {
        guard draggedSlotID != nil || hoveredSlotID != nil else { return }
        draggedSlotID = nil
        hoveredSlotID = nil
        draggedSize = .zero
    }

    /// Pure hit-testing helper for unit tests and runtime target highlighting.
    public static func hitTestTarget(
        draggedSlotID: String,
        fingerPoint: CGPoint,
        frames: [String: CGRect],
        canSwap: (String, String) -> Bool
    ) -> String? {
        for (candidateID, rect) in frames where candidateID != draggedSlotID {
            if rect.contains(fingerPoint), canSwap(draggedSlotID, candidateID) {
                return candidateID
            }
        }
        return nil
    }
}

/// Coordinate-space anchor and floating overlay wrapper for a Desk Mode drag-and-drop stage.
public struct DeskStandDragStageModifier<FloatingContent: View>: ViewModifier {
    let session: DeskStandSlotDragSession
    let isEditing: Bool
    let coordinateSpaceName: String
    let accent: Color
    let cornerRadius: CGFloat
    let floatingContent: (String) -> FloatingContent

    @Environment(\.scenePhase) private var scenePhase

    public init(
        session: DeskStandSlotDragSession,
        isEditing: Bool,
        coordinateSpaceName: String = "DeskStand.DragStage",
        accent: Color,
        cornerRadius: CGFloat = 18,
        @ViewBuilder floatingContent: @escaping (String) -> FloatingContent
    ) {
        self.session = session
        self.isEditing = isEditing
        self.coordinateSpaceName = coordinateSpaceName
        self.accent = accent
        self.cornerRadius = cornerRadius
        self.floatingContent = floatingContent
    }

    public func body(content: Content) -> some View {
        content
            .coordinateSpace(name: coordinateSpaceName)
            #if canImport(UIKit)
            .background(DeskStageContainerProbe(session: session))
            #endif
            .overlay(alignment: .topLeading) {
                if let draggedID = session.draggedSlotID,
                   session.draggedSize.width > 0,
                   session.draggedSize.height > 0 {
                    floatingContent(draggedID)
                        .frame(width: session.draggedSize.width, height: session.draggedSize.height)
                        .overlay {
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .strokeBorder(accent.opacity(0.9), lineWidth: 1.8)
                        }
                        .scaleEffect(1.04)
                        .shadow(color: .black.opacity(0.55), radius: 22, y: 10)
                        .offset(x: session.floatingOrigin.x, y: session.floatingOrigin.y)
                        .allowsHitTesting(false)
                        .zIndex(100)
                }
            }
            .onChange(of: isEditing) { _, editing in
                if !editing { session.cancelDrag() }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { session.cancelDrag() }
            }
            .onDisappear {
                session.cancelDrag()
            }
    }
}

/// Attaches edit-mode drag-to-swap, top-center grip handle, drop-target glow, and tap-to-replace to one desk slot.
public struct DeskStandDraggableSlotModifier: ViewModifier {
    let slotID: String
    let isEditing: Bool
    let accent: Color
    let cornerRadius: CGFloat
    let coordinateSpaceName: String
    let session: DeskStandSlotDragSession
    let canSwap: (String, String) -> Bool
    let onSwap: (String, String) -> Void
    let onTapToReplace: () -> Void
    let onLongPressEnterEdit: () -> Void

    public init(
        slotID: String,
        isEditing: Bool,
        accent: Color,
        cornerRadius: CGFloat = 18,
        coordinateSpaceName: String = "DeskStand.DragStage",
        session: DeskStandSlotDragSession,
        canSwap: @escaping (String, String) -> Bool,
        onSwap: @escaping (String, String) -> Void,
        onTapToReplace: @escaping () -> Void,
        onLongPressEnterEdit: @escaping () -> Void
    ) {
        self.slotID = slotID
        self.isEditing = isEditing
        self.accent = accent
        self.cornerRadius = cornerRadius
        self.coordinateSpaceName = coordinateSpaceName
        self.session = session
        self.canSwap = canSwap
        self.onSwap = onSwap
        self.onTapToReplace = onTapToReplace
        self.onLongPressEnterEdit = onLongPressEnterEdit
    }

    public func body(content: Content) -> some View {
        let isDragged = session.draggedSlotID == slotID
        let isHovered = session.hoveredSlotID == slotID

        content
            .allowsHitTesting(!isEditing)
            .opacity(isDragged ? 0.16 : 1.0)
            .overlay {
                if isDragged {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(accent.opacity(0.10))
                        .overlay(
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .strokeBorder(accent.opacity(0.65), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                        )
                        .allowsHitTesting(false)
                } else if isHovered {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(accent.opacity(0.16))
                        .overlay(
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .strokeBorder(accent, lineWidth: 2.2)
                        )
                        .allowsHitTesting(false)
                } else if isEditing {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(accent.opacity(0.45), lineWidth: 1.2)
                        .allowsHitTesting(false)
                }
            }
            .overlay {
                if isEditing {
                    #if canImport(UIKit)
                    DeskSlotTouchSurface(
                        slotID: slotID,
                        session: session,
                        canSwap: canSwap,
                        onSwap: onSwap,
                        onTap: onTapToReplace
                    )
                    #else
                    Color.clear
                        .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                        .onTapGesture(perform: onTapToReplace)
                    #endif
                }
            }
            .overlay(alignment: .top) {
                if isEditing {
                    gripHandle(isHidden: isDragged)
                }
            }
            .scaleEffect(isHovered ? 1.02 : 1.0)
            .animation(.spring(response: 0.24, dampingFraction: 0.82), value: isHovered)
            .background(frameTracker)
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.45).onEnded { _ in
                    guard !isEditing else { return }
                    DeskDragHaptics.mediumImpact()
                    onLongPressEnterEdit()
                }
            )
    }

    private func gripHandle(isHidden: Bool) -> some View {
        ZStack {
            Capsule()
                .fill(Color(white: 0.16, opacity: 0.94))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.32), lineWidth: 0.8))
                .frame(width: 34, height: 15)
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 8.5, weight: .bold))
                .foregroundStyle(.white.opacity(0.88))
        }
        .opacity(isHidden ? 0 : 1)
        .allowsHitTesting(false)
        .offset(y: -7)
    }

    private var frameTracker: some View {
        GeometryReader { proxy in
            let frame = proxy.frame(in: .named(coordinateSpaceName))
            Color.clear
                .onAppear { session.updateFrame(frame, for: slotID) }
                .onChange(of: frame) { _, updated in session.updateFrame(updated, for: slotID) }
        }
    }
}
