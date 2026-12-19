import Foundation
import Observation
import RetroGuideKit

/// All connected media servers: their accounts, cached library snapshots,
/// reachability, and parallel indexing. Servers are kept in priority order;
/// when the same title exists on several servers, the first one wins.
@MainActor
@Observable
final class ServerLibrary {
    enum Status: Equatable {
        case online
        case offline
    }

    enum KeychainAccount {
        /// The Plex account token, kept so more servers can be added without re-linking.
        static let plexAccount = "plex.account"
    }

    private(set) var accounts: [ServerAccount] = [] {
        // Plain HTTP stays limited to the saved servers the viewer agreed for.
        didSet { PlainHTTPOrigins.set(accounts.flatMap(Self.plainHTTPAddresses)) }
    }
    private(set) var status: [String: Status] = [:]
    private(set) var artworkResolver = ArtworkResolver.unavailable

    @ObservationIgnored private let store: PreferencesStore
    @ObservationIgnored private let snapshotStore: LibrarySnapshotStore
    @ObservationIgnored private let keychain: KeychainStore
    @ObservationIgnored private let registry: ServerRegistry
    @ObservationIgnored private let identities: ServerIdentities
    @ObservationIgnored private var snapshots: [String: LibrarySnapshot] = [:]

    init(store: PreferencesStore, snapshotStore: LibrarySnapshotStore, keychain: KeychainStore, identities: ServerIdentities) {
        self.store = store
        self.snapshotStore = snapshotStore
        self.keychain = keychain
        self.identities = identities
        self.registry = ServerRegistry(keychain: keychain, identities: identities)
    }

    // MARK: - Queries

    var hasServers: Bool {
        !accounts.isEmpty
    }

    var plexAccountToken: String? {
        keychain.token(for: KeychainAccount.plexAccount)
    }

    func savePlexAccountToken(_ token: String?) {
        if let token {
            keychain.setToken(token, for: KeychainAccount.plexAccount)
        } else {
            keychain.removeToken(for: KeychainAccount.plexAccount)
        }
    }

    /// The signed-in account's audio and subtitle settings, or `nil` if
    /// unavailable: the Plex account's while a Plex server is connected,
    /// otherwise those of the user signed in to the first Jellyfin server.
    func fetchLanguagePreferences() async -> LanguagePreferences? {
        if accounts.contains(where: { $0.kind == .plex }) {
            guard let accountToken = plexAccountToken else { return nil }
            return try? await PlexAccountService(identity: identities.plex).languagePreferences(accountToken: accountToken)
        }
        guard let jellyfin = accounts.first(where: { $0.kind == .jellyfin }), let token = keychain.token(for: jellyfin.id),
              var preferences = try? await JellyfinAccountService(identity: identities.jellyfin)
                  .languagePreferences(baseURL: jellyfin.baseURL, token: token)
        else { return nil }
        // Jellyfin users often never set a language; subtitles then follow the device's.
        if preferences.audioLanguage == nil, preferences.subtitleLanguage == nil {
            preferences.subtitleLanguage = Self.deviceLanguage
        }
        return preferences
    }

    /// Settings to use until a Jellyfin user's arrive (they're fetched while
    /// the first channel tunes): the device's language for foreign audio,
    /// like Jellyfin's default. Plex servers pick tracks themselves.
    var provisionalLanguagePreferences: LanguagePreferences? {
        guard !accounts.contains(where: { $0.kind == .plex }), accounts.contains(where: { $0.kind == .jellyfin }) else { return nil }
        return LanguagePreferences(audioLanguage: nil, subtitleLanguage: Self.deviceLanguage, subtitleMode: .foreignAudio)
    }

    private static var deviceLanguage: String? {
        Locale.current.language.languageCode?.identifier
    }

    func client(for serverID: String) -> (any MediaServerClient)? {
        registry.client(for: serverID)
    }

    /// Snapshots of reachable servers, in priority order.
    var activeSnapshots: [LibrarySnapshot] {
        accounts.compactMap { account in
            status[account.id] == .offline ? nil : snapshots[account.id]
        }
    }

    /// Includes offline servers so saved content selections keep their known identities.
    var knownSnapshots: [LibrarySnapshot] { accounts.compactMap { snapshots[$0.id] } }

