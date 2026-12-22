import Foundation

public enum PlexConnectionError: Error, LocalizedError {
    case unreachable(serverName: String)

    public var errorDescription: String? {
        switch self {
        case let .unreachable(name):
            String(localized: "Couldn't reach \(name). If it's your server, make sure it's running. If someone shared it with you, they may need to turn on Remote Access in Plex's settings.", bundle: .module, comment: "%@ is the media server's name.")
        }
    }
}

/// Probes a server's addresses and picks the best reachable one (custom, then
/// home or VPN, then remote, then relay). See ``probeGroups(_:settings:isVPNActive:)``
/// for the order addresses are tried in.
public struct PlexConnectionResolver: Sendable {
    private let identity: PlexClientIdentity
    private let session: URLSession

    public init(identity: PlexClientIdentity, session: URLSession = .shared) {
        self.identity = identity
        self.session = session
    }

    public func resolve(_ server: PlexServerCandidate) async throws -> URL {
        try await resolveConnection(server).url
    }

    /// The best reachable address and whether it is on the local network.
    ///
    /// With `patiently`, a slow server gets longer to answer: for connecting while
    /// someone waits, where giving up ends setup. Background checks leave it off,
    /// since they run again anyway.
    public func resolveConnection(
        _ server: PlexServerCandidate,
        settings: ServerConnectionSettings = .automatic,
        isVPNActive: Bool = false,
        patiently: Bool = false
    ) async throws -> (url: URL, isLocal: Bool) {
        let groups = Self.probeGroups(server, settings: settings, isVPNActive: isVPNActive)
        guard !groups.isEmpty else { throw HTTPError.secureConnectionRequired }
        if patiently {
            let probe = PlexPatientProbe { connection, timeout in
                await identityProbe(timeout: timeout).isServer(server.id, at: connection.url)
            }
            guard let best = await probe.bestConnection(in: groups) else {
                throw PlexConnectionError.unreachable(serverName: server.name)
            }
            return (best.url, best.isLocal)
        }
        for group in groups {
            try Task.checkCancellation()
            if let best = await bestConnection(in: group, serverID: server.id) {
                return (best.url, best.isLocal)
            }
        }
        throw PlexConnectionError.unreachable(serverName: server.name)
    }

    /// Addresses to probe, in rounds; the first round with a reachable address wins.
    ///
    /// - A custom address is always tried on its own first.
    /// - "Prefer home" tries home addresses before any others.
    /// - Automatic probes everything at once (home wins), except when plex.tv
    ///   says the device is away and no VPN is up: then remote goes first so a
    ///   home address that can't answer doesn't hold things up.
    static func probeGroups(
        _ server: PlexServerCandidate,
        settings: ServerConnectionSettings = .automatic,
        isVPNActive: Bool = false
    ) -> [[PlexConnectionCandidate]] {
        let secure = server.connections.filter { SecureTransport.permits($0.url) }
        let home = secure.filter(\.isLocal)
        let remote = secure.filter { !$0.isLocal }
        var groups: [[PlexConnectionCandidate]]
        switch settings.preference {
        case .preferHome:
            groups = [home, remote]
        case .automatic, .custom:
            groups = server.isOnSameNetwork == false && !isVPNActive ? [remote, home] : [secure]
        }
        if let custom = settings.activeCustomAddress, SecureTransport.permits(custom) {
            let isNearby = NetworkLocation.isLikelyLocal(custom) || NetworkLocation.isLikelyVPN(custom)
            groups.insert([PlexConnectionCandidate(url: custom, isLocal: isNearby, isRelay: false)], at: .zero)
        }
        return groups.filter { !$0.isEmpty }
    }

    /// How good an address is under `settings`; lower is better. Used to decide
    /// whether a working address should give way to a newly found one.
    public static func rank(of url: URL, settings: ServerConnectionSettings) -> Int {
        if let custom = settings.activeCustomAddress, custom == url { return Rank.custom }
        if NetworkLocation.isLikelyLocal(url) || NetworkLocation.isLikelyVPN(url) { return Rank.nearby }
        return Rank.internet
    }

    /// The best rank an address can have under `settings`.
    public static func bestPossibleRank(for settings: ServerConnectionSettings) -> Int {
        settings.activeCustomAddress == nil ? Rank.nearby : Rank.custom
    }

    private enum Rank {
        static let custom = 0
        static let nearby = 1
        static let internet = 2
    }

    /// Records replies in arrival order. A verified address wins as soon as
    /// none of the outstanding probes could produce a better connection.
    struct ProbeRound {
        private let groups: [[PlexConnectionCandidate]]
        private var pendingByRank: [Int: Int] = [:]
        private(set) var best: PlexConnectionCandidate?
        /// Every probe has replied.
        var isFinished: Bool { pendingByRank.values.allSatisfy { $0 <= 0 } }

        init(_ connections: [PlexConnectionCandidate]) {
            self.init(groups: [connections])
        }

        /// Any address in an earlier group is better than those in later ones.
        init(groups: [[PlexConnectionCandidate]]) {
            self.groups = groups
            for connection in groups.flatMap(\.self) { pendingByRank[rank(of: connection), default: 0] += 1 }
        }

        private func rank(of connection: PlexConnectionCandidate) -> Int {
            let group = groups.firstIndex { $0.contains(connection) } ?? groups.count
            return group * PlexConnectionCandidate.preferenceRanks + connection.preferenceRank
        }

        mutating func record(_ connection: PlexConnectionCandidate, verified: Bool) -> PlexConnectionCandidate? {
            let rank = rank(of: connection)
            pendingByRank[rank, default: 0] -= 1
            if verified, rank < (best.map(rank(of:)) ?? .max) { best = connection }
            guard let best else { return nil }
            let bestRank = self.rank(of: best)
            let canImprove = pendingByRank.contains { rank, count in
                count > 0 && rank < bestRank
            }
            return canImprove ? nil : best
        }
    }

    private func identityProbe(timeout: TimeInterval) -> PlexIdentityProbe {
        PlexIdentityProbe(identity: identity, http: HTTPClient(session: session), timeout: timeout)
    }

    private func bestConnection(
        in connections: [PlexConnectionCandidate],
        serverID: String
    ) async -> PlexConnectionCandidate? {
        let probe = identityProbe(timeout: PlexAPI.Defaults.probeTimeout)
        return await withTaskGroup(of: (PlexConnectionCandidate, Bool).self) { group in
            var round = ProbeRound(connections)
            for connection in connections {
                group.addTask { (connection, await probe.isServer(serverID, at: connection.url)) }
            }
            for await (connection, verified) in group {
                if let best = round.record(connection, verified: verified) {
                    group.cancelAll()
                    return best
                }
            }
            return nil
        }
    }
}
