import Foundation

/// Plex API paths, header names and tuning constants in one place.
public enum PlexAPI {
    public static let accountBaseURL = URL(string: "https://plex.tv")!
    public static let linkPageURL = URL(string: "https://plex.tv/link")!
    /// Plex's sign-in page, which approves a strong code without typing it.
    static let signInPageURL = URL(string: "https://app.plex.tv/auth")!
    /// The app's URL scheme, which the in-app sign-in sheet requires. Plex's
    /// page never returns to it (a `forwardUrl` to an app scheme makes Plex
    /// show its home page instead of signing in), so the app closes the sheet
    /// itself once the code is approved.
    public static let signInCallbackScheme = "retroguide"
    /// Guids from Plex's online agents; identical across servers.
    static let globalGuidPrefix = "plex://"

    enum Path {
        static let pins = "/api/v2/pins"
        static let resources = "/api/v2/resources"
        static let user = "/api/v2/user"
        static let identity = "/identity"
        static let sections = "/library/sections"
        static func sectionItems(_ section: String) -> String { "/library/sections/\(section)/all" }
        static func sectionFilter(_ section: String, _ field: String) -> String { "/library/sections/\(section)/\(field)" }
        static func sectionCollections(_ section: String) -> String { "/library/sections/\(section)/collections" }
        static func collectionChildren(_ key: String) -> String { "/library/collections/\(key)/children" }
        static let transcodeStart = "/video/:/transcode/universal/start.m3u8"
        static let playbackDecision = "/video/:/transcode/universal/decision"
        static let transcodeStop = "/video/:/transcode/universal/stop"
        static let photoTranscode = "/photo/:/transcode"
        static func metadata(_ key: String) -> String { "/library/metadata/\(key)" }
        static func part(_ id: Int) -> String { "/library/parts/\(id)" }
    }

    enum Header {
        static let token = "X-Plex-Token"
        static let product = "X-Plex-Product"
        static let version = "X-Plex-Version"
        static let clientIdentifier = "X-Plex-Client-Identifier"
        static let sessionIdentifier = "X-Plex-Session-Identifier"
        static let clientProfileExtra = "X-Plex-Client-Profile-Extra"
        static let clientProfileName = "X-Plex-Client-Profile-Name"
        static let platform = "X-Plex-Platform"
        static let platformVersion = "X-Plex-Platform-Version"
        static let device = "X-Plex-Device"
        static let deviceName = "X-Plex-Device-Name"
        static let containerStart = "X-Plex-Container-Start"
        static let containerSize = "X-Plex-Container-Size"
        static let accept = "Accept"
        static let json = "application/json"
    }

    /// Plex `type` numbers used in library queries.
    enum MetadataType: Int {
        case movie = 1
        case show = 2
        case episode = 4
    }

    /// Plex `streamType` values.
    enum StreamType {
        static let audio = 2
        static let subtitle = 3
    }

    /// Response trimming. Plex returns cast, crew, markers and more by default;
    /// indexing only needs a fraction of that, which matters over the internet.
    enum Trim {
        private static let excludeElements = "excludeElements"
        private static let excludeFields = "excludeFields"

        /// For full listings: keep genres, countries, images and media versions.
        static let listing = [
            URLQueryItem(name: excludeElements, value: "Role,Director,Writer,Producer,Similar,Label,Guid,UltraBlurColors,Marker,Chapter"),
            URLQueryItem(name: excludeFields, value: "file,tagline"),
        ]

        /// For show and movie listings: the listing, plus each title's agent
        /// ids (IMDb, TMDB, TVDB) for ``TitleClassification``.
        static let listingWithIDs = [
            URLQueryItem(name: "includeGuids", value: "1"),
            URLQueryItem(name: excludeElements, value: "Role,Director,Writer,Producer,Similar,Label,UltraBlurColors,Marker,Chapter"),
            URLQueryItem(name: excludeFields, value: "file,tagline"),
        ]

        /// For membership lookups, where only `ratingKey` is used.
        static let keysOnly = [
            URLQueryItem(name: excludeElements, value: "Media,Genre,Country,Collection,Role,Director,Writer,Producer,Similar,Label,Guid,Image,UltraBlurColors,Marker,Chapter"),
            URLQueryItem(name: excludeFields, value: "summary,tagline,thumb,art,theme,file"),
        ]
    }

