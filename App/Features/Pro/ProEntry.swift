import RetroGuideKit
import SwiftUI

extension UsageEvent.ProEntry {
    /// Lead with the feature the viewer tried to use. Settings shows the full list.
    var featuredBenefit: ProBenefit? {
        switch self {
        case .favorites, .guide, .topShelf: .favorites
        case .reminders: .reminders
        case .widgets: .widgets
        case .setup, .servers: .servers
        case .channels: .customChannels
        case .theme: .themes
        case .schedule: .scheduling
        case .settings, .notice, .other: nil
        }
    }
}

/// Where the Pro page was opened from, for ``UsageEvent/Name/proViewed``.
private struct ProEntryKey: EnvironmentKey {
    static let defaultValue = UsageEvent.ProEntry.other
}

extension EnvironmentValues {
    var proEntry: UsageEvent.ProEntry {
        get { self[ProEntryKey.self] }
        set { self[ProEntryKey.self] = newValue }
    }
}

extension View {
    /// Says where a Pro page (or a locked row leading to one) is opened from.
    func proEntry(_ entry: UsageEvent.ProEntry) -> some View {
        environment(\.proEntry, entry)
    }
}
