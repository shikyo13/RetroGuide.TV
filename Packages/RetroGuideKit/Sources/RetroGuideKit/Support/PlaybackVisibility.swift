/// Whether anyone can see the app, and what that allows its stream to do.
///
/// Out of sight a stream may neither start nor carry on. The system can wake
/// the app at any time, even after it was force closed: headphones that are
/// put in, a call that ends or a car send Play to whatever played last.
public struct PlaybackVisibility: Equatable, Sendable {
    public var isInBackground: Bool
    public var isPictureInPictureActive: Bool

    public init(isInBackground: Bool, isPictureInPictureActive: Bool) {
        self.isInBackground = isInBackground
        self.isPictureInPictureActive = isPictureInPictureActive
    }

    /// Whether a stream may start or carry on right now.
    public var allowsPlayback: Bool { !isInBackground || isPictureInPictureActive }

    /// What becomes of the stream when the app goes out of sight.
    public enum Departure: Equatable, Sendable {
        /// Picture in Picture shows it.
        case continues
        /// Paused for a short time, to carry on where it was.
        case holds
        /// Let go at once. Coming back rejoins the channel.
        case releases
    }

    /// - Parameter isLive: a program is playing, not one that is still loading or a
    ///   scheduled break, which would go on by itself.
    public func departure(isLive: Bool) -> Departure {
        if allowsPlayback { return .continues }
        return isLive ? .holds : .releases
    }
}
