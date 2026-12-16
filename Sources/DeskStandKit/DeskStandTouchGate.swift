import Observation

/// Keeps touch traffic off the view's observation path until it can change presentation.
@MainActor
@Observable
final class DeskStandTouchGate {
    struct Context: Equatable {
        let canMonitor: Bool
        let isManual: Bool
        let hasAccelerometer: Bool
        let isWideScreen: Bool
        let isPartiallyOpen: Bool
        let isHorizontalFoldActive: Bool

        var needsPresentationUpdate: Bool {
            canMonitor && (isWideScreen || isPartiallyOpen || isHorizontalFoldActive)
        }
    }

    @ObservationIgnored private var context: Context?
    @ObservationIgnored private var updateMotion: ((Bool) -> Void)?
    @ObservationIgnored private var blocked = false
    @ObservationIgnored private var deadline: ContinuousClock.Instant?
    @ObservationIgnored private var timer: Task<Void, Never>?
    private let now: () -> ContinuousClock.Instant

    init(now: @escaping () -> ContinuousClock.Instant = { .now }) {
        self.now = now
    }

    deinit { timer?.cancel() }

    // Geometry changes render before onChange updates the context. Always return
    // the live gate on that first frame, even if the touch began in portrait.
    var isSuppressingAutoOpen: Bool {
        access(keyPath: \.isSuppressingAutoOpen)
        return blocked
    }

    // A simulator has no motion samples to unlock rotation after returning to
    // portrait. Its rotation observer must also see expiry outside wide layouts.
    var isSuppressingSimulatedRotation: Bool {
        isSuppressingAutoOpen
    }

    func configure(_ context: Context, updateMotion: @escaping (Bool) -> Void) {
        self.context = context
        self.updateMotion = updateMotion
        updateMotion(blocked && !context.isManual)
    }

    func touchChanged(_ touching: Bool) {
        if touching {
            deadline = nil
            timer?.cancel()
            timer = nil
            setBlocked(true)
        } else {
            recordPortraitTouch()
        }
    }

    /// Arm suppression before clearing the manual binding can reevaluate rotation.
    func prepareForExit(isManual: Bool, isLandscape: Bool, hasAccelerometer: Bool, dismissLandscape: () -> Void) {
        guard isManual || isLandscape else { return }
        if hasAccelerometer {
            dismissLandscape()
        } else {
            recordPortraitTouch()
        }
    }

    func recordPortraitTouch() {
        deadline = now().advanced(by: .milliseconds(3500))
        setBlocked(true)
        guard timer == nil else { return }
        timer = Task { [weak self] in
            while !Task.isCancelled, let remaining = self?.refreshCooldown() {
                do { try await Task.sleep(for: remaining) }
                catch { return }
            }
        }
    }

    /// A new release can extend a running timer. Recheck the deadline on wake.
    func refreshCooldown() -> Duration? {
        guard let deadline else { return nil }
        let remaining = now().duration(to: deadline)
        guard remaining <= .zero else { return remaining }
        self.deadline = nil
        timer = nil
        setBlocked(false)
        return nil
    }

    private func setBlocked(_ value: Bool) {
        guard blocked != value else { return }
        // Both readers track one mutation, including before manual exit updates the context.
        if let context, !context.hasAccelerometer || context.needsPresentationUpdate {
            withMutation(keyPath: \.isSuppressingAutoOpen) { blocked = value }
        } else {
            blocked = value
        }
        updateMotion?(value && context?.isManual == false)
    }
}
