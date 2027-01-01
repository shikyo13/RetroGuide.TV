import RetroGuideKit
import SwiftUI

/// A picture of the guide, made of real schedule cells.
struct SampleGuideView: View {
    private enum Layout {
        static let compactSlots = 2
        static let channels = SampleGuide.channels(movies: String(localized: "Movies"), shows: String(localized: "TV Shows"))
        static let height = GuideLayout.rulerHeight + CGFloat(channels.count) * (GuideLayout.rowHeight + GuideLayout.rowSpacing)
    }

    @Environment(\.theme) private var theme
    @Environment(\.guideChannelColumnWidth) private var column
    @Environment(\.isNarrowLayout) private var narrow

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = context.date
            let interval = DateInterval(start: GuideLayout.slotStart(containing: now),
                                        duration: GuideLayout.Time.slot * Double(narrow ? Layout.compactSlots : GuideLayout.Time.visibleSlots))
            let selected = Layout.channels.first?.timeline.program(at: now)
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                if let selected { details(selected, now: now) }
                GeometryReader { proxy in
                    let scale = GuideTimeScale(window: interval, width: max(.zero, proxy.size.width - column - GuideLayout.cellSpacing))
                    VStack(spacing: GuideLayout.rowSpacing) {
                        GuideTimeRuler(scale: scale)
                        ForEach(Layout.channels, id: \.id) { channel in
                            row(channel, now: now, scale: scale, selected: selected)
                        }
                    }
                    .overlay(alignment: .topLeading) { NowLine(scale: scale, now: now) }
                }
                .frame(height: Layout.height)
            }
        }
    }

    private func details(_ program: ScheduledProgram, now: Date) -> some View {
        let channel = Layout.channels.first { $0.id == program.channelID }
        return HStack(spacing: DesignTokens.Spacing.md) {
            if let channel { ChannelBadge(number: channel.number, callSign: channel.callSign) }
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xxs) {
                Text(program.item.headline)
                    .font(Typography.headline)
                    .foregroundStyle(theme.textPrimary)
                Text(ScheduleFormatting.range(program))
                    .font(Typography.clock)
                    .foregroundStyle(theme.textSecondary)
            }
            Spacer(minLength: .zero)
            Text(program.contains(now) ? String(localized: "Now") : String(localized: "Later"))
                .font(Typography.caption)
                .foregroundStyle(theme.accent)
        }
        .panel(padding: DesignTokens.Spacing.md)
    }

    private func row(_ channel: Channel, now: Date, scale: GuideTimeScale, selected: ScheduledProgram?) -> some View {
        HStack(spacing: GuideLayout.cellSpacing) {
            VStack(alignment: .leading, spacing: .zero) {
                Text(String(channel.number))
                    .font(Typography.channelNumber)
                    .foregroundStyle(theme.accent)
                Text(channel.name)
                    .font(Typography.micro)
                    .foregroundStyle(theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(Typography.minimumScaleFactor)
            }
            .frame(width: column, height: GuideLayout.rowHeight, alignment: .leading)
            ForEach(channel.timeline.programs(overlapping: scale.window)) { program in
                GuideProgramCell(program: program, scale: scale, now: now, isFocused: selected?.id == program.id)
            }
        }
    }
}
