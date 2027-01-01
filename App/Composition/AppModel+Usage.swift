import Foundation
import RetroGuideKit

/// Setup and usage steps (see ``UsageEvent``).
extension AppModel {
    func recordUsage(_ name: UsageEvent.Name, detail: String = UsageEvent.noDetail) {
        PurchaseAttribution.shared.record(UsageEvent(name, detail: detail))
    }

    /// Channels started loading with nothing to show meanwhile. Whether a
    /// channel ever played here tells a first load from one that had to start
    /// over (no saved library left).
    func beginFullScreenLoad() {
        fullScreenLoad = (store.lastChannelID == nil ? .first : .again, ContinuousClock.now)
    }

    /// The full-screen load ended: how, and how long it took.
    func endFullScreenLoad(_ outcome: UsageEvent.LoadOutcome) {
        guard let load = fullScreenLoad else { return }
        fullScreenLoad = nil
        let elapsed = (ContinuousClock.now - load.started) / .seconds(1)
        recordUsage(.libraryLoad, detail: UsageEvent.libraryLoadDetail(load.kind, outcome, seconds: elapsed))
    }

    /// An event about what the player in use did, such as `apple.timeout`.
    func recordPlayerUsage(_ name: UsageEvent.Name, _ value: some RawRepresentable<String>) {
        recordUsage(name, detail: UsageEvent.detail(currentPlayer, value))
    }

    /// The app is in use today, and which kinds of server it has. Not before
    /// the saved servers are loaded, or it would say there are none.
    func recordActive() {
        guard phase != .launching else { return }
        recordActiveWithLoadedServers()
    }

    /// At launch, once the saved servers are loaded.
    func recordActiveWithLoadedServers() {
        recordUsage(.active, detail: UsageEvent.serverKinds(servers.accounts.map(\.kind)))
    }

    /// Keeps the daily marks right for an app left open across midnight
    /// (an Apple TV playing all evening): opening the app and starting a program
    /// mark the day, but neither happens again when the day turns over. Marks
    /// already made today are dropped before sending, so repeating them is free.
    func markDayWhileOpen() {
        guard !isInBackground else { return }
        recordActive()
        if tuner.signal == .live { recordWatching() }
        recordWatchTime(watchTime.flush())
    }

    /// A program is playing, from a Plex or a Jellyfin server, in one of the players.
    func recordWatching() {
        let serverID = tuner.program?.item.serverID
        let kind = servers.accounts.first { $0.id == serverID }?.kind
        recordUsage(.watched, detail: kind?.rawValue ?? UsageEvent.noDetail)
        recordUsage(.played, detail: currentPlayer.rawValue)
    }

    /// Buffering, or a stream cut off and rejoined, at home or away.
    func recordStall(at location: UsageEvent.Location) {
        #if os(iOS)
        notePlayback(.stalled)
        #endif
        recordUsage(.playbackStalled, detail: location.rawValue)
        recordPlayerUsage(.playerStalled, location)
    }

    #if os(iOS)
    func notePlayback(_ state: PlaybackDiagnostics.State) {
        CrashReports.shared.note(state, player: currentPlayer == .retroguide ? .retroguide : .apple)
    }

    func noteSignal() {
        switch tuner.signal {
        case .off: notePlayback(.off)
        case .tuning: notePlayback(.tuning)
        case .live: notePlayback(.playing)
        case .intermission: notePlayback(.intermission)
        case .noSignal: notePlayback(.noSignal)
        }
    }
    #endif

    /// Starts or stops counting today's playing time with the signal. Out of
    /// sight, only Picture in Picture counts: iOS and tvOS suspend the app soon
    /// after it leaves the screen, and that time away is not watching.
    func countWatchTime() {
        let isWatching = tuner.signal == .live && (!isInBackground || tuner.isPictureInPictureActive)
        recordWatchTime(watchTime.playing(isWatching))
    }

    private func recordWatchTime(_ crossed: [UsageEvent.WatchTime]) {
        for threshold in crossed { recordUsage(.watchTime, detail: threshold.rawValue) }
        if !crossed.isEmpty { store.proNoticePacing.recordWatching() }
    }

    private var currentPlayer: UsageEvent.Player {
        switch tuner.engine.kind {
        case .universal: .retroguide
        case .appleNative: .apple
        }
    }
}
