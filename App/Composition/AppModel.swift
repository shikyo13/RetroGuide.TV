import Foundation
import Observation
import OSLog
import RetroGuideKit

/// Root application state: the channel lineup, preferences and the tuner.
/// Servers and their libraries are managed by ``ServerLibrary``.
@MainActor
@Observable
final class AppModel {
    enum Phase: Equatable {
        case launching
        case onboarding
        case indexing(LibraryLoadProgress)
        case ready
        case failed(String)
    }

    private enum Refresh {
        static let titleEditDelay: Duration = .milliseconds(180)
        /// Re-index automatically in the background when the cache is older than this.
        static let staleAfter: TimeInterval = 6 * ScheduleConstants.secondsPerHour
        /// How often server reachability is re-checked while the app is open.
        static let healthCheckInterval: Duration = .seconds(10 * 60)
        /// While a channel waits for its offline server, look again this often,
        /// so it comes back on soon after the server does.
        static let offlineRecheckInterval: Duration = .seconds(30)
    }

    private enum Lifecycle {
        /// How long the app can be in the background before the stream is
        /// released. Pulling Notification Center all the way down counts as
        /// the background on iPhone: a glance at it keeps the channel on.
        static let backgroundGrace: Duration = .seconds(20)
    }

    private(set) var isManagingStartup = false

    private(set) var phase: Phase = .launching

    /// Loading channels failed with nothing to show: says so, and records why.
    func failLoading(_ message: String, reason: UsageEvent.FailureReason) {
        let failed = Phase.failed(message)
        guard phase != failed else { return }
        recordUsage(.libraryFailed, detail: reason.rawValue)
        endFullScreenLoad(reason == .cancelled ? .cancelled : .failed)
        phase = failed
    }
    private(set) var lineup: [Channel] = []
    /// True while channel schedules are being rebuilt (seconds with a large library).
    var isRebuildingLineup: Bool { pendingLineupRebuilds > .zero }
    private var pendingLineupRebuilds = 0
    /// Bumped by every index or lineup rebuild (and sign-out), so a slow
    /// rebuild that finishes after a newer one doesn't overwrite it.
    private var indexGeneration = 0
    private var lineupGeneration = 0
    /// Bumped on sign-out and server removal: work started before (a library
    /// download, a rebuild) must not publish into the new session.
    private var sessionGeneration = 0
    /// A refresh was asked for while one was running (settings changed,
    /// a server was added): run another with the latest settings after.
    @ObservationIgnored private var refreshPending = false
    @ObservationIgnored private var refreshWork: Task<Void, Never>?
    /// The full-screen channel load under way, for ``UsageEvent/Name/libraryLoad``.
    @ObservationIgnored var fullScreenLoad: (kind: UsageEvent.LoadKind, started: ContinuousClock.Instant)?
    /// The lineup build in progress, and whether another was asked for
    /// meanwhile: builds run one at a time, and the next one uses the latest
    /// settings, however many changes came in.
    @ObservationIgnored private var lineupBuild: Task<Void, Never>?
    @ObservationIgnored private var lineupBuildPending = false
    @ObservationIgnored private var searchIndexBuild: Task<Void, Never>?
    @ObservationIgnored private var isSessionStarted = false
    /// Bumped whenever a new lineup is published, so open views can refresh.
    private(set) var lineupRevision = 0
    private(set) var libraryIndex = LibraryIndex.empty
    private var automaticLibraryIndex: LibraryIndex?
    private(set) var isRefreshing = false
    private(set) var lastRefreshed: Date?
    private(set) var refreshError: String?
    var regularCustomization: LineupCustomization
    var libraryChannelFilters: [String: ChannelRule]
    @ObservationIgnored var filterRebuild: Task<Void, Never>?
    @ObservationIgnored private var titleRebuild: Task<Void, Never>?
    @ObservationIgnored var pendingLibraryReload = false
    let settingsSync: CloudSettingsSync
    @ObservationIgnored var isApplyingSyncedSettings = false
    @ObservationIgnored var syncedSettingsRefresh: Task<Void, Never>?
    var customization: LineupCustomization {
        parentalControls.policy.activeCustomization(regular: regularCustomization)
    }
    private(set) var searchIndex = ProgramSearchIndex.empty {
        didSet { searchRevision += 1 }
    }
    /// Changes whenever ``searchIndex`` is replaced, so open searches rerun.
    private(set) var searchRevision = 0

    let commercialLibrary = CommercialLibrary()
    @ObservationIgnored private var commercialLoad: Task<Void, Never>?

    var preferences: UserPreferences {
        didSet { preferencesChanged(from: oldValue) }
    }

    var viewing: ViewingPreferences {
        didSet {
            store.viewing = viewing
            updatePersonalChannels()
            if oldValue.favoriteIDs != viewing.favoriteIDs { recordSettingsChange() }
        }
    }
    let parentalControls: ParentalControls
    private(set) var isApplyingParentalControls = false
    private var parentalAllowedItemIDs: Set<String> = []

    let sleepTimer = SleepTimer()
    @ObservationIgnored let watchTime = WatchTimeCounter()
    let reminders = ProgramReminders()

    let tuner: Tuner
    /// Saves audio and subtitle choices to the servers in the background.
    let trackSync: TrackSync
    @ObservationIgnored private let cloudTrackRules = CloudTrackRulesStore()
    @ObservationIgnored private let whatsOnWidget = WhatsOnWidgetWriter()
    let servers: ServerLibrary
    @ObservationIgnored private var nowPlaying: NowPlayingPublisher?
    let pro = ProStore()
    let identities: ServerIdentities

