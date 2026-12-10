import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

#if canImport(UIKit)
struct DeskStageContainerProbe: UIViewRepresentable {
    let session: DeskStandSlotDragSession

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        session.stageView = view
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        session.stageView = uiView
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: .zero)
    }
}

struct DeskSlotTouchSurface: UIViewRepresentable {
    let slotID: String
    let session: DeskStandSlotDragSession
    let canSwap: (String, String) -> Bool
    let onSwap: (String, String) -> Void
    let onTap: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(slotID: slotID, session: session, canSwap: canSwap, onSwap: onSwap, onTap: onTap)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.backgroundColor = .clear

        let gripPress = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePress(_:)))
        gripPress.minimumPressDuration = 0.02
        gripPress.allowableMovement = 24
        gripPress.cancelsTouchesInView = true
        gripPress.delegate = context.coordinator
        context.coordinator.gripPress = gripPress
        view.addGestureRecognizer(gripPress)

        let bodyPress = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePress(_:)))
        bodyPress.minimumPressDuration = 0.14
        bodyPress.allowableMovement = 14
        bodyPress.cancelsTouchesInView = true
        bodyPress.require(toFail: gripPress)
        view.addGestureRecognizer(bodyPress)

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap))
        tap.require(toFail: gripPress)
        tap.require(toFail: bodyPress)
        view.addGestureRecognizer(tap)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.slotID = slotID
        context.coordinator.session = session
        context.coordinator.canSwap = canSwap
        context.coordinator.onSwap = onSwap
        context.coordinator.onTap = onTap
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: .zero)
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var slotID: String
        var session: DeskStandSlotDragSession
        var canSwap: (String, String) -> Bool
        var onSwap: (String, String) -> Void
        var onTap: () -> Void
        weak var gripPress: UILongPressGestureRecognizer?

        init(
            slotID: String,
            session: DeskStandSlotDragSession,
            canSwap: @escaping (String, String) -> Bool,
            onSwap: @escaping (String, String) -> Void,
            onTap: @escaping () -> Void
        ) {
            self.slotID = slotID
            self.session = session
            self.canSwap = canSwap
            self.onSwap = onSwap
            self.onTap = onTap
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard gestureRecognizer === gripPress, let view = gestureRecognizer.view else { return true }
            let point = touch.location(in: view)
            return point.y <= 24 && abs(point.x - view.bounds.midX) <= 30
        }

        @objc func handleTap() {
            onTap()
        }

        @objc func handlePress(_ recognizer: UILongPressGestureRecognizer) {
            guard let stageView = session.stageView else {
                session.cancelDrag()
                return
            }
            let point = recognizer.location(in: stageView)
            switch recognizer.state {
            case .began:
                session.beginDrag(slotID: slotID, fingerInStage: point)
            case .changed:
                session.updateDrag(slotID: slotID, fingerInStage: point, canSwap: canSwap)
            case .ended:
                session.endDrag(slotID: slotID, onSwap: onSwap)
            case .cancelled, .failed:
                session.cancelDrag()
            default:
                break
            }
        }
    }
}
#endif

enum DeskDragHaptics {
    @MainActor static func selection() {
        #if canImport(UIKit)
        UISelectionFeedbackGenerator().selectionChanged()
        #endif
    }

    @MainActor static func lightImpact() {
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }

    @MainActor static func mediumImpact() {
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        #endif
    }
}
