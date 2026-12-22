import Foundation
import Observation
import RetroGuideKit

/// Drives server setup, for onboarding and "Add a server": Plex (link the
/// account unless its token is already known → pick a server) or Jellyfin
/// (find or type the server → Quick Connect or password), then libraries.
@MainActor
@Observable
final class OnboardingModel {
    enum Step: Equatable {
        case welcome
        /// "Plex or Jellyfin?" without the welcome text (adding a server).
        case choosingKind
        case linking(PlexLinkCode?)
        /// `accountHasServers` is false when the Plex account has no server,
        /// neither its own nor shared with it.
        case choosingServer([PlexServerCandidate], accountHasServers: Bool)
        case findingJellyfin(JellyfinScan, isSearching: Bool)
        /// Finding a Jellyfin server, or reaching a Plex server at home, waits
        /// for local network access: the system is asking (iPhone and iPad),
        /// or it's off in Settings.
        case waitingForLocalNetwork(ServerKind)
        case enteringJellyfinAddress(message: String?)
        /// A home or VPN Jellyfin server that only offers plain HTTP: ask
        /// before connecting without encryption.
        case offeringPlainHTTP(URL)
        case jellyfinSignIn(JellyfinSignIn)
        /// `nil` while signing in to the saved Plex account, before a server is chosen.
        case connecting(serverName: String?)
        case choosingLibraries(PendingServer)
        case failed(String)
    }

    /// Signing in to a Jellyfin server that was found.
    struct JellyfinSignIn: Equatable {
        let server: JellyfinServerInfo
        /// The Quick Connect code to approve; `nil` while it's requested or
        /// when the server has Quick Connect turned off.
        var code: JellyfinQuickConnectCode?
        var isQuickConnectAvailable = true
        var usesPassword = false
        var isSigningIn = false
        var message: String?
        /// The users the server shows on its sign-in page, as tiles.
        var users: [JellyfinPublicUser] = []
    }

    /// A server that is connected but not yet saved.
    struct PendingServer: Equatable {
        let account: ServerAccount
        let token: String
        let accountToken: String?
        let libraries: [MediaLibrary]
    }

    private enum Timing {
        /// Local network access still off this long after asking counts as refused
        /// (answering the system's question takes a few seconds).
        static let localNetworkRefusal: Duration = .seconds(10)
    }

    private enum Flow {
        case plex
        case jellyfin

    }

    /// How a Plex account is linked.
    enum PlexSignIn {
        /// Plex's sign-in page in a sheet on this device: nothing to type.
        case signInPage
        /// A four-character code entered at plex.tv/link on any device.
        case code

        /// The sign-in page on iPhone and iPad; Apple TV has no browser.
        static var preferred: Self {
            #if os(tvOS)
            .code
            #else
            .signInPage
            #endif
        }
    }

    private(set) var plexSignIn = PlexSignIn.preferred
    private(set) var switchingPlexAccounts = false
    /// plex.tv hasn't answered for a while during sign-in, which keeps trying.
    private(set) var isPlexUnreachable = false
    private(set) var plexDisplayName: String?
    private(set) var plexIssues: Set<PlexServerListing.Issue> = []
    @ObservationIgnored private var beforeJellyfin = Step.welcome
    /// The search that the address page was opened from, for Back.
    @ObservationIgnored var searchBeforeAddress: Step?
    @ObservationIgnored var jellyfinFromSearch = false
    /// The Jellyfin address typed last, shown again after a failed try.
    @ObservationIgnored var lastJellyfinAddress = ""
    /// The last search's results, to return to from a server chosen there.
    @ObservationIgnored var lastJellyfinScan: JellyfinScan?
    @ObservationIgnored var existingJellyfinServer: String?

    private(set) var step: Step {
        didSet {
            if let reached = step.usageStep, reached != oldValue.usageStep {
                PurchaseAttribution.shared.record(UsageEvent(.setup, detail: reached.rawValue))
            }
        }
    }