    /// When the oldest saved library was indexed, among the servers that have
    /// one, or `nil` if none has.
    var oldestCachedRefresh: Date? {
        accounts.compactMap { snapshots[$0.id]?.refreshedAt }.min()
    }

    /// Whether every server has a saved library (the system may clear them).
    var isFullyCached: Bool {
        accounts.allSatisfy { snapshots[$0.id] != nil }
    }

    func libraries(forServer serverID: String) async throws -> [MediaLibrary] {
        guard let client = registry.client(for: serverID) else { return [] }
        return try await client.fetchLibraries().filter(\.isSchedulable)
    }

    /// Reuse the cached library when available. Opening a filter for a newly
    /// checked library can load its metadata without changing the active lineup.
    func snapshot(for library: MediaLibrary, account: ServerAccount) async throws -> LibrarySnapshot {
        let items: [MediaItem]
        if let cached = snapshots[account.id], cached.libraries.contains(where: { $0.id == library.id }) {
            items = cached.items.filter { $0.libraryID == library.id }
        } else {
            guard let client = registry.client(for: account.id) else { throw URLError(.notConnectedToInternet) }
            items = try await client.fetchItems(in: [library], progress: { _ in })
        }
        return LibrarySnapshot(serverID: account.id, serverName: account.name, libraries: [library], items: items)
    }

    // MARK: - Lifecycle

    /// Reconnects saved servers and loads their cached libraries.
    func restore() async {
        accounts = store.accounts.map(Self.withJellyfinAddresses)
        let missingTokens = registry.connect(accounts)
        accounts.removeAll { account in missingTokens.contains { $0.id == account.id } }
        artworkResolver = registry.artworkResolver
        for account in accounts {
            if let snapshot = await snapshotStore.load(serverID: account.id) {
                snapshots[account.id] = snapshot
            }
        }
    }

    /// Adds a server; `false` (nothing changed) when its token couldn't be saved.
    @discardableResult
    func add(_ account: ServerAccount, token: String, accountToken: String?) -> Bool {
        guard registry.add(account, token: token) else { return false }
        if let accountToken {
            keychain.setToken(accountToken, for: KeychainAccount.plexAccount)
        }
        artworkResolver = registry.artworkResolver
        accounts.removeAll { $0.id == account.id }
        accounts.append(account)
        status[account.id] = .online
        store.accounts = accounts
        return true
    }

    func remove(serverID: String) {
        registry.remove(serverID: serverID)
        snapshotStore.remove(serverID: serverID)
        snapshots[serverID] = nil
        status[serverID] = nil
        accounts.removeAll { $0.id == serverID }
        artworkResolver = registry.artworkResolver
        store.accounts = accounts
    }

    func setSelectedLibraries(_ libraryIDs: Set<String>, serverID: String) {
        guard let index = accounts.firstIndex(where: { $0.id == serverID }) else { return }
        guard accounts[index].selectedLibraryIDs != libraryIDs else { return }
        snapshots[serverID] = nil
        snapshotStore.remove(serverID: serverID)
        accounts[index].selectedLibraryIDs = libraryIDs
        store.accounts = accounts
    }

    func setPlayback(_ playback: ServerPlaybackSettings, serverID: String) {
        guard let index = accounts.firstIndex(where: { $0.id == serverID }) else { return }
        accounts[index].playback = playback
        registry.refreshClient(for: accounts[index])
        store.accounts = accounts
    }

    /// Saves how a server should be connected to, then switches to the best
    /// address under the new settings. Returns whether the server is reachable.
    @discardableResult
    func setConnection(_ connection: ServerConnectionSettings, serverID: String) async -> Bool {
        guard let index = accounts.firstIndex(where: { $0.id == serverID }) else { return false }
        accounts[index].connection = connection
        store.accounts = accounts
        let account = accounts[index]
        if account.kind == .plex, let newURL = await relocatePlexServer(account), newURL != account.baseURL {
            apply(newURL, to: account)
        }
        let reachable = account.kind == .jellyfin
            ? await reachJellyfin(account)
            : await registry.client(for: serverID)?.isReachable() ?? false
        status[serverID] = reachable ? .online : .offline
        return reachable
    }

    /// What saving a Jellyfin server's addresses found, per address.
    struct JellyfinAddressesResult {
        var home: JellyfinAddressCheck?
        var away: JellyfinAddressCheck?
        var saved = false
    }

