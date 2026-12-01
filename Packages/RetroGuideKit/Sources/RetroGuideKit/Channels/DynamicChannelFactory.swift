import Foundation

/// Builds channels that depend on what is in the library: one per library,
/// network and collection, plus marathons for long-running shows.
enum DynamicChannelFactory {
    static func definitions(for facets: LibraryFacets, options: LineupOptions) -> [ChannelDefinition] {
        libraryChannels(facets.libraries)
            + networkChannels(facets.networks, options: options)
            + collectionChannels(facets.largeCollections, options: options)
            + marathonChannels(facets.series, options: options)
    }

    private static func libraryChannels(_ values: [FacetValue]) -> [ChannelDefinition] {
        numbered(values, in: ChannelNumbering.libraries) { value, number in
            ChannelDefinition(
                id: "library.\(value.id)",
                number: number,
                name: value.name,
                rule: ChannelRule(libraryIDs: [value.id]),
                ordering: .blockShuffle,
                source: .library
            )
        }
    }

    private static func networkChannels(_ values: [FacetValue], options: LineupOptions) -> [ChannelDefinition] {
        let eligible = values.filter {
            $0.runtime >= options.minimumChannelRuntime && $0.seriesCount >= options.networkMinimumShows
        }
        return numbered(eligible, in: ChannelNumbering.networks) { value, number in
            ChannelDefinition(
                id: "network.\(TextNormalizer.key(value.id))",
                number: number,
                name: value.name,
                rule: ChannelRule(networks: [value.name]),
                ordering: .blockShuffle,
                source: .network
            )
        }
    }

    private static func collectionChannels(_ values: [FacetValue], options: LineupOptions) -> [ChannelDefinition] {
        let eligible = values.filter { $0.itemCount >= options.collectionMinimumItems }
        return numbered(eligible, in: ChannelNumbering.collections) { value, number in
            ChannelDefinition(
                id: "collection.\(TextNormalizer.key(value.id))",
                number: number,
                name: value.name,
                rule: ChannelRule(collections: [value.name]),
                ordering: .shuffle,
                source: .collection
            )
        }
    }

    private static func marathonChannels(_ values: [FacetValue], options: LineupOptions) -> [ChannelDefinition] {
        // Candidates only: the lineup checks seasons and how many fit.
        let eligible = values
            .sorted { ($0.name.lowercased(), $0.id) < ($1.name.lowercased(), $1.id) }
        return numbered(Array(eligible), in: ChannelNumbering.marathons) { value, number in
            ChannelDefinition(
                id: "series.\(value.id)",
                number: number,
                name: String(localized: "\(value.name) 24/7", bundle: .module, comment: "Name of a channel that airs one show around the clock; %@ is the show's title."),
                callSign: CallSign.make(from: value.name),
                rule: ChannelRule(seriesIDs: [value.id]),
                ordering: .marathon,
                source: .series
            )
        }
    }

    /// Numbers consecutively from the start of `range`. The numbers only order
    /// channels within the lineup (which renumbers them), so none are dropped
    /// when there are more values than the range holds.
    private static func numbered(
        _ values: [FacetValue],
        in range: Range<Int>,
        make: (FacetValue, Int) -> ChannelDefinition
    ) -> [ChannelDefinition] {
        values.enumerated().map { make($1, range.lowerBound + $0) }
    }
}
