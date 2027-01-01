import Foundation

/// Streams the demo's films and artwork from the RetroGuide.TV website. No
/// sign-in, and nothing about the viewer is sent.
public struct DemoMediaClient: MediaServerClient {
    private enum Host {
        /// The version in the path changes with the files, which are cached for good.
        static let baseURL = URL(string: "https://demo.retroguide.tv/v1/")!
        static let videoExtension = "mp4"
        static let backdropName = "backdrop.jpg"
    }

    public let serverID = DemoLineup.serverID

    public init() {}

    static func backdropPath(for film: DemoFilm) -> String {
        "\(film.rawValue)/\(Host.backdropName)"
    }

    public func streamRequest(
        for item: MediaItem,
        startingAt position: TimeInterval,
        capabilities: PlaybackCapabilities
    ) async throws -> StreamRequest {
        guard let film = DemoFilm(rawValue: item.itemKey) else { throw StreamError.noPlayableVersion }
        return StreamRequest(
            url: Host.baseURL.appending(path: film.rawValue).appendingPathExtension(Host.videoExtension),
            startPosition: position,
            startsAtPosition: false,
            sessionID: UUID().uuidString,
            method: .directPlay
        )
    }

    public func imageURL(for reference: String, size: ImageSize) -> URL? {
        Host.baseURL.appending(path: reference)
    }

    // MARK: - Nothing to load, choose or release

    public func isReachable() async -> Bool { true }

    public func fetchLibraries() async throws -> [MediaLibrary] { [] }

    public func fetchItems(
        in libraries: [MediaLibrary],
        progress: @escaping @Sendable (LibraryLoadProgress) -> Void
    ) async throws -> [MediaItem] { [] }

    public func tracks(for item: MediaItem, version: Int?, preferences: LanguagePreferences?) async -> ItemTracks? { nil }

    public var savesTrackChoices: Bool { false }

    public func saveTracks(
        for item: MediaItem,
        preferences: LanguagePreferences?,
        choose: @Sendable (_ tracks: ItemTracks, _ automatic: TrackSelection) -> TrackSelection
    ) async -> Bool { false }

    public func endStream(sessionID: String) async {}
}