    @ObservationIgnored let store: PreferencesStore
    @ObservationIgnored private let engine = LineupEngine()
    @ObservationIgnored private var healthTask: Task<Void, Never>?
    @ObservationIgnored private var offlineRecheck: Task<Void, Never>?
    /// When the app went to the background, and the release of the stream
    /// waiting out ``Lifecycle/backgroundGrace``.
    @ObservationIgnored private var backgroundedAt: ContinuousClock.Instant?
    @ObservationIgnored private var backgroundRelease: Task<Void, Never>?
    @ObservationIgnored private(set) var isInBackground = false
    @ObservationIgnored private var isRecheckingServers = false
    @ObservationIgnored private let networkMonitor = NetworkChangeMonitor()
    /// The channel to return to once a slower server brings it into the lineup,
    /// and the tune it replaced (so we don't override a channel the viewer chose).
    @ObservationIgnored private var pendingResume: (channelID: String, viewerTuneCount: Int)?
    #if os(tvOS)
    @ObservationIgnored private let displayMode = DisplayModeController()
    #endif

    init(store: PreferencesStore = PreferencesStore(), snapshotStore: LibrarySnapshotStore = LibrarySnapshotStore(), parentalControls: ParentalControls = ParentalControls()) {
        self.parentalControls = parentalControls
        self.store = store
        self.settingsSync = CloudSettingsSync(defaults: store.defaults)
        self.preferences = store.preferences
        self.regularCustomization = store.customization
        self.libraryChannelFilters = store.libraryChannelFilters
        self.viewing = store.viewing
        let identities = ServerIdentities(installIdentifier: store.plexClientIdentifier)
        self.identities = identities
        let servers = ServerLibrary(store: store, snapshotStore: snapshotStore, keychain: KeychainStore(), identities: identities)
        self.servers = servers
        self.tuner = Tuner(engineKind: store.preferences.playerEngine) { [servers] serverID in
            servers.client(for: serverID)
        }
        self.trackSync = TrackSync { [servers] serverID in
            servers.client(for: serverID)
        }
        tuner.playbackAllowed = { [weak self] item in
            guard let self else { return false }
            return !isApplyingParentalControls && (!parentalControls.policy.isEnabled || parentalAllowedItemIDs.contains(item.id))
        }
        tuner.commercialAllowed = { [weak self] item in
            guard let self else { return false }
            return preferences.commercials.isEnabled && preferences.commercials.libraryIDs.contains(item.libraryID)
                && !isApplyingParentalControls && commercialLibrary.allowedIDs.contains(item.id)
        }
        tuner.onChannelChanged = { [weak self] channelID in
            self?.store.lastChannelID = channelID
            self?.sleepTimer.resumeWatching()
            self?.viewing.remember(channelID)
            self?.updateWhatsOnWidget()
        }
        tuner.onServerTrouble = { [weak self] _ in
            Task { await self?.recheckServers() }
        }
        tuner.onNoSignal = { [weak self] reason in
            self?.recordUsage(.playbackFailed, detail: reason.rawValue)
            self?.recordPlayerUsage(.playerFailed, reason)
        }
        tuner.stallWatch.onStalled = { [weak self] location in
            self?.recordStall(at: location)
        }
        // A stream cut off mid-program stopped to load too, just for longer.
        tuner.onStreamCutOff = { [weak self] location in
            self?.recordStall(at: location)
        }
        tuner.onTuned = { [weak self] elapsed in
            self?.recordPlayerUsage(.tuneTime, UsageEvent.TuneTime(seconds: elapsed))
        }
        tuner.onVideoFormatChanged = { [weak self] in
            self?.updateDisplayMode()
        }
        tuner.onPictureInPictureClosed = { [weak self] in
            self?.pictureInPictureClosed()
        }
        nowPlaying = NowPlayingPublisher(actions: .init(
            isInSight: { [weak self] in self?.tuner.visibility.allowsPlayback ?? false },
            play: { [weak self] in self?.tuner.resume() },
            pause: { [weak self] in self?.tuner.suspend() },
            channelUp: { [weak self] in self?.tuner.channelUp() },
            channelDown: { [weak self] in self?.tuner.channelDown() }
        ))
        tuner.onSignalChanged = { [weak self] in
            guard let self else { return }
            #if os(iOS)
            noteSignal()
            #endif
            // Off and out of sight there is nothing to go on with from the lock screen or headphones.
            let isShown = tuner.signal != .off || tuner.visibility.allowsPlayback
            nowPlaying?.update(channel: isShown ? tuner.channel : nil, program: tuner.program, isPlaying: tuner.signal == .live, independentPosition: tuner.independentPlaybackPosition)
            if tuner.signal == .live { recordWatching() }
            countWatchTime()
        }
        tuner.languagePreferences = store.languagePreferences
        // Carry over the previous iCloud rules once. All subsequent cloud
        // changes use the explicit iCloud Sync setting.
        let rules = settingsSync.hasMigratedTrackRules ? store.trackRules : (cloudTrackRules.rules ?? store.trackRules)
        store.trackRules = rules
        settingsSync.finishTrackRulesMigration()
        tuner.replaceTrackRules(rules)
        tuner.onTrackRulesChanged = { [weak self] rules, item, scope in
            self?.trackRulesChanged(rules, on: item, scope: scope)
        }
        tuner.restoreShowSubtitleOffsets(store.showSubtitleOffsets)
        tuner.onShowSubtitleOffsetsChanged = { [weak self] offsets in
            self?.store.showSubtitleOffsets = offsets
            self?.recordSettingsChange()
        }
        trackSync.setCurrent(rules: rules, preferences: store.languagePreferences)
        configureSettingsSync()
        reminders.onOpen = { [weak self] id in
            if let url = WhatsOnStore.url(forChannel: id) { self?.open(url) }
        }
        sleepTimer.onExpire = { [weak self] in
            self?.tuner.stopWatching()
        }
    }

