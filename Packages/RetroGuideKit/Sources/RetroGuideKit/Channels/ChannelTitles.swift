import Foundation

/// One row per series or movie, including titles no longer in the schedule.
public struct ChannelTitle: Identifiable, Sendable, Equatable {
    public let id: String
    public let name: String?
    public let year: Int?

    public static func rows(items: [MediaItem], removed: Set<String>, catalog: LibraryIndex) -> [Self] {
        var rows: [String: Self] = [:]
        func add(_ item: MediaItem) {
            let id = item.showID
            guard rows[id] == nil else { return }
            rows[id] = Self(id: id, name: item.headline, year: item.series == nil ? item.year : nil)
        }
        for item in items { add(item) }
        var missing = removed.subtracting(rows.keys)
        if !missing.isEmpty {
            for item in catalog.items where missing.remove(item.showID) != nil {
                add(item)
                if missing.isEmpty { break }
            }
            for id in missing { rows[id] = Self(id: id, name: nil, year: nil) }
        }
        return rows.values.sorted {
            let order = ($0.name ?? "").localizedStandardCompare($1.name ?? "")
            if order != .orderedSame { return order == .orderedAscending }
            return $0.id < $1.id
        }
    }

    public func matches(_ query: String) -> Bool {
        query.isEmpty || name?.localizedStandardContains(query) == true
    }
}

extension LineupCustomization {
    /// Decades can join or split as the library changes. A title belongs to
    /// one decade, even for a series with episodes spanning several decades.
    private func removalKeys(for channel: ChannelDefinition) -> Set<String> {
        guard channel.source == .decade, !removedTitles.isEmpty else { return [channel.id] }
        let members = DecadeChannelMerger.components(of: channel.id)
        return Set(removedTitles.keys.filter { !members.isDisjoint(with: DecadeChannelMerger.components(of: $0)) })
    }

    public func removals(for channel: ChannelDefinition) -> Set<String> {
        if channel.source != .decade { return removedTitles[channel.id] ?? [] }
        return removalKeys(for: channel).reduce(into: Set<String>()) { result, key in
            result.formUnion(removedTitles[key] ?? [])
        }
    }

    public mutating func restore(_ id: String, on channel: ChannelDefinition) {
        for key in removalKeys(for: channel) where removedTitles[key]?.contains(id) == true {
            removedTitles[key]?.remove(id)
            if removedTitles[key]?.isEmpty == true { removedTitles[key] = nil }
        }
    }
}

/// An empty stored selection means all current and future libraries.
public enum LibrarySelectionUpdate: Equatable, Sendable {
    case unchanged
    case save(Set<String>)
    case conflict

    public static func resolve(opened: Set<String>, selected: Set<String>,
                               available: Set<String>, current: Set<String>) -> Self {
        let displayed = opened.isEmpty ? available : opened
        if selected == displayed || selected == current { return .unchanged }
        guard current == opened else { return .conflict }
        return .save(selected)
    }
}
