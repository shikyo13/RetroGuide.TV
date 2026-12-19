import Foundation
import RetroGuideKit

/// Runs the CPU-heavy parts of lineup generation off the main actor.
struct LineupEngine: Sendable {
    let curated: [ChannelDefinition]

    init() {
        curated = (try? ChannelCatalog.curated()) ?? []
    }

    func makeIndexes(from snapshots: [LibrarySnapshot], quality: [String: VideoQuality],
                     automaticFilters: [String: [String: ChannelRule]]) async -> (full: LibraryIndex, automatic: LibraryIndex?) {
        await Task.detached(priority: .userInitiated) {
            let full = LibraryIndex(snapshots: snapshots, quality: quality)
            guard !automaticFilters.isEmpty else { return (full, nil) }
            let filtered = snapshots.map { $0.applyingAutomaticChannelFilters(automaticFilters[$0.serverID] ?? [:]) }
            // Filtering only removes items. Reuse the full index when every item matched.
            guard zip(snapshots, filtered).contains(where: { $0.items.count != $1.items.count }) else { return (full, nil) }
            return (full, LibraryIndex(snapshots: filtered, quality: quality))
        }.value
    }

    func makeLineup(index: LibraryIndex, automaticIndex: LibraryIndex?, customization: LineupCustomization, grid: ScheduleGrid, commercials: CommercialCatalog = .empty) async -> [Channel] {
        var options = LineupOptions.adapted(to: automaticIndex ?? index, grid: grid)
        options.commercials = commercials
        let builder = LineupBuilder(curated: curated, options: options)
        return await Task.detached(priority: .userInitiated) {
            let lineup = builder.build(index: index, customization: customization, automaticIndex: automaticIndex)
            // Channels sharing a simulcast limit are simulated together on
            // first use; do that here rather than when the guide first opens.
            // Hidden channels are never shown or tuned, so they're left cold.
            for channel in lineup where !channel.isHidden {
                _ = channel.timeline.program(at: .now)
            }
            return lineup
        }.value
    }

    func makeSearchIndex(channels: [Channel]) async -> ProgramSearchIndex {
        await Task.detached(priority: .utility) {
            ProgramSearchIndex(channels: channels)
        }.value
    }

    func preview(rule: ChannelRule, in index: LibraryIndex) -> [MediaItem] {
        LineupBuilder(curated: []).preview(rule: rule, in: index)
    }
}
