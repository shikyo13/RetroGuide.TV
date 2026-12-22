import Foundation

/// A code the user enters at plex.tv/link to authorize this device.
public struct PlexLinkCode: Sendable, Hashable {
    public let id: Int
    public let code: String
    /// The page where the user types `code` (also encoded as the QR code).
    public let linkURL: URL
    /// How long plex.tv accepts the code, counted from when it was requested.
    let lifetime: Duration

    init(pin: PlexPin, linkURL: URL) {
        id = pin.id
        code = pin.code
        self.linkURL = linkURL
        lifetime = pin.expiresIn.map { .seconds($0) } ?? PlexAPI.Defaults.pinLifetime
    }
}

/// Where a link code stands while the app waits for the viewer.
enum PlexLinkApproval: Sendable, Equatable {
    case waiting
    case approved(token: String)
    /// plex.tv no longer knows the code, so it can't be approved any more.
    case expired
}

/// A Plex Media Server the signed-in account can access.
public struct PlexServerCandidate: Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
    public let isOwned: Bool
    public let accessToken: String
    let connections: [PlexConnectionCandidate]
    /// plex.tv's view of whether this device is on the server's network
    /// (same public address); `nil` when unknown.
    var isOnSameNetwork: Bool? = nil

    /// Whether plex.tv lists an address on the server's own network, which
    /// needs local network access to reach.
    public var hasHomeAddress: Bool {
        connections.contains(where: \.isLocal)
    }
}

struct PlexConnectionCandidate: Sendable, Hashable {
    let url: URL
    let isLocal: Bool
    let isRelay: Bool

    /// How many values ``preferenceRank`` can have.
    static let preferenceRanks = 3

    /// Lower is better: local first, then direct remote, then Plex relay.
    var preferenceRank: Int {
        if isLocal { return 0 }
        return isRelay ? 2 : 1
    }
}

/// Keeps inaccessible resources separate from accounts without a media server.
public struct PlexServerListing: Sendable {
    public enum Issue: Sendable, Hashable {
        case accountEmpty
        case missingAccess
        case missingAddress
    }

    public let servers: [PlexServerCandidate]
    public let issues: Set<Issue>
}

/// Talks to plex.tv: device linking and server discovery.
public struct PlexAccountService: Sendable {
    private let identity: PlexClientIdentity
    private let http: HTTPClient
    private let builder: RequestBuilder

    public init(identity: PlexClientIdentity, http: HTTPClient = HTTPClient()) {
        self.identity = identity
        self.http = http
        self.builder = RequestBuilder(
            baseURL: PlexAPI.accountBaseURL,
            headers: identity.headers,
            timeout: PlexAPI.Defaults.requestTimeout
        )
    }

    /// Requests a new four-character link code for `plex.tv/link`.
    public func createLinkCode() async throws -> PlexLinkCode {
        let request = try builder.request(
            path: PlexAPI.Path.pins,
            method: "POST",
            query: [URLQueryItem(name: "strong", value: "false")]
        )
        let pin = try await http.decode(PlexPin.self, for: request, rateLimitRetries: PlexAPI.Defaults.accountRateLimitRetries)
        return PlexLinkCode(pin: pin, linkURL: PlexAPI.linkPageURL)
    }

    /// Requests a code for Plex's sign-in page, for signing in on this device:
    /// `linkURL` opens the page with the code filled in, so nothing is typed.
    public func createSignIn() async throws -> PlexLinkCode {
        let request = try builder.request(
            path: PlexAPI.Path.pins,
            method: "POST",
            query: [URLQueryItem(name: "strong", value: "true")]
        )
        let pin = try await http.decode(PlexPin.self, for: request, rateLimitRetries: PlexAPI.Defaults.accountRateLimitRetries)
        return PlexLinkCode(pin: pin, linkURL: Self.signInPage(code: pin.code, identity: identity))
    }

    /// `https://app.plex.tv/auth#?clientID=…&code=…`: Plex reads its
    /// parameters from the fragment.
    static func signInPage(code: String, identity: PlexClientIdentity) -> URL {
        var parameters = URLComponents()
        parameters.queryItems = [
            URLQueryItem(name: "clientID", value: identity.clientIdentifier),
            URLQueryItem(name: "code", value: code),
            URLQueryItem(name: "context[device][product]", value: identity.product),
        ]
        var page = URLComponents(url: PlexAPI.signInPageURL, resolvingAgainstBaseURL: false)
        page?.percentEncodedFragment = "?" + (parameters.percentEncodedQuery ?? "")
            .replacingOccurrences(of: "[", with: "%5B")
            .replacingOccurrences(of: "]", with: "%5D")
        return page?.url ?? PlexAPI.linkPageURL
    }

    /// Waits for the viewer to approve `code`: the account token, or `nil` once
    /// the code is no longer good and a new one is needed.
    ///
    /// A request that gets no usable answer doesn't end the wait. The app is
    /// often in the background here, while the viewer approves the code in a
    /// browser, and the system drops its connections. `onReachable` hears when
    /// plex.tv stops answering for a while, and when it's back.
    public func waitForApproval(
        of code: PlexLinkCode,
        pollInterval: Duration = PlexAPI.Defaults.pinPollInterval,
        onReachable: @Sendable (Bool) async -> Void = { _ in }
    ) async throws -> String? {
        let renewal = ContinuousClock.now + code.lifetime - PlexAPI.Defaults.pinRenewalMargin
        var unanswered = 0
        // Asks at least once, so a code approved while the app was suspended still counts.
        repeat {
            try await Task.sleep(for: pollInterval)
            do {
                let answer = try await approval(of: code)
                if unanswered >= PlexAPI.Defaults.unansweredPollsBeforeUnreachable { await onReachable(true) }
                unanswered = 0
                switch answer {
                case .waiting: continue
                case let .approved(token): return token
                case .expired: return nil
                }
            } catch where Self.isTemporary(error) {
                unanswered += 1
                if unanswered == PlexAPI.Defaults.unansweredPollsBeforeUnreachable { await onReachable(false) }
            }
        } while ContinuousClock.now < renewal
        return nil
    }