    /// Checks and saves a Jellyfin server's home and away addresses (either may
    /// be empty, not both), then connects through the best one. An address that
    /// doesn't answer from here is kept: away addresses often can't be reached
    /// from home. Wrong, insecure or untrusted addresses aren't saved.
    func setJellyfinAddresses(home: String, away: String, allowsUnencrypted: Bool, serverID: String) async -> JellyfinAddressesResult {
        guard let account = accounts.first(where: { $0.id == serverID }) else { return JellyfinAddressesResult() }
        let service = JellyfinAccountService(identity: identities.jellyfin)
        func check(_ text: String) async -> JellyfinAddressCheck? {
            text.trimmingCharacters(in: .whitespaces).isEmpty
                ? nil
                : await service.check(text, serverID: account.id, allowsUnencrypted: allowsUnencrypted)
        }
        var result = JellyfinAddressesResult(home: await check(home), away: await check(away))
        defer { PlainHTTPOrigins.clearPending() }
        guard let homeURL = Self.usable(result.home), let awayURL = Self.usable(result.away),
              homeURL != nil || awayURL != nil else { return result }
        var connection = account.connection
        connection.homeAddress = homeURL
        connection.awayAddress = awayURL
        connection.allowsUnencrypted = allowsUnencrypted
        result.saved = true
        await setConnection(connection, serverID: serverID)
        return result
    }

    /// The address to save for a check: `.some(nil)` for an empty field,
    /// `nil` when the address can't be used.
    private static func usable(_ check: JellyfinAddressCheck?) -> URL?? {
        switch check {
        case .none: .some(nil)
        case let .reachable(info): .some(info.baseURL)
        case let .noAnswer(url): .some(url)
        default: nil
        }
    }

    /// Saves connection settings without switching addresses yet (for example
    /// "Custom address" chosen before an address is typed).
    func saveConnectionWithoutReconnecting(_ connection: ServerConnectionSettings, serverID: String) {
        guard let index = accounts.firstIndex(where: { $0.id == serverID }) else { return }
        accounts[index].connection = connection
        store.accounts = accounts
    }

    /// Each server's quality preference, used when choosing between duplicate copies.
    var qualityByServer: [String: VideoQuality] {
        Dictionary(accounts.map { ($0.id, $0.playback.quality) }, uniquingKeysWith: { first, _ in first })
    }

    func removeAll() {
        accounts.map(\.id).forEach(remove(serverID:))
        keychain.removeToken(for: KeychainAccount.plexAccount)
    }

    // MARK: - Indexing