    enum SectionType {
        static let movie = "movie"
        static let show = "show"
    }

    enum FilterField {
        static let genre = "genre"
        static let network = "network"
    }

    enum ImageType {
        static let clearLogo = "clearLogo"
    }

    enum StatusCode {
        static let notFound = 404
        static let tooManyRequests = 429
        static let serverErrors = 500..<600
    }

    public enum Defaults {
        /// Items requested per page when paging through a library.
        static let pageSize = 1_000
        /// Maximum simultaneous requests to one server while indexing.
        static let maxConcurrentRequests = 10
        static let requestTimeout: TimeInterval = 30
        /// Short timeout used when probing which server address is reachable.
        static let probeTimeout: TimeInterval = 4
        /// The longest that connecting waits for an answer: looking up a server's address for
        /// the first time can take most of ``probeTimeout`` on its own.
        static let patientProbeTimeout: TimeInterval = 10
        /// How long an answer that came after ``probeTimeout`` waits for a better address.
        static let lateAnswerGrace: TimeInterval = 1
        /// Pause before asking a failed address again, so one that refused at once gets a fresh chance.
        static let secondTryDelay: TimeInterval = 1
        /// Track selection is fetched while tuning, so it must never hold up playback for long.
        static let trackSelectionTimeout: TimeInterval = 2
        /// Saving a track choice happens in the background, so it can wait longer.
        static let trackSaveTimeout: TimeInterval = 10
        /// `subtitleStreamID` meaning "no subtitles".
        static let noSubtitleStreamID = "0"
        /// Name for a track Plex gives no title or language for.
        static let unknownTrackTitle = "Unknown"
        /// Asking the server for permission to play a file directly.
        static let playbackDecisionTimeout: TimeInterval = 5
        /// How often to poll plex.tv while waiting for the user to enter a link code.
        public static let pinPollInterval: Duration = .seconds(5)
        /// How long a link code lasts when plex.tv doesn't say.
        static let pinLifetime: Duration = .seconds(15 * 60)
        /// A new code is requested this long before the old one stops working.
        static let pinRenewalMargin: Duration = .seconds(60)
        static let accountRateLimitRetries = 3
        /// This many polls in a row without an answer mean plex.tv can't be reached; one or
        /// two are ordinary when the app was in the background.
        static let unansweredPollsBeforeUnreachable = 3
        static let millisecondsPerSecond: TimeInterval = 1_000
    }

    /// Parameters for the universal transcoder. The client profile extra asks
    /// the server to remux into HLS whenever the video/audio can be copied,
    /// and to transcode only what the Apple TV cannot decode.
    /// Playback decisions: the server authorizes a session to play a file directly.
    enum Subtitle {
        static let vobSubIndexCodec = "idx"
        static let vobSubIndexExtension = ".idx"
    }

    enum Decision {
        /// Plex's built-in profiles for Apple platforms describe Apple's own player
        /// (for example stereo only, or at most 1080p), which would reject files
        /// the bundled player handles. The generic profile has no such limits.
        static let genericProfile = "Generic"
        /// Tells the server this client plays any container and codec itself.
        static let directPlayAnythingProfile =
            "add-direct-play-profile(type=videoProfile&protocol=http&container=*&videoCodec=*&audioCodec=*&subtitleCodec=*)"
        static let protocolHTTP = "http"
        /// `generalDecisionCode` when the file can be played as is.
        static let directPlayOK = 1000
    }

    enum Transcode {
        static let protocolHLS = "hls"
        static let maxVideoBitrateKbps = 40_000
        static let videoResolution = "3840x2160"
        static let profileExtra = [
            "add-transcode-target(type=videoProfile&context=streaming&protocol=hls&container=mpegts&videoCodec=h264,hevc&audioCodec=aac,ac3,eac3)",
            "add-limitation(scope=videoAudioCodec&scopeName=*&type=upperBound&name=audio.channels&value=6)",
        ].joined(separator: "+")
    }
}
