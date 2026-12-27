/// UIKit may report the same rotation during updateUIView, layout and window attachment.
/// Deliver the latest edge after the current main-actor update has returned.
@MainActor
final class DeskStandCutoutDelivery {
    var onChange: ((DeskStandCutoutEdge) -> Void)?
    private var lastDelivered: DeskStandCutoutEdge?
    private var latest: DeskStandCutoutEdge = .none
    private(set) var pending: Task<Void, Never>?

    func submit(_ edge: DeskStandCutoutEdge) {
        latest = edge
        guard pending == nil, edge != lastDelivered else { return }
        pending = Task { @MainActor [weak self] in
            // A new attachment may already own a different pending task.
            guard !Task.isCancelled, let self else { return }
            self.pending = nil
            let next = self.latest
            guard next != self.lastDelivered, let notify = self.onChange else { return }
            self.lastDelivered = next
            notify(next)
        }
    }

    func reset() {
        pending?.cancel()
        pending = nil
        lastDelivered = nil
    }
}
