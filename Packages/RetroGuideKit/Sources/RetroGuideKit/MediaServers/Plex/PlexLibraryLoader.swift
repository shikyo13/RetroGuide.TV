import Foundation

/// Downloads a complete, tag-accurate index of Plex movie and show libraries.
struct PlexLibraryLoader: Sendable {
    let context: PlexRequestContext

    func load(
        _ libraries: [MediaLibrary],
        limit: Int? = nil,
        progress: @escaping @Sendable (LibraryLoadProgress) -> Void
    ) async throws -> [MediaItem] {
        guard limit != .zero else { return [] }
        if let limit { return try await loadBounded(libraries, limit: limit, progress: progress) }
        let schedulable = libraries.filter(\.isSchedulable)
        var items: [MediaItem] = []
        for (position, library) in schedulable.enumerated() {
            let remaining = limit.map { max($0 - items.count, .zero) }
            if remaining == .zero { break }
            let base = Double(position) / Double(schedulable.count)
            let share = 1 / Double(schedulable.count)
            let report: @Sendable (Double, String) -> Void = { fraction, message in
                progress(LibraryLoadProgress(fraction: base + share * fraction, message: message))
            }
            switch library.kind {
            case .movies: items += try await loadMovies(library, limit: remaining, report: report)
            case .shows: items += try await loadShows(library, limit: remaining, report: report)
            case .unsupported: continue
            }
        }
        progress(LibraryLoadProgress(fraction: 1, message: String(localized: "Finishing up…", bundle: .module)))
        return items
    }

    // MARK: - Movies

    private enum MovieStage {
        static let tags = 0.1
        static let movies = 0.5
    }

    private func loadMovies(
        _ library: MediaLibrary,
        limit: Int?,
        report: @Sendable (Double, String) -> Void
    ) async throws -> [MediaItem] {
        report(.zero, String(localized: "Reading \(library.title)…", bundle: .module, comment: "Library loading progress; %@ is a library name."))
        var memberships = PlexTagMemberships()
        memberships.genres = try await membership(library, field: PlexAPI.FilterField.genre, type: .movie)
        memberships.collections = try await collectionMembership(library)
        report(MovieStage.tags, String(localized: "Reading \(library.title) movies…", bundle: .module, comment: "Library loading progress; %@ is a library name."))
        let movies = try await context.allMetadata(path: PlexAPI.Path.sectionItems(library.key), query: typeQuery(.movie) + PlexAPI.Trim.listingWithIDs, limit: limit)
        report(MovieStage.movies, String(localized: "Indexed \(movies.count) movies", bundle: .module))
        return movies.compactMap { PlexItemMapper.movie($0, library: library, memberships: memberships) }
    }

    // MARK: - Shows

    private enum ShowStage {
        static let shows = 0.1
        static let tags = 0.3
    }

    private func loadShows(
        _ library: MediaLibrary,
        limit: Int?,
        report: @Sendable (Double, String) -> Void
    ) async throws -> [MediaItem] {
        report(.zero, String(localized: "Reading \(library.title)…", bundle: .module, comment: "Library loading progress; %@ is a library name."))
        let path = PlexAPI.Path.sectionItems(library.key)
        let shows = try await context.allMetadata(path: path, query: typeQuery(.show) + PlexAPI.Trim.listingWithIDs)
        let showsByKey = Dictionary(shows.map { ($0.ratingKey, $0) }, uniquingKeysWith: { first, _ in first })
        report(ShowStage.shows, String(localized: "Reading genres and networks in \(library.title)…", bundle: .module, comment: "Library loading progress; %@ is a library name."))

        var memberships = PlexTagMemberships()
        memberships.genres = try await membership(library, field: PlexAPI.FilterField.genre, type: .show)
        memberships.networks = try await membership(library, field: PlexAPI.FilterField.network, type: .show)
        memberships.collections = try await collectionMembership(library)
        report(ShowStage.tags, String(localized: "Reading episodes in \(library.title)…", bundle: .module, comment: "Library loading progress; %@ is a library name."))

        let episodes = try await context.allMetadata(path: path, query: typeQuery(.episode) + PlexAPI.Trim.listing, limit: limit)
        report(1, String(localized: "Indexed \(episodes.count) episodes from \(shows.count) shows", bundle: .module))
        return episodes.compactMap { episode in
            PlexItemMapper.episode(
                episode,
                show: episode.grandparentRatingKey.flatMap { showsByKey[$0] },
                library: library,
                memberships: memberships
            )
        }
    }

    // MARK: - Tag membership

    /// Maps `ratingKey → [tag]` for a filter field by querying each tag's filtered listing.
    private func membership(
        _ library: MediaLibrary,
        field: String,
        type: PlexAPI.MetadataType
    ) async throws -> [String: [String]] {
        let tags: [PlexDirectory]
        do {
            tags = try await context.directories(path: PlexAPI.Path.sectionFilter(library.key, field))
        } catch HTTPError.status {
            return [:] // Older servers don't support every filter field.
        }
        let path = PlexAPI.Path.sectionItems(library.key)
        let pairs = try await tags.concurrentMap(limit: PlexAPI.Defaults.maxConcurrentRequests) { tag in
            let query = typeQuery(type) + [URLQueryItem(name: field, value: tag.key)] + PlexAPI.Trim.keysOnly
            let members = try await context.allMetadata(path: path, query: query)
            return (tag.title, members.map(\.ratingKey))
        }
        return invert(pairs)
    }

    /// Every collection with members, small ones included so the viewer can
    /// make a custom channel from them (see ``CollectionMemberships``).
    private func collectionMembership(_ library: MediaLibrary) async throws -> CollectionMemberships {
        let collections = try await context.allMetadata(path: PlexAPI.Path.sectionCollections(library.key))
            .filter { ($0.childCount ?? .zero) > .zero }
        let found = try await collections.concurrentMap(limit: PlexAPI.Defaults.maxConcurrentRequests) { collection in
            let children = try await context.allMetadata(
                path: PlexAPI.Path.collectionChildren(collection.ratingKey),
                query: PlexAPI.Trim.keysOnly
            )
            return (collection.title, collection.childCount ?? children.count, children.map(\.ratingKey))
        }
        var memberships = CollectionMemberships()
        for (name, size, members) in found { memberships.add(name, size: size, members: members) }
        return memberships
    }

    private func invert(_ pairs: [(String, [String])]) -> [String: [String]] {
        var result: [String: [String]] = [:]
        for (tag, keys) in pairs {
            for key in keys {
                result[key, default: []].append(tag)
            }
        }
        return result
    }

    private func typeQuery(_ type: PlexAPI.MetadataType) -> [URLQueryItem] {
        [URLQueryItem(name: "type", value: String(type.rawValue))]
    }
}
