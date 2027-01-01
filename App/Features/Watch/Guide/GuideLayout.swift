import Foundation
import RetroGuideKit
import SwiftUI

/// Dimensions and time scale of the program guide.
enum GuideLayout {
    static let channelColumnWidth = PlatformMetric.value(tv: CGFloat(300), touch: 176)
    /// iPhone in portrait: the channel column shows the number and a short name.
    static let narrowChannelColumnWidth: CGFloat = 96
    static let rowHeight = PlatformMetric.value(tv: CGFloat(78), touch: 50)
    static let rowSpacing = PlatformMetric.value(tv: CGFloat(6), touch: 4)
    static let cellSpacing = PlatformMetric.value(tv: CGFloat(4), touch: 2)
    static let visibleRows = 6
    static let rulerHeight = PlatformMetric.value(tv: CGFloat(44), touch: 30)
    /// Room a ruler time label needs.
    static let rulerLabelWidth = PlatformMetric.value(tv: CGFloat(130), touch: 76)
    static let previewHeight = PlatformMetric.value(tv: CGFloat(340), touch: 190)
    /// Preview height on phones, where vertical space belongs to the channel grid.
    static let compactPreviewHeight: CGFloat = 110
    /// Preview height on phones in landscape, the shortest layout.
    static let shortPreviewHeight: CGFloat = 90
    static let previewAspectRatio: CGFloat = 16 / 9
    static let audienceStripeWidth = PlatformMetric.value(tv: CGFloat(5), touch: 3)
    static let nowLineWidth = PlatformMetric.value(tv: CGFloat(3), touch: 2)
    /// Cells narrower than this show only an ellipsis-free marker.
    static let minimumTitleWidth = PlatformMetric.value(tv: CGFloat(70), touch: 64)
    /// Cells wider than this also show the episode line.
    static let minimumSubtitleWidth = PlatformMetric.value(tv: CGFloat(220), touch: 120)

    /// Height of `rows` channel rows, without the ruler.
    static func rowsHeight(_ rows: Int) -> CGFloat {
        CGFloat(rows) * rowHeight + CGFloat(max(rows - 1, .zero)) * rowSpacing
    }

    /// Height of the ruler and `rows` channel rows.
    static func gridHeight(rows: Int) -> CGFloat {
        rulerHeight + rowSpacing + rowsHeight(rows)
    }

    enum Time {
        /// One column of the guide (the ruler ticks).
        static let slot: TimeInterval = 30 * ScheduleConstants.secondsPerMinute
        /// How many slots are visible across the grid.
        static let visibleSlots = 3
        /// Fewer slots on narrow screens (iPhone in portrait) so titles stay readable.
        static let compactVisibleSlots = 1
        /// Center the live portrait window so programs near a half-hour boundary stay readable.
        static let compactHistory: TimeInterval = slot / 2
        /// How far into the future the guide can be browsed.
        static let lookahead: TimeInterval = 24 * ScheduleConstants.secondsPerHour
        /// When paging right, keep at least this much of the focused program visible.
        static let minimumVisible: TimeInterval = 15 * ScheduleConstants.secondsPerMinute
        /// Nudges focus anchors inside a program rather than on its boundary.
        static let epsilon: TimeInterval = 1
        /// How often an open guide moves along with the clock.
        static let followInterval: Duration = .seconds(ScheduleConstants.secondsPerMinute)
    }

    /// Floors `date` to the start of its guide slot (e.g. 8:47 → 8:30).
    static func slotStart(containing date: Date) -> Date {
        let seconds = date.timeIntervalSinceReferenceDate
        return Date(timeIntervalSinceReferenceDate: (seconds / Time.slot).rounded(.down) * Time.slot)
    }
}

extension EnvironmentValues {
    /// Width of the guide's channel column for the current screen.
    var guideChannelColumnWidth: CGFloat {
        isNarrowLayout ? GuideLayout.narrowChannelColumnWidth : GuideLayout.channelColumnWidth
    }
}