    /// Applies one saved policy without changing the normal server or channel configuration.
    func applyParentalControls(_ policy: ParentalPolicy, newPIN: String? = nil) async -> Bool {
        let policy = policy.hasTitleSelections ? policy.resolvingTitles(in: ParentalTitleCatalog(snapshots: servers.knownSnapshots)) : policy
        guard !isApplyingParentalControls, parentalControls.save(policy, newPIN: newPIN) else { return false }
        recordSettingsChange()
        isApplyingParentalControls = true
        indexGeneration += 1
        lineupGeneration += 1
        searchIndexBuild?.cancel()
        searchIndex = .empty
        tuner.stopWatching()
        tuner.powerOff()
        tuner.setChannels([], whenEmpty: emptyLineupReason)
        parentalAllowedItemIDs = []
        lineup = []
        libraryIndex = .empty
        automaticLibraryIndex = nil
        lineupRevision += 1
        if policy.isEnabled {
            let allowedIDs = Set(policy.filtering(servers.activeSnapshots).flatMap { $0.items.map(\.id) })
            reminders.restrict(to: allowedIDs)
        }
        await whatsOnWidget.clearAndWait()
        await rebuildIndexAndLineup()
        isApplyingParentalControls = false
        parentalControls.endAuthorization()
        if phase == .ready { turnOn() }
        return true
    }

    // MARK: - Derived state

    var visibleChannels: [Channel] {
        lineup.filter { !$0.isHidden }
    }

    var browsingChannels: [Channel] {
        pro.isPro && viewing.favoritesOnly ? visibleChannels.filter(viewing.isFavorite) : visibleChannels
    }

    func proAccessChanged() {
        guard !libraryIndex.items.isEmpty || phase == .ready else { return }
        updatePersonalChannels()
        // Purchase status changes personal features; the schedule inputs stay
        // the same. Rebuilding here duplicated the entire lineup at startup.
        if phase == .ready && pro.hasLoaded {
            refreshSyncedReminders()
            reminders.reconcile(channels: visibleChannels)
        }
    }

    func updatePersonalChannels() {
        tuner.surfChannelIDs = pro.isPro && viewing.favoritesOnly ? Set(browsingChannels.map(\.id)) : nil
        updateWhatsOnWidget()
    }

    /// `channel` as it is in the current lineup (results can outlive a rebuild),
    /// or nil once it's gone.
    func currentChannel(_ channel: Channel) -> Channel? {
        lineup.first { $0.isIdentified(by: channel.id) }
    }

    /// The chosen theme, or Classic Cable when a Pro theme is chosen without Pro.
    var theme: Theme {
        let chosen = preferences.themeID
        return ThemeCatalog.theme(for: chosen.isIncludedFree || pro.isPro ? chosen : .classicCable)
    }

    /// The theme for the app icon and widget, once Pro is known: until then
    /// a Pro theme would read as Classic Cable and flip the icon twice.
    var homeScreenTheme: ThemeID? {
        pro.hasLoaded ? theme.id : nil
    }

    func applyHomeScreenTheme() {
        guard pro.hasLoaded else { return }
        HomeScreenTheme.apply(theme)
        #if os(tvOS)
        if phase == .ready { updateWhatsOnWidget() }
        #endif
    }

    var artworkResolver: ArtworkResolver {
        servers.artworkResolver
    }

    func previewItems(for rule: ChannelRule) -> [MediaItem] {
        engine.preview(rule: rule, in: libraryIndex)
    }

    // MARK: - Launch

    func start() async {
        guard phase == .launching else { return }
        defer { settingsSync.applyLatest() }
        #if DEBUG
        await DebugBootstrap.seedAccountIfRequested(store: store, keychain: KeychainStore(), identities: identities)
        if DebugLaunchOptions.probesAudio {
            AudioRouteProbe.run()
            Task {
                try? await Task.sleep(for: AudioRouteProbe.playbackCheckDelay)
                AudioRouteProbe.recordPlaybackState()
            }
        }
        // The bootstrap may have reset stored settings.
        preferences = store.preferences
        regularCustomization = store.customization
        libraryChannelFilters = store.libraryChannelFilters
        #endif
        let restoreSession = sessionGeneration
        await servers.restore()
        guard restoreSession == sessionGeneration else { return }
        seedSharedSelections()
        recordActiveWithLoadedServers()
        settingsSync.startIfEnabled()
        if tuner.languagePreferences == nil {
            tuner.languagePreferences = servers.provisionalLanguagePreferences
        }
        Task { await pro.start() }
        Task { await refreshLanguagePreferences() }
        guard servers.hasServers else {
            phase = .onboarding
            return
        }
        if store.startupIncomplete {
            // The last load was cut short, usually because the app was closed or
            // stopped in the background during a long first load: try once more
            // by itself. Twice in a row may be a crash, so then ask.
            guard !store.startupRetried else {
                failLoading(String(localized: "The previous startup did not finish. You can change libraries or remove a server before trying again."), reason: .interrupted)
                return
            }
            store.startupRetried = true
        }
        store.startupIncomplete = true
        startConnectedSession()
        let startupSession = sessionGeneration
        // Starts from whatever libraries are saved, even if not every
        // server's is: a missing one loads in the background.
        if let cachedAt = servers.oldestCachedRefresh {
            lastRefreshed = cachedAt
            await rebuildIndexAndLineup()
            guard startupSession == sessionGeneration else { return }
            store.startupIncomplete = false
            phase = .ready
            turnOn()
            // Find each server's current address before refreshing from it,
            // in case the network changed since the last session.
            await refreshConnections()
            if !servers.isFullyCached || Date.now.timeIntervalSince(cachedAt) > Refresh.staleAfter {
                await refreshLibrary()
            }
        } else {
            await refreshLibrary()
            await refreshConnections()
        }
    }