    /// Whether asking plex.tv again may work: no answer, an answer from
    /// something in between (a Wi-Fi sign-in page), or trouble on its side.
    /// Not when it says it was asked too often: short limits were already waited out.
    public static func isTemporary(_ error: any Error) -> Bool {
        switch error {
        case let error as URLError: error.code != .cancelled
        case let error as HTTPError:
            switch error {
            case .invalidResponse, .decoding: true
            case let .status(code): PlexAPI.StatusCode.serverErrors.contains(code)
            case .secureConnectionRequired, .invalidURL, .unauthorized: false
            }
        default: false
        }
    }

    /// Asks plex.tv once whether the viewer has approved `code`.
    func approval(of code: PlexLinkCode) async throws -> PlexLinkApproval {
        let request = try builder.request(path: "\(PlexAPI.Path.pins)/\(code.id)")
        do {
            let pin = try await http.decode(PlexPin.self, for: request, rateLimitRetries: PlexAPI.Defaults.accountRateLimitRetries)
            guard let token = pin.authToken, !token.isEmpty else { return .waiting }
            return .approved(token: token)
        } catch HTTPError.status(PlexAPI.StatusCode.notFound) {
            return .expired
        }
    }

    /// The Plex display name stays on the device. Never use the email as a fallback.
    public func displayName(accountToken: String) async throws -> String? {
        struct Identity: Decodable {
            let username: String?
            let title: String?
        }
        let request = try builder.request(path: PlexAPI.Path.user, extraHeaders: [PlexAPI.Header.token: accountToken])
        let user = try await http.decode(Identity.self, for: request)
        return [user.username, user.title].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty && !$0.contains("@") }
    }

    /// Lists servers the account can reach, owned servers first.
    public func servers(accountToken: String) async throws -> [PlexServerCandidate] {
        try await listing(accountToken: accountToken).servers
    }

    public func listing(accountToken: String) async throws -> PlexServerListing {
        let request = try builder.request(
            path: PlexAPI.Path.resources,
            query: [
                URLQueryItem(name: "includeHttps", value: "1"),
                URLQueryItem(name: "includeRelay", value: "1"),
            ],
            extraHeaders: [PlexAPI.Header.token: accountToken]
        )
        let resources = try await http.decode([PlexResource].self, for: request, rateLimitRetries: PlexAPI.Defaults.accountRateLimitRetries)
        return Self.listing(from: resources)
    }

    static func listing(from resources: [PlexResource]) -> PlexServerListing {
        let media = resources.filter { resource in
            resource.provides.split(separator: ",").contains { $0.trimmingCharacters(in: .whitespaces) == "server" }
        }
        var issues: Set<PlexServerListing.Issue> = media.isEmpty ? [.accountEmpty] : []
        let servers = media.compactMap { candidate(from: $0, issues: &issues) }
            .sorted { ($0.isOwned ? 0 : 1, $0.name) < ($1.isOwned ? 0 : 1, $1.name) }
        return PlexServerListing(servers: servers, issues: issues)
    }

    /// The account's audio and subtitle language settings.
    public func languagePreferences(accountToken: String) async throws -> LanguagePreferences {
        let request = try builder.request(path: PlexAPI.Path.user, extraHeaders: [PlexAPI.Header.token: accountToken])
        let profile = try await http.decode(PlexUser.self, for: request, rateLimitRetries: PlexAPI.Defaults.accountRateLimitRetries).profile
        return LanguagePreferences(
            audioLanguage: profile?.defaultAudioLanguage,
            subtitleLanguage: profile?.defaultSubtitleLanguage,
            subtitleMode: Self.subtitleMode(profile?.autoSelectSubtitle)
        )
    }

    private enum AutoSelectSubtitle {
        static let foreignAudio = 1
        static let always = 2
    }

    private static func subtitleMode(_ value: Int?) -> SubtitleMode {
        switch value {
        case AutoSelectSubtitle.foreignAudio: .foreignAudio
        case AutoSelectSubtitle.always: .always
        default: .manual
        }
    }

    private static func candidate(from resource: PlexResource, issues: inout Set<PlexServerListing.Issue>) -> PlexServerCandidate? {
        let token = resource.accessToken?.trimmingCharacters(in: .whitespacesAndNewlines)
        let connections = (resource.connections ?? []).compactMap { connection -> PlexConnectionCandidate? in
            guard let url = URL(string: connection.uri), let host = url.host(), !host.isEmpty,
                  url.scheme?.lowercased() == "https" || url.scheme?.lowercased() == "http" else { return nil }
            return PlexConnectionCandidate(url: url, isLocal: connection.local, isRelay: connection.relay)
        }
        if token?.isEmpty != false { issues.insert(.missingAccess) }
        if connections.isEmpty { issues.insert(.missingAddress) }
        guard let token, !token.isEmpty, !connections.isEmpty else { return nil }
        return PlexServerCandidate(
            id: resource.clientIdentifier,
            name: resource.name,
            isOwned: resource.owned ?? false,
            accessToken: token,
            connections: connections,
            isOnSameNetwork: resource.publicAddressMatches
        )
    }
}