    /// Downloads servers in parallel, then constructs channels from the completed
    /// set before saving caches. Cancellation leaves the prior snapshots intact.
    /// Unreachable servers are excluded; throws if all servers fail.
    /// - Parameter publishesFirstServer: when there is nothing to watch yet,
    ///   channels are built as soon as one server is done, so a slower (or
    ///   unreachable) one doesn't hold up the first picture; the rest join after.
    /// - Returns: whether any server failed.
    @discardableResult
    func refreshAll(
        publishesFirstServer: Bool = false,
        progress: @escaping @MainActor (LibraryLoadProgress) -> Void,
        onServerReady: @escaping @MainActor () async -> Void
    ) async throws -> Bool {
        // A server not known to answer is checked first, and a Plex server
        // that doesn't answer at its saved address is found again through the
        // account (it may have moved, or the viewer's network can't reach the
        // home address), rather than waiting out a download that can't work.
        for account in self.accounts where status[account.id] != .online {
            if await isReachable(account) { status[account.id] = .online }
        }
        let accounts = accounts
        let aggregator = ProgressAggregator(servers: accounts, report: progress)
        var failures: [Error] = []
        var completed: [(ServerAccount, LibrarySnapshot)] = []
        var failed: [ServerAccount] = []
        // Downloads stay provisional until channel construction completes:
        // cancellation restores these and never saves partial downloads.
        let previousSnapshots = snapshots
        let previousStatus = status
        var publishedEarly = false
        await withTaskGroup(of: (ServerAccount, Result<LibrarySnapshot, Error>).self) { group in
            for account in accounts {
                guard let client = registry.client(for: account.id) else { continue }
                group.addTask {
                    do {
                        try Task.checkCancellation()
                        let snapshot = try await Self.download(account, client: client) { update in
                            Task { @MainActor in aggregator.update(serverID: account.id, with: update) }
                        }
                        try Task.checkCancellation()
                        return (account, .success(snapshot))
                    } catch {
                        return (account, .failure(error))
                    }
                }
            }
            for await (account, result) in group {
                guard !Task.isCancelled else { group.cancelAll(); continue }
                guard isCurrent(account) else { continue }
                switch result {
                case let .success(snapshot):
                    completed.append((account, snapshot))
                    aggregator.finish(serverID: account.id, succeeded: true)
                    let othersPending = completed.count + failed.count < accounts.count
                    if publishesFirstServer, !publishedEarly, othersPending {
                        publishedEarly = true
                        snapshots[account.id] = snapshot
                        status[account.id] = .online
                        await onServerReady()
                    }
                case let .failure(error):
                    failed.append(account)
                    failures.append(error)
                    aggregator.finish(serverID: account.id, succeeded: false)
                }
            }
        }
        // Cancelled, maybe after a first server went on air: back to the prior state.
        let restorePrevious = {
            for account in accounts where self.isCurrent(account) {
                self.snapshots[account.id] = previousSnapshots[account.id]
                self.status[account.id] = previousStatus[account.id]
            }
        }
        if Task.isCancelled {
            restorePrevious()
            throw CancellationError()
        }
        if let failure = failures.first, failures.count == accounts.count {
            throw failure
        }
        for (account, snapshot) in completed where isCurrent(account) {
            snapshots[account.id] = snapshot
            status[account.id] = .online
        }
        for account in failed where isCurrent(account) { status[account.id] = .offline }
        if !completed.isEmpty { await onServerReady() }
        if Task.isCancelled {
            restorePrevious()
            throw CancellationError()
        }
        for (account, snapshot) in completed where isCurrent(account) {
            await snapshotStore.save(snapshot)
            if !isCurrent(account) {
                snapshots[account.id] = nil
                snapshotStore.remove(serverID: account.id)
            }
        }
        return !failures.isEmpty
    }

    /// Whether `account` is still connected with the same library selection.
    private func isCurrent(_ account: ServerAccount) -> Bool {
        accounts.first { $0.id == account.id }?.selectedLibraryIDs == account.selectedLibraryIDs
    }

    private nonisolated static func download(
        _ account: ServerAccount,
        client: any MediaServerClient,
        progress: @escaping @Sendable (LibraryLoadProgress) -> Void
    ) async throws -> LibrarySnapshot {
        let libraries = try await client.fetchLibraries().filter {
            $0.isSchedulable && (account.selectedLibraryIDs.isEmpty || account.selectedLibraryIDs.contains($0.id))
        }
        let items = try await client.fetchItems(in: libraries, progress: progress)
        return LibrarySnapshot(serverID: account.id, serverName: account.name, libraries: libraries, items: items)
    }

    // MARK: - Reachability

    /// Probes every server. Unreachable Plex servers are re-located through the
    /// Plex account (their address may have changed, or the viewer left home),
    /// and servers reached through a worse address (internet rather than home
    /// or VPN, or anything other than a chosen custom address) switch back when
    /// the better one answers again. Returns whether any server's availability changed.
    @discardableResult
    func checkReachability() async -> Bool {
        var changed = false
        for account in accounts {
            let reachable = await isReachable(account)
            let newStatus: Status = reachable ? .online : .offline
            if status[account.id] != newStatus {
                status[account.id] = newStatus
                changed = true
            }
        }
        return changed
    }

    private func isReachable(_ account: ServerAccount) async -> Bool {
        // A server whose token couldn't be read at launch is connected once it can.
        if registry.client(for: account.id) == nil {
            guard registry.reconnect(account) else { return false }
            artworkResolver = registry.artworkResolver
        }
        if account.kind == .jellyfin { return await reachJellyfin(account) }
        let currentWorks = await registry.client(for: account.id)?.isReachable() ?? false
        let currentRank = PlexConnectionResolver.rank(of: account.baseURL, settings: account.connection)
        if currentWorks, currentRank <= PlexConnectionResolver.bestPossibleRank(for: account.connection) {
            return true
        }
        guard account.kind == .plex, let newURL = await relocatePlexServer(account) else { return currentWorks }
        // A working address is only replaced by a better one.
        let isBetter = PlexConnectionResolver.rank(of: newURL, settings: account.connection) < currentRank
        if currentWorks, !isBetter || newURL == account.baseURL {
            return true
        }
        apply(newURL, to: account)
        return await registry.client(for: account.id)?.isReachable() ?? false
    }