    // MARK: - Foreground and background

    /// Releases the stream once the app has stayed in the background past
    /// the grace period (or when it comes back, if it was suspended meanwhile).
    /// Picture in Picture keeps the channel on however long the app is away.
    func enteredBackground() {
        #if os(iOS)
        notePlayback(.background)
        #endif
        parentalControls.endAuthorization()
        isInBackground = true
        // The app may be closed from here: count the playing time so far, and
        // stop the clock unless Picture in Picture keeps the channel on.
        countWatchTime()
        updateWhatsOnWidget()
        whatsOnWidget.reloadForHomeScreen()
        guard !tuner.isPictureInPictureActive else { return }
        backgroundedAt = .now
        backgroundRelease?.cancel()
        // Out of sight and not in Picture in Picture: hold the stream rather
        // than play sound to a picture that can't be drawn.
        guard tuner.leavesSight() else { return }
        backgroundRelease = Task { [weak self] in
            try? await Task.sleep(for: Lifecycle.backgroundGrace)
            guard !Task.isCancelled, let self, !tuner.isPictureInPictureActive else { return }
            tuner.suspend()
        }
    }

    /// Back from the background: the stream carries on after a short time
    /// away, and rejoins live after a longer one.
    func becameActive(resumePlayback: Bool = true) {
        #if os(iOS)
        notePlayback(.foreground)
        #endif
        // Restart the clock for a stream that carries on without changing signal.
        defer { countWatchTime() }
        recordActive()
        if settingsSync.isEnabled { settingsSync.retry() }
        isInBackground = false
        // Back in the app: the channel carries on full screen, not twice.
        tuner.closePictureInPicture()
        backgroundRelease?.cancel()
        backgroundRelease = nil
        if let backgroundedAt, ContinuousClock.now - backgroundedAt >= Lifecycle.backgroundGrace {
            tuner.suspend()
        }
        backgroundedAt = nil
        guard phase == .ready else { return }
        #if os(tvOS)
        // Home-screen artwork is discardable; restore files purged while the app was away.
        updateWhatsOnWidget(forceRefresh: true)
        #endif
        reminders.check()
        sleepTimer.checkDeadline()
        if resumePlayback, !sleepTimer.didExpire {
            tuner.continueStream()
            tuner.resume()
            tuneInIfNeeded()
        }
        Task { await refreshConnections() }
    }

    /// Opens a link to the app: `retroguide://channel?id=…` (the What's On
    /// widget) tunes that channel, now or once the lineup is ready.
    func open(_ url: URL) {
        guard let id = WhatsOnStore.channelID(from: url) else { return }
        store.lastChannelID = id
        if let channel = tuner.channel(withID: id) {
            tuner.tune(to: channel)
        }
    }

    /// Saves what's on for the widget: the channel being watched (or
    /// watched last), then the channels after it in the guide.
    private func updateWhatsOnWidget(forceRefresh: Bool = false) {
        let channels = visibleChannels.sorted { $0.number < $1.number }
        guard !channels.isEmpty else { whatsOnWidget.clear(); return }
        let lastID = tuner.channel?.id ?? store.lastChannelID
        let start = channels.firstIndex { channel in lastID.map(channel.isIdentified(by:)) ?? false } ?? .zero
        var selected = Array(channels[start...] + channels[..<start])
        var pinned = false
        #if os(tvOS)
        if pro.isPro && viewing.topShelfFavorites {
            selected = channels.filter(viewing.isFavorite)
        } else {
            let recent = viewing.recentChannelIDs.compactMap { id in channels.first { $0.isIdentified(by: id) } }
            selected = recent + channels.filter { channel in !recent.contains { $0.id == channel.id } }
        }
        #else
        if pro.isPro {
            switch viewing.widgetSource {
            case .recent: break
            case .favorites: selected = channels.filter(viewing.isFavorite)
            case .selected: selected = channels.filter { channel in viewing.widgetChannelIDs.contains(where: channel.isIdentified) }
            case .pinned:
                selected = channels.filter { $0.isIdentified(by: viewing.pinnedChannelID ?? "") }
                pinned = true
            }
        }
        #endif
        #if os(tvOS)
        let topShelfTheme = theme.id.rawValue
        #else
        let topShelfTheme: String? = nil
        #endif
        whatsOnWidget.update(channels: selected, artworkResolver: servers.artworkResolver, pinned: pinned, forceRefresh: forceRefresh, themeID: topShelfTheme)
    }

    /// The Picture in Picture window closed while the app was away: the
    /// viewer has stopped watching, so the stream goes.
    private func pictureInPictureClosed() {
        guard isInBackground else { return }
        tuner.suspend()
    }

    /// Re-checks server addresses right away, e.g. when the app comes back to the
    /// foreground on a different network, instead of waiting for playback to fail.
    func refreshConnections() async {
        guard phase == .ready else { return }
        await recheckServers()
    }

    func cancelStartup() {
        isManagingStartup = true
        refreshWork?.cancel()
        sessionGeneration += 1
        indexGeneration += 1
        lineupGeneration += 1
        refreshPending = false
        lineupBuildPending = false
        healthTask?.cancel()
        networkMonitor.stop()
        isSessionStarted = false
        failLoading(String(localized: "Channel loading was cancelled. Your saved servers and library selections have not changed."), reason: .cancelled)
    }

    func manageStartup() {
        if !isManagingStartup { cancelStartup() }
    }