    @ObservationIgnored private let accountService: PlexAccountService
    @ObservationIgnored private let resolver: PlexConnectionResolver
    @ObservationIgnored let identities: ServerIdentities
    @ObservationIgnored let jellyfinService: JellyfinAccountService
    @ObservationIgnored private var accountToken: String?
    @ObservationIgnored private let onPlexAccountTokenChanged: (String?) -> Void
    @ObservationIgnored let excludedServerIDs: Set<String>
    @ObservationIgnored var task: Task<Void, Never>?
    @ObservationIgnored private var flow = Flow.plex
    /// The Plex server being connected, for connecting over the internet
    /// instead of waiting for local network access.
    @ObservationIgnored private var pendingPlexServer: PlexServerCandidate?
    /// Where canceling a connection returns to; nil leaves setup.
    @ObservationIgnored private var beforeConnecting: Step?
    /// Records a refusal if local network access is still off a while after asking.
    @ObservationIgnored private var refusalCheck: Task<Void, Never>?

    /// - Parameters:
    ///   - accountToken: A saved Plex account token; when present, linking is skipped.
    ///   - excludedServerIDs: Servers already added, hidden from the pickers.
    ///   - showsWelcome: Whether to start with the welcome text (first run)
    ///     rather than just the choice of server.
    init(identities: ServerIdentities, accountToken: String? = nil, excludedServerIDs: Set<String> = [], showsWelcome: Bool = true, onPlexAccountTokenChanged: @escaping (String?) -> Void = { _ in }) {
        self.identities = identities
        self.accountToken = accountToken
        self.onPlexAccountTokenChanged = onPlexAccountTokenChanged
        self.excludedServerIDs = excludedServerIDs
        self.accountService = PlexAccountService(identity: identities.plex)
        self.resolver = PlexConnectionResolver(identity: identities.plex)
        self.jellyfinService = JellyfinAccountService(identity: identities.jellyfin)
        self.step = showsWelcome ? .welcome : .choosingKind
        if let reached = step.usageStep {
            PurchaseAttribution.shared.record(UsageEvent(.setup, detail: reached.rawValue))
        }
    }

    func setStep(_ newStep: Step) {
        step = newStep
    }

    // MARK: - Intents

    /// Starts Plex setup: lists servers straight away with a saved account, otherwise links first.
    func beginPlex() {
        flow = .plex
        task?.cancel()
        plexDisplayName = nil
        plexIssues = []
        if let accountToken, !switchingPlexAccounts {
            startConnecting(to: nil)
            task = Task { [weak self] in
                await self?.showServers(accountToken: accountToken)
            }
            return
        }
        step = .linking(nil)
        task = Task { [weak self] in
            await self?.runLinkLoop()
        }
    }

    /// Starts Jellyfin setup by looking for servers on the network.
    func beginJellyfin() {
        startJellyfin()
        findJellyfinServers()
    }

    private func startJellyfin() {
        switch step {
        case .welcome, .choosingKind, .choosingServer: beforeJellyfin = step
        default: break
        }
        flow = .jellyfin
        searchBeforeAddress = nil
        record(UsageEvent.SetupStep.jellyfinStart)
    }

    func connectSharedLibrary(_ kind: ServerKind) {
        switch kind {
        case .plex:
            if accountToken == nil {
                beginPlex()
            } else {
                useAnotherPlexAccount()
            }
        case .jellyfin:
            // A friend's server is on another network: straight to its address.
            startJellyfin()
            enterJellyfinAddress()
        }
    }

    /// Back to the search the address page was opened from, or to where Jellyfin was chosen.
    func backFromJellyfinAddress() {
        guard let searchBeforeAddress else {
            leaveJellyfin()
            return
        }
        PlainHTTPOrigins.clearPending()
        if case .findingJellyfin(_, isSearching: false) = searchBeforeAddress {
            task?.cancel()
            jellyfinFromSearch = true
            step = searchBeforeAddress
        } else {
            findJellyfinServers()
        }
    }

    /// Back from the search to where Jellyfin was chosen.
    func leaveJellyfin() {
        task?.cancel()
        PlainHTTPOrigins.clearPending()
        flow = .plex
        step = beforeJellyfin
    }

    /// Links the Plex account with the other method (sign-in page or code).
    func switchPlexSignIn() {
        plexSignIn = plexSignIn == .code ? .signInPage : .code
        beginPlex()
    }

    /// Preserve the saved credentials if the viewer cancels the switch.
    func useAnotherPlexAccount() {
        record(UsageEvent.SetupStep.plexSwitchAccount)
        switchingPlexAccounts = true
        plexSignIn = .preferred
        beginPlex()
    }

