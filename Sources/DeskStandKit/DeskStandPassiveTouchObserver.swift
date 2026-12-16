#if canImport(UIKit)
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Tracks active window touches across their entire touch->move->lift lifecycle without ever transitioning
/// to `.began`/`.changed` or preventing other recognizers, so prolonged scrolls, drags, or `Quick Switch`
/// long presses inhibit StandBy continuously and start the 3.5s cooldown only after finger release.
struct DeskStandPassiveTouchObserver: UIViewRepresentable {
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

final class TouchObserverHostView: UIView {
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
        // Deliver the final release before disabling the callback during manual entry.
        if !isEnabled {
            recognizer.clearTrackedTouches()
        }
        self.isEnabled = isEnabled
        self.onTouchStateChange = onTouchStateChange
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
