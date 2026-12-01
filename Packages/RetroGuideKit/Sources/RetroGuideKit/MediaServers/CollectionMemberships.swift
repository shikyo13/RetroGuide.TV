import Foundation

/// Which collections each item (by server key) belongs to, split by size: a
/// collection with fewer members than an automatic channel needs is "small"
/// (see ``MediaItem/smallCollections``).
struct CollectionMemberships: Sendable {
    private(set) var large: [String: [String]] = [:]
    private(set) var small: [String: [String]] = [:]

    /// Records `members` (server keys) as belonging to the collection `name`,
    /// which has `size` members on the server.
    mutating func add(_ name: String, size: Int, members: [String]) {
        guard !name.isEmpty else { return }
        for key in members {
            if size >= LineupOptions.Defaults.collectionMinimumItems {
                if !(large[key]?.contains(name) ?? false) { large[key, default: []].append(name) }
            } else if !(small[key]?.contains(name) ?? false) {
                small[key, default: []].append(name)
            }
        }
    }

    /// `item` with the small collections of `keys` (its own key, and its
    /// show's for an episode).
    func applyingSmall(to item: MediaItem?, keys: [String]) -> MediaItem? {
        let names = keys.flatMap { small[$0] ?? [] }
        guard let item, !names.isEmpty else { return item }
        return item.inSmallCollections(names)
    }
}