    /// Starts over with whichever server type was being set up.
    func retry() {
        switch flow {
        case .plex: beginPlex()
        case .jellyfin where jellyfinFromSearch: findJellyfinServers()
        case .jellyfin: enterJellyfinAddress()
        }
    }

    func cancel() {
        task?.cancel()
        switchingPlexAccounts = false
        plexSignIn = .preferred
        refusalCheck?.cancel()
        PlainHTTPOrigins.clearPending()
        step = .welcome
    }

    /// Wait for local network permission on iPhone and iPad so the home
    /// address can win while the system is asking. tvOS has no such prompt.
    func choose(_ server: PlexServerCandidate) {
        task?.cancel()
        pendingPlexServer = server
        startConnecting(to: server.name, cancelReturnsTo: step)
        task = Task { [weak self] in
            #if !os(tvOS)
            if server.hasHomeAddress {
                let allowed = await LocalNetworkAccess.waitUntilAllowed { [weak self] in
                    await self?.showLocalNetworkBlocked(for: .plex)
                }
                guard allowed, !Task.isCancelled else { return }
                self?.step = .connecting(serverName: server.name)
            }
            #endif
            await self?.connect(to: server)
        }
    }

    func startConnecting(to serverName: String?, cancelReturnsTo previous: Step? = nil) {
        beforeConnecting = previous
        step = .connecting(serverName: serverName)
    }

    /// Stops connecting and returns to where the server was chosen. False if there's nowhere to return to.
    func cancelConnecting() -> Bool {
        guard let beforeConnecting else { return false }
        task?.cancel()
        PlainHTTPOrigins.clearPending()
        step = beforeConnecting
        return true
    }

    /// While waiting for local network access: connect through the server's
    /// internet address instead.
    func connectPlexOverInternet() {
        guard let server = pendingPlexServer else { return }
        task?.cancel()
        step = .connecting(serverName: server.name)
        task = Task { [weak self] in
            await self?.connect(to: server)
        }
    }

    /// The viewer opened Plex's sign-in page or plex.tv/link.
    func plexSignInOpened() {
        record(UsageEvent.SetupStep.plexSignInOpened)
    }

    /// The viewer closed Plex's sign-in page before linking the account.
    func plexSignInClosed() {
        record(.plexSignInClosed)
    }

    func showLocalNetworkBlocked(for kind: ServerKind) {
        guard !Task.isCancelled else { return }
        record(kind == .plex ? .plexLocalNetworkBlocked : .jellyfinLocalNetworkBlocked)
        setStep(.waitingForLocalNetwork(kind))
        refusalCheck?.cancel()
        refusalCheck = Task { [weak self] in
            try? await Task.sleep(for: Timing.localNetworkRefusal)
            guard !Task.isCancelled, let self, step == .waitingForLocalNetwork(kind) else { return }
            record(kind == .plex ? .plexLocalNetworkRefused : .jellyfinLocalNetworkRefused)
        }
    }

    // MARK: - Plex flow

    private func runLinkLoop() async {
        isPlexUnreachable = false
        var hasShownCode = false
        while !Task.isCancelled {
            do {
                let code = try await (plexSignIn == .code ? accountService.createLinkCode() : accountService.createSignIn())
                guard !Task.isCancelled else { return }
                step = .linking(code)
                hasShownCode = true
                isPlexUnreachable = false
                let token = try await accountService.waitForApproval(of: code) { [weak self] isReachable in
                    await self?.plexAnswered(isReachable)
                }
                if let token {
                    guard !Task.isCancelled else { return }
                    record(UsageEvent.SetupStep.plexAuthorized)
                    let switched = switchingPlexAccounts
                    switchingPlexAccounts = false
                    accountToken = token
                    onPlexAccountTokenChanged(token)
                    await showServers(accountToken: token, switched: switched)
                    return
                }
                guard !Task.isCancelled else { return }
                record(.plexCodeExpired)
            } catch where hasShownCode && PlexAccountService.isTemporary(error) {
                // Asking for the next code failed: the viewer may be signing in, so keep trying.
                guard !Task.isCancelled else { return }
                isPlexUnreachable = true
                try? await Task.sleep(for: PlexAPI.Defaults.pinPollInterval)
            } catch {
                guard !Task.isCancelled else { return }
                record(.plexSignInFailed)
                fail(error)
                return
            }
        }
    }

