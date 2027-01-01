import Foundation

/// When the guide shows the notice about RetroGuide Pro.
///
/// - First: the first time the guide opens.
/// - After that: a week after the last one, if there was watching since (``UsageEvent/WatchTime``).
/// - Once it was closed without opening the Pro page a few times: monthly.
public struct ProNoticePacing: Codable, Sendable, Hashable {
    /// Days between notices at first.
    public static let days = 7
    /// Days between notices once `dismissalsBeforeSlowing` were closed.
    public static let daysAfterSlowing = 30
    public static let dismissalsBeforeSlowing = 4
    private static let secondsPerDay: TimeInterval = 24 * ScheduleConstants.secondsPerHour

    private var lastShownAt: Date?
    private var hasWatchedSince = false
    private var dismissals = 0

    public init() {}

    public func isDue(now: Date = .now) -> Bool {
        guard let lastShownAt else { return true }
        let days = dismissals < Self.dismissalsBeforeSlowing ? Self.days : Self.daysAfterSlowing
        return hasWatchedSince && now.timeIntervalSince(lastShownAt) >= TimeInterval(days) * Self.secondsPerDay
    }

    public mutating func shown(now: Date = .now) {
        lastShownAt = now
        hasWatchedSince = false
    }

    /// Closed without opening the Pro page.
    public mutating func dismissed() {
        dismissals += 1
    }

    public mutating func recordWatching() {
        hasWatchedSince = true
    }
}