    func retryAfterFailure() async {
        if let refreshWork { await refreshWork.value }
        isManagingStartup = false
        store.startupIncomplete = false
        phase = .launching
        await start()
    }

    // MARK: - Servers

    /// Set when a server couldn't be added because its sign-in couldn't be saved.
    var serverNotSaved: String?

    static let serverNotSavedMessage = String(localized: "This device couldn't save the server's sign-in, so the server wasn't added. Try adding it again.")

    func completeInitialSetup(_ selections: [OnboardingModel.PendingServer]) async {
        guard !parentalControls.needsAuthorization else { return }
        guard !selections.isEmpty else { return }
        guard selections.count == 1 || pro.access.canAddServer(connectedCount: selections.count - 1) else { return }
        for selection in selections {
            guard servers.add(selection.account, token: selection.token, accountToken: selection.accountToken) else {
                phase = .failed(Self.serverNotSavedMessage)
                return
            }
            recordUsage(.serverConnected, detail: selection.account.kind.rawValue)
        }
        seedSharedSelections()
        recordSettingsChange()
        if tuner.languagePreferences == nil {
            tuner.languagePreferences = servers.provisionalLanguagePreferences
        }
        startConnectedSession()
        await refreshLibrary()
    }

    /// Adds a server chosen during onboarding or from Settings, then indexes it.
    func addServer(_ account: ServerAccount, token: String, accountToken: String?) async {
        guard !parentalControls.needsAuthorization else { return }
        guard servers.add(account, token: token, accountToken: accountToken) else {
            serverNotSaved = Self.serverNotSavedMessage
            return
        }
        recordUsage(.serverConnected, detail: account.kind.rawValue)
        seedSharedSelections()
        recordSettingsChange()
        if tuner.languagePreferences == nil {
            tuner.languagePreferences = servers.provisionalLanguagePreferences
        }
        guard !isManagingStartup else { return }
        startConnectedSession()
        await refreshLibrary()
    }

    func removeServer(id: String) async {
        guard !parentalControls.needsAuthorization else { return }
        sessionGeneration += 1
        servers.remove(serverID: id)
        guard servers.hasServers else {
            signOut()
            return
        }
        guard !isManagingStartup else { return }
        await rebuildIndexAndLineup()
    }

    /// Applies a server's quality/buffering settings and rejoins the current channel.
    func updatePlayback(_ playback: ServerPlaybackSettings, serverID: String) async {
        guard !parentalControls.needsAuthorization else { return }
        let qualityChanged = servers.qualityByServer[serverID] != playback.quality
        servers.setPlayback(playback, serverID: serverID)
        // Quality decides which copy of each item plays (and so the library
        // index); buffering only affects the stream.
        if qualityChanged {
            await rebuildIndexAndLineup()
        }
        if let channel = tuner.channel {
            tuner.tune(to: channel, isAutomatic: true)
        }
    }

    /// Changes how a server is connected to and re-tunes onto the new address.
    func updateConnection(_ connection: ServerConnectionSettings, serverID: String) async {
        guard !parentalControls.needsAuthorization else { return }
        await servers.setConnection(connection, serverID: serverID)
        refreshError = offlineServersMessage
        await rebuildIndexAndLineup()
        if let channel = tuner.channel {
            tuner.tune(to: channel, isAutomatic: true)
        }
    }

    func setJellyfinAddresses(home: String, away: String, allowsUnencrypted: Bool, serverID: String) async -> ServerLibrary.JellyfinAddressesResult {
        guard !parentalControls.needsAuthorization else { return ServerLibrary.JellyfinAddressesResult() }
        let result = await servers.setJellyfinAddresses(home: home, away: away, allowsUnencrypted: allowsUnencrypted, serverID: serverID)
        guard result.saved else { return result }
        refreshError = offlineServersMessage
        await rebuildIndexAndLineup()
        if let channel = tuner.channel {
            tuner.tune(to: channel, isAutomatic: true)
        }
        return result
    }

    func signOut() {
        guard !parentalControls.needsAuthorization else { return }
        settingsSync.disconnectLocalSetup()
        syncedSettingsRefresh?.cancel()
        isManagingStartup = false
        store.startupIncomplete = false
        fullScreenLoad = nil
        sessionGeneration += 1
        refreshPending = false
        isSessionStarted = false
        networkMonitor.stop()
        whatsOnWidget.clear()
        healthTask?.cancel()
        reminders.clear()
        sleepTimer.cancel()
        tuner.powerOff()
        trackSync.cancelAll()
        tuner.replaceTrackRules(TrackRules())
        servers.removeAll()
        store.resetAll()
        indexGeneration += 1
        lineupGeneration += 1
        lineup = []
        lineupRevision += 1
        libraryIndex = .empty
        automaticLibraryIndex = nil
        searchIndex = .empty
        regularCustomization = LineupCustomization()
        libraryChannelFilters = [:]
        filterRebuild?.cancel()
        titleRebuild?.cancel()
        pendingLibraryReload = false
        preferences = UserPreferences()
        viewing = ViewingPreferences()
        #if os(tvOS)
        displayMode.reset()
        #endif
        phase = .onboarding
    }

    // MARK: - Library

    /// Re-indexes every server. Shows full-screen progress only when there is
    /// nothing to watch yet; otherwise refreshes quietly.
    func refreshLibrary() async {
        guard !isManagingStartup else { return }
        guard !isRefreshing else {
            refreshPending = true
            return
        }
        isRefreshing = true
        defer {
            isRefreshing = false
            settingsSync.applyLatest()
        }
        repeat {
            refreshPending = false
            let work = Task { await refreshLibraryOnce() }
            refreshWork = work
            await work.value
            refreshWork = nil
        } while refreshPending && !isManagingStartup
    }