    private func plexAnswered(_ isReachable: Bool) {
        guard !Task.isCancelled else { return }
        isPlexUnreachable = !isReachable
    }

    private func showServers(accountToken: String, switched: Bool = false) async {
        do {
            let listing = try await accountService.listing(accountToken: accountToken)
            guard !Task.isCancelled else { return }
            let all = listing.servers
            plexIssues = listing.issues
            if all.isEmpty {
                record(.plexNoServers)
                if plexIssues.contains(.accountEmpty) { record(.plexAccountEmpty) }
                if plexIssues.contains(.missingAccess) { record(.plexMissingAccess) }
                if plexIssues.contains(.missingAddress) { record(.plexMissingAddress) }
            } else {
                record(UsageEvent.SetupStep.plexUsableServers)
                if switched { record(UsageEvent.SetupStep.plexSwitchFoundServers) }
            }
            step = .choosingServer(all.filter { !excludedServerIDs.contains($0.id) }, accountHasServers: !all.isEmpty)
            // The account label is optional. A slow profile lookup must never hold up setup.
            let name = try? await accountService.displayName(accountToken: accountToken)
            guard !Task.isCancelled, case .choosingServer = step else { return }
            plexDisplayName = name
        } catch HTTPError.unauthorized {
            guard !Task.isCancelled else { return }
            self.accountToken = nil
            onPlexAccountTokenChanged(nil)
            beginPlex()
        } catch {
            guard !Task.isCancelled else { return }
            fail(error)
        }
    }

    private func connect(to server: PlexServerCandidate) async {
        do {
            let connection = try await resolver.resolveConnection(server, isVPNActive: VPNStatus.isActive, patiently: true)
            let baseURL = connection.url
            let account = ServerAccount(
                id: server.id,
                kind: .plex,
                name: server.name,
                baseURL: baseURL,
                playback: connection.isLocal ? .local : .remote
            )
            let client = PlexServerClient(serverID: server.id, baseURL: baseURL, token: server.accessToken, identity: identities.plex)
            let libraries = try await client.fetchLibraries().filter(\.isSchedulable)
            guard !Task.isCancelled else { return }
            // Nothing to build channels from (a music-only share, or no libraries yet):
            // say so, as Jellyfin does, instead of an empty picker with no way on.
            guard !libraries.isEmpty else {
                fail(Self.noLibrariesMessage(serverName: server.name), reason: .noLibraries)
                return
            }
            step = .choosingLibraries(
                PendingServer(account: account, token: server.accessToken, accountToken: accountToken, libraries: libraries)
            )
        } catch {
            guard !Task.isCancelled else { return }
            fail(error)
        }
    }

    /// Why a server can't be set up when it has nothing to schedule.
    static func noLibrariesMessage(serverName: String) -> String {
        String(localized: "\(serverName) has no movie or TV show libraries this account can see.")
    }

    // MARK: - Measurement

    /// Shows `error` and records why setup stopped.
    func fail(_ error: any Error) {
        fail(error.localizedDescription, reason: UsageEvent.FailureReason(error))
    }

    func fail(_ message: String, reason: UsageEvent.FailureReason) {
        PurchaseAttribution.shared.record(UsageEvent(.setupFailed, detail: reason.rawValue))
        step = .failed(message)
    }

    func record(_ problem: UsageEvent.SetupProblem) {
        PurchaseAttribution.shared.record(UsageEvent(.setupProblem, detail: problem.rawValue))
    }

    /// Records a setup step that isn't a screen of its own.
    func record(_ step: UsageEvent.SetupStep) {
        PurchaseAttribution.shared.record(UsageEvent(.setup, detail: step.rawValue))
    }
}

extension OnboardingModel.Step {
    /// The setup step this is, for usage measurement; `nil` for passing states.
    var usageStep: UsageEvent.SetupStep? {
        switch self {
        case .welcome: .welcome
        case .choosingKind, .connecting, .waitingForLocalNetwork: nil
        case .linking: .plexLink
        case .choosingServer: .plexServers
        case .findingJellyfin: .jellyfinFind
        case .enteringJellyfinAddress, .offeringPlainHTTP: .jellyfinAddress
        case .jellyfinSignIn: .jellyfinSignIn
        case .choosingLibraries: .libraries
        case .failed: .failed
        }
    }
}
