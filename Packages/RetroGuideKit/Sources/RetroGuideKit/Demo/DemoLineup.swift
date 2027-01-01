import Foundation

/// The demo's channels, scheduled like any other: the films play around the
/// clock and a channel is joined mid-program. They never enter the saved lineup.
public enum DemoLineup {
    /// Names the demo where items and channels carry the server they come from.
    static let serverID = "demo"

    private enum Kind: Int, CaseIterable {
        case movies = 1
        case cartoons
        case shortFilms

        var name: String {
            switch self {
            case .movies: String(localized: "Movies", bundle: .module)
            case .cartoons: String(localized: "Cartoons", bundle: .module, comment: "Demo channel name: animated films for the whole family.")
            case .shortFilms: String(localized: "Short Films", bundle: .module, comment: "Demo channel name.")
            }
        }

        var films: [DemoFilm] {
            switch self {
            case .movies: [.sintel, .tearsOfSteel, .spring]
            case .cartoons: [.bigBuckBunny, .glassHalf, .coffeeRun]
            case .shortFilms: [.elephantsDream, .glassHalf, .spring]
            }
        }

        var id: String { "\(DemoLineup.serverID)-\(rawValue)" }
    }

    /// The channel the demo opens on.
    public static let openingChannelID = Kind.cartoons.id

    public static func channels() -> [Channel] {
        Kind.allCases.map { kind in
            Channel(
                definition: ChannelDefinition(id: kind.id, number: kind.rawValue, name: kind.name, rule: ChannelRule(), ordering: .releaseOrder, source: .curated),
                items: kind.films.map { item(for: $0, on: kind) },
                isHidden: false,
                grid: .continuous
            )
        }
    }

    private static func item(for film: DemoFilm, on kind: Kind) -> MediaItem {
        MediaItem(
            serverID: serverID,
            itemKey: film.rawValue,
            libraryID: kind.id,
            kind: .movie,
            title: film.title,
            year: film.year,
            duration: film.duration,
            summary: film.summary,
            audience: film.audience,
            artwork: Artwork(backdrop: DemoMediaClient.backdropPath(for: film))
        )
    }
}