    private func refreshLibraryOnce() async {
        let session = sessionGeneration
        guard servers.hasServers else { return }
        refreshError = nil
        let showsProgress = lineup.isEmpty
        if showsProgress {
            store.startupIncomplete = true
            phase = .indexing(LibraryLoadProgress(fraction: .zero, message: String(localized: "Connecting…")))
            beginFullScreenLoad()
        }
        do {
            let hadFailures = try await servers.refreshAll(
                publishesFirstServer: showsProgress,
                progress: { [weak self] progress in
                    guard let self, session == sessionGeneration, showsProgress, phase != .ready else { return }
                    phase = .indexing(progress)
                },
                onServerReady: { [weak self] in
                    // Publish the completed download set together, after channel construction.
                    guard let self, session == sessionGeneration else { return }
                    await rebuildIndexAndLineup()
                    guard session == sessionGeneration else { return }
                    goOnAir()
                }
            )
            // Signed out or a server removed meanwhile: nothing here applies.
            guard session == sessionGeneration else { return }
            lastRefreshed = .now
            await refreshLanguagePreferences()
            refreshError = offlineServersMessage
            if hadFailures {
                await rebuildIndexAndLineup()
            }
        } catch {
            guard session == sessionGeneration else { return }
            refreshError = error.localizedDescription
            if showsProgress {
                failLoading(error.localizedDescription, reason: UsageEvent.FailureReason(error))
            }
        }
    }

    /// Why nothing is on when the lineup is empty. A server that's offline comes
    /// first: its channels are back as soon as it answers.
    private var emptyLineupReason: Tuner.EmptyLineupReason {
        guard offlineServersMessage == nil, !servers.activeSnapshots.isEmpty else { return .serversOffline }
        // With channels that are only hidden, the filters aren't why.
        let filtersLeaveNothing = lineup.isEmpty && !libraryChannelFilters.isEmpty
        return .nothingToShow(message: filtersLeaveNothing
            ? String(localized: "Check your library filters in Settings.")
            : String(localized: "No channels here yet."))
    }

    private var offlineServersMessage: String? {
        let offline = servers.accounts.filter { servers.status[$0.id] == .offline }.map(\.name)
        return offline.isEmpty ? nil : String(localized: "Offline: \(offline.formatted(.list(type: .and, width: .narrow)))")
    }

    // MARK: - Reachability

    /// Health checks and network-change handling for a signed-in session,
    /// started once whether the viewer signed in just now or before.
    private func startConnectedSession() {
        guard !isSessionStarted else { return }
        isSessionStarted = true
        startHealthChecks()
        networkMonitor.start { [weak self] in
            Task { await self?.refreshConnections() }
        }
    }

