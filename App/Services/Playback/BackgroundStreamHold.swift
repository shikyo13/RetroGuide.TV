import Foundation

/// Keeps a channel's stream for a short time while the app is in the
/// background: it carries on after a brief absence and is released after a
/// longer one. Picture in Picture keeps the channel on however long the app is away.
@MainActor
final class BackgroundStreamHold {
    private enum Timing {
        /// How long the app can be in the background before the stream is
        /// released. Pulling Notification Center all the way down counts as
        /// the background on iPhone: a glance at it keeps the channel on.
        static let grace: Duration = .seconds(20)
    }

    private var backgroundedAt: ContinuousClock.Instant?
    private var release: Task<Void, Never>?

    func enteredBackground(_ tuner: Tuner) {
        // A tuner without a channel has nothing to hold, and releasing it would
        // let the screen sleep during the demo, which has its own.
        guard tuner.channel != nil, !tuner.isPictureInPictureActive else { return }
        backgroundedAt = .now
        release?.cancel()
        // Out of sight and not in Picture in Picture: hold the stream rather
        // than play sound to a picture that can't be drawn.
        guard tuner.leavesSight() else { return }
        release = Task { [weak tuner] in
            try? await Task.sleep(for: Timing.grace)
            guard !Task.isCancelled, let tuner, !tuner.isPictureInPictureActive else { return }
            tuner.suspend()
        }
    }

    /// Back in the app: the channel continues full screen, not twice. A stream
    /// that outlived the grace period (the app was suspended meanwhile) is released.
    func becameActive(_ tuner: Tuner) {
        tuner.closePictureInPicture()
        cancel()
        if let backgroundedAt, ContinuousClock.now - backgroundedAt >= Timing.grace {
            tuner.suspend()
        }
        backgroundedAt = nil
    }

    func cancel() {
        release?.cancel()
        release = nil
    }
}