    /// Jellyfin has no relay: the home address whenever it answers (at home or
    /// over a VPN that reaches home), otherwise the away address.
    private func reachJellyfin(_ account: ServerAccount) async -> Bool {
        let current = await registry.client(for: account.id)?.isReachable() ?? false
        let addresses = account.connection.jellyfinAddresses
        let service = JellyfinAccountService(identity: identities.jellyfin)
        for address in addresses {
            if address == account.baseURL {
                if current { return true }
                continue
            }
            guard case let .server(info) = await service.probe(address), info.isServer(account.id) else { continue }
            apply(address, to: account)
            return await registry.client(for: account.id)?.isReachable() ?? false
        }
        return current
    }

    /// Plain-HTTP addresses `account`'s viewer agreed to, including the one in use.
    private static func plainHTTPAddresses(_ account: ServerAccount) -> [URL] {
        guard account.connection.allowsUnencrypted else { return [] }
        return account.connection.plainHTTPAddresses + [account.baseURL]
    }

    /// Servers saved before Jellyfin had home and away addresses keep theirs as
    /// whichever it is.
    private static func withJellyfinAddresses(_ account: ServerAccount) -> ServerAccount {
        guard account.kind == .jellyfin, account.connection.jellyfinAddresses.isEmpty else { return account }
        var updated = account
        if NetworkLocation.isLikelyLocal(account.baseURL) {
            updated.connection.homeAddress = account.baseURL
        } else {
            updated.connection.awayAddress = account.baseURL
        }
        return updated
    }

    /// Switches the server `account` describes to `baseURL`, found by a check that
    /// started from `account`. Only the address changes: anything saved while the
    /// check was waiting on the network (libraries, quality, other settings) is kept.
    /// If the server's address or connection settings changed meanwhile, the result
    /// answers a question nobody is asking any more and is dropped.
    private func apply(_ baseURL: URL, to account: ServerAccount) {
        guard let index = accounts.firstIndex(where: { $0.id == account.id }),
              accounts[index].baseURL == account.baseURL,
              accounts[index].connection == account.connection else { return }
        accounts[index].baseURL = baseURL
        registry.refreshClient(for: accounts[index])
        artworkResolver = registry.artworkResolver
        store.accounts = accounts
    }

    private func relocatePlexServer(_ account: ServerAccount) async -> URL? {
        guard let accountToken = plexAccountToken,
              let candidate = try? await PlexAccountService(identity: identities.plex)
                  .servers(accountToken: accountToken)
                  .first(where: { $0.id == account.id })
        else { return nil }
        return try? await PlexConnectionResolver(identity: identities.plex)
            .resolveConnection(candidate, settings: account.connection, isVPNActive: VPNStatus.isActive)
            .url
    }
}

/// Combines per-server indexing progress into one overall value and one status
/// line per server ("Home: Ready", "Friend's Server: Reading TV Shows…").
@MainActor
private final class ProgressAggregator {
    private enum Status {
        static let waiting = String(localized: "Waiting…")
        static let ready = String(localized: "Ready", comment: "A media server finished loading its libraries")
        static let failed = String(localized: "Couldn't connect")
    }

    private let servers: [ServerAccount]
    private let report: @MainActor (LibraryLoadProgress) -> Void
    private var fractions: [String: Double] = [:]
    private var messages: [String: String] = [:]

    init(servers: [ServerAccount], report: @escaping @MainActor (LibraryLoadProgress) -> Void) {
        self.servers = servers
        self.report = report
    }

    func update(serverID: String, with progress: LibraryLoadProgress) {
        fractions[serverID] = progress.fraction
        messages[serverID] = progress.message
        publish()
    }

    func finish(serverID: String, succeeded: Bool) {
        fractions[serverID] = 1
        messages[serverID] = succeeded ? Status.ready : Status.failed
        publish()
    }

    private func publish() {
        let overall = fractions.values.reduce(.zero, +) / Double(max(servers.count, 1))
        let lines = servers.map {
            String(localized: "\($0.name): \(messages[$0.id] ?? Status.waiting)", comment: "Loading status line: server name, then its status")
        }
        report(LibraryLoadProgress(fraction: overall, message: lines.joined(separator: "\n")))
    }
}