    private func startHealthChecks() {
        healthTask?.cancel()
        healthTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Refresh.healthCheckInterval)
                guard !Task.isCancelled else { return }
                self?.updateWhatsOnWidget()
                self?.markDayWhileOpen()
                await self?.recheckServers()
            }
        }
    }

    /// Re-probes servers; if one went offline or came back, the lineup is rebuilt
    /// so channels only air content that can actually play.
    private func recheckServers() async {
        guard !isRecheckingServers else { return }
        isRecheckingServers = true
        defer {
            isRecheckingServers = false
            scheduleOfflineRecheck()
        }
        guard await servers.checkReachability() else { return }
        refreshError = offlineServersMessage
        await rebuildIndexAndLineup()
    }

    /// Checks again soon while the screen says the server isn't connected.
    private func scheduleOfflineRecheck() {
        offlineRecheck?.cancel()
        guard tuner.isWaitingForServer else { return }
        offlineRecheck = Task { [weak self] in
            try? await Task.sleep(for: Refresh.offlineRecheckInterval)
            guard !Task.isCancelled else { return }
            await self?.recheckServers()
        }
    }

    // MARK: - Lineup

    @discardableResult
    func updateCustomization(coalescingTitleEdits: Bool = false, _ change: (inout LineupCustomization) -> Void) -> Bool {
        guard !parentalControls.needsAuthorization else { return false }
        var updated = customization
        change(&updated)
        if parentalControls.policy.isEnabled && parentalControls.policy.usesCustomLineup {
            var policy = parentalControls.policy
            policy.channelCustomization = updated
            guard parentalControls.save(policy) else { return false }
        } else {
            regularCustomization = updated
            store.customization = updated
        }
        recordSettingsChange()
        titleRebuild?.cancel()
        if coalescingTitleEdits {
            titleRebuild = Task { [weak self] in
                do { try await Task.sleep(for: Refresh.titleEditDelay) } catch { return }
                await self?.rebuildLineup()
            }
        } else {
            Task { [weak self] in await self?.rebuildLineup() }
        }
        return true
    }

    func setHidden(_ isHidden: Bool, channelID: String) {
        let formerIDs = lineup.first { $0.id == channelID }?.formerIDs ?? []
        updateCustomization { customization in
            if isHidden {
                customization.hiddenChannelIDs.insert(channelID)
            } else {
                // A channel hidden under an earlier id is shown again too.
                customization.hiddenChannelIDs.remove(channelID)
                customization.hiddenChannelIDs.subtract(formerIDs)
            }
        }
    }

    func setSource(_ source: ChannelSource, enabled: Bool) {
        updateCustomization { customization in
            if enabled {
                customization.disabledSources.remove(source)
            } else {
                customization.disabledSources.insert(source)
            }
        }
    }

    func setOrdering(_ ordering: ScheduleOrdering, for definition: ChannelDefinition) {
        updateCustomization { customization in
            if let index = customization.customChannels.firstIndex(where: { $0.id == definition.id }) {
                customization.customChannels[index].ordering = ordering
            } else {
                customization.orderingOverrides[definition.id] = ordering
            }
        }
    }

    /// Takes a show (or movie) off one channel; it stays on every other channel.
    @discardableResult
    func removeTitle(showID: String, fromChannel channelID: String) -> Bool {
        guard pro.access.canRemoveFromChannels,
              let channel = lineup.first(where: { $0.id == channelID }),
              channel.definition.source != .series,
              // The saved choices decide, not the lineup: it still lacks a title
              // that was put back a moment ago, until the rebuild finishes.
              !customization.removals(for: channel.definition).contains(showID) else { return false }
        return updateCustomization(coalescingTitleEdits: true) {
            $0.removedTitles[channelID, default: []].insert(showID)
        }
    }

    /// Puts a show removed from a channel back on it.
    func restoreTitle(showID: String, on definition: ChannelDefinition) {
        updateCustomization(coalescingTitleEdits: true) { $0.restore(showID, on: definition) }
    }

    func restoreTitle(showID: String, toChannel channelID: String) {
        updateCustomization(coalescingTitleEdits: true) { customization in
            customization.removedTitles[channelID]?.remove(showID)
            if customization.removedTitles[channelID]?.isEmpty == true {
                customization.removedTitles[channelID] = nil
            }
        }
    }

    /// The display name of a show or movie in the library, by ``MediaItem/showID``.
    func titleName(showID: String) -> String? {
        libraryIndex.items.first { $0.showID == showID }?.headline
    }

    /// Keeps a changed choice on this device, in iCloud for the viewer's other
    /// devices, and on the servers for every app signed in to the account.
    private func trackRulesChanged(_ rules: TrackRules, on item: MediaItem, scope: TrackScope) {
        store.trackRules = rules
        recordSettingsChange()
        trackSync.save(rules, around: item, scope: scope, among: libraryIndex.items, preferences: store.languagePreferences)
    }

    func setSimulcastLimit(_ limit: SimulcastLimit) {
        updateCustomization { $0.simulcastLimit = limit }
    }

    /// Puts every channel on one schedule order (`nil`: each channel's built-in order).
    func setOrderingForAllChannels(_ ordering: ScheduleOrdering?) {
        updateCustomization { $0.setOrderingForAllChannels(ordering) }
    }

    /// Adds a new custom channel or replaces an existing one with the same id.
    func saveCustomChannel(_ definition: ChannelDefinition) {
        updateCustomization { customization in
            if let index = customization.customChannels.firstIndex(where: { $0.id == definition.id }) {
                var updated = definition
                updated.number = customization.customChannels[index].number
                customization.customChannels[index] = updated
            } else {
                customization.customChannels.append(definition)
            }
        }
    }

    func saveCustomChannelOrder(_ draft: CustomChannelOrderDraft) -> Bool {
        guard let order = draft.change(in: customization) else { return true }
        return updateCustomization { $0.customChannelOrder = order }
    }

    func deleteCustomChannel(id: String) {
        updateCustomization { customization in
            customization.customChannels.removeAll { $0.id == id }
            customization.hiddenChannelIDs.remove(id)
        }
    }

    func rebuildIndexAndLineup() async {
        guard !isManagingStartup else { return }
        indexGeneration += 1
        let generation = indexGeneration
        await commercialLibrary.load(settings: preferences.commercials, servers: servers)
        guard generation == indexGeneration, !Task.isCancelled else { return }
        if parentalControls.policy.hasTitleSelections {
            parentalControls.refreshTitleMatches(in: ParentalTitleCatalog(snapshots: servers.knownSnapshots))
        }
        let policy = parentalControls.policy
        commercialLibrary.apply(policy: policy, servers: servers)
        let sourceIDs = preferences.commercials.libraryIDs
        let regularSnapshots = servers.activeSnapshots.map { snapshot in
            LibrarySnapshot(serverID: snapshot.serverID, serverName: snapshot.serverName,
                libraries: snapshot.libraries.filter { !sourceIDs.contains($0.id) },
                items: snapshot.items.filter { !sourceIDs.contains($0.libraryID) }, refreshedAt: snapshot.refreshedAt)
        }
        let snapshots = policy.filtering(regularSnapshots)
        let allowedIDs = policy.isEnabled ? Set(snapshots.flatMap { $0.items.map(\.id) }) : []
        let savedFilters = libraryChannelFilters
        let accountsByID = Dictionary(uniqueKeysWithValues: servers.accounts.map { ($0.id, $0) })
        var automaticFilters: [String: [String: ChannelRule]] = [:]
        for snapshot in snapshots {
            guard let account = accountsByID[snapshot.serverID] else { continue }
            for library in snapshot.libraries {
                if let rule = savedFilters[Self.libraryFilterKey(library.id, account: account)] {
                    automaticFilters[snapshot.serverID, default: [:]][library.id] = rule
                }
            }
        }
        let indexes = await engine.makeIndexes(from: snapshots, quality: servers.qualityByServer, automaticFilters: automaticFilters)
        guard generation == indexGeneration else { return }
        parentalAllowedItemIDs = allowedIDs
        tuner.enforcePlaybackAccess()
        if policy.isEnabled { reminders.restrict(to: allowedIDs) }
        libraryIndex = indexes.full
        automaticLibraryIndex = indexes.automatic
        await rebuildLineup()
        #if DEBUG
        let perServer = snapshots.map { "\($0.serverName)=\($0.items.count)" }.joined(separator: " ")
        Logger(subsystem: AppIdentity.bundleIdentifier, category: "library")
            .notice("index: \(perServer, privacy: .public) merged=\(self.libraryIndex.items.count) channels=\(self.lineup.count)")
        #endif
    }

    /// Rebuilds the lineup with the current settings. A request while a build
    /// runs waits for one more build after it, which uses the latest settings.
    private func rebuildLineup() async {
        if let running = lineupBuild {
            lineupBuildPending = true
            await running.value
            return
        }
        let build = Task { [weak self] in
            guard let self else { return }
            repeat {
                lineupBuildPending = false
                await rebuildLineupOnce()
            } while lineupBuildPending
            lineupBuild = nil
        }
        lineupBuild = build
        await build.value
    }

    private func rebuildLineupOnce() async {
        guard !isManagingStartup else { return }
        lineupGeneration += 1
        let generation = lineupGeneration
        pendingLineupRebuilds += 1
        defer { pendingLineupRebuilds -= 1 }
        let built = await engine.makeLineup(index: libraryIndex, automaticIndex: automaticLibraryIndex, customization: customization, grid: preferences.scheduleGrid, commercials: commercialCatalog)
        guard generation == lineupGeneration else { return }
        lineup = built
        lineupRevision += 1
        updateWhatsOnWidget()
        tuner.setChannels(visibleChannels, whenEmpty: emptyLineupReason)
        // The first channels to appear since the app opened without any.
        if phase == .ready, !isInBackground, !isApplyingParentalControls, !sleepTimer.didExpire { tuneInIfNeeded() }
        updatePersonalChannels()
        if phase == .ready && pro.hasLoaded && !lineupBuildPending {
            refreshSyncedReminders()
            reminders.reconcile(channels: visibleChannels)
        }
        resumeLastChannelIfAvailable()
        // Search follows on its own: nothing waits for it, least of all the first picture.
        searchIndexBuild?.cancel()
        searchIndexBuild = Task { [weak self, engine] in
            let search = await engine.makeSearchIndex(channels: built)
            guard let self, !Task.isCancelled, generation == lineupGeneration else { return }
            searchIndex = search
        }
    }

    private func goOnAir() {
        guard !isManagingStartup, phase != .ready else { return }
        store.startupIncomplete = false
        endFullScreenLoad(.shown)
        phase = .ready
        turnOn()
    }

    /// Powers the "TV" on to the last watched channel (or the first one).
    private func turnOn() {
        let channels = visibleChannels
        recordUsage(.lineupReady, detail: UsageEvent.ChannelCount(channels.count).rawValue)
        tuner.setChannels(channels, whenEmpty: emptyLineupReason)
        tuneInIfNeeded()
    }

    /// Tunes to the last watched channel (or the first one) if none is on.
    private func tuneInIfNeeded() {
        guard tuner.channel == nil else { return }
        let channels = visibleChannels
        if let lastChannel = tuner.channel(withID: store.lastChannelID) {
            tuner.tune(to: lastChannel, isAutomatic: true)
        } else if let first = channels.first {
            let lastChannelID = store.lastChannelID
            tuner.tune(to: first, isAutomatic: true)
            // The last channel may come from a server that is still indexing.
            if let lastChannelID {
                pendingResume = (lastChannelID, tuner.viewerTuneCount)
            }
        }
    }

    private func resumeLastChannelIfAvailable() {
        // Playback that was stopped (the sleep timer, a pause) stays stopped.
        guard tuner.signal != .off, let pending = pendingResume, let channel = tuner.channel(withID: pending.channelID) else { return }
        pendingResume = nil
        // Only if the viewer hasn't changed channel since we tuned the fallback.
        guard tuner.viewerTuneCount == pending.viewerTuneCount else { return }
        tuner.tune(to: channel, isAutomatic: true)
    }

    private var commercialCatalog: CommercialCatalog {
        preferences.commercials.isEnabled
            ? CommercialCatalog(items: commercialLibrary.items, count: preferences.commercials.count) : .empty
    }

    func refreshCommercials(force: Bool = false) async {
        let previous = commercialCatalog
        await commercialLibrary.load(settings: preferences.commercials, servers: servers, force: force)
        guard !Task.isCancelled else { return }
        commercialLibrary.apply(policy: parentalControls.policy, servers: servers)
        tuner.enforcePlaybackAccess()
        if previous != commercialCatalog { await rebuildLineup() }
    }

    private func preferencesChanged(from old: UserPreferences) {
        store.preferences = preferences
        guard !isApplyingSyncedSettings else { return }
        recordSettingsChange()
        if old.playerEngine != preferences.playerEngine {
            tuner.useEngine(preferences.playerEngine)
        }
        if old.displayMatching != preferences.displayMatching {
            updateDisplayMode()
        }
        if old.commercials != preferences.commercials {
            tuner.enforcePlaybackAccess()
            commercialLoad?.cancel()
            commercialLoad = Task { [weak self] in
                guard let self else { return }
                await rebuildIndexAndLineup()
            }
        }
        if old.scheduleGrid != preferences.scheduleGrid {
            Task {
                await rebuildLineup()
                if !tuner.isWatchingFromBeginning, let channel = tuner.channel {
                    tuner.tune(to: channel, isAutomatic: true)
                }
            }
        }
    }

    /// Apple TV: switches the TV's output mode for the playing video and tells
    /// the player whether to output HDR. iPhone and iPad handle HDR on their own.
    private func updateDisplayMode() {
        #if os(tvOS)
        let prefersHDROutput = displayMode.update(format: tuner.videoFormat, matching: preferences.displayMatching)
        tuner.engine.setPrefersHDROutput(prefersHDROutput)
        #endif
    }

    /// Picks up changes to the account's language settings (made in Plex).
    private func refreshLanguagePreferences() async {
        guard let preferences = await servers.fetchLanguagePreferences() else { return }
        store.languagePreferences = preferences
        tuner.languagePreferences = preferences
        trackSync.setCurrent(rules: store.trackRules, preferences: preferences)
    }
}
