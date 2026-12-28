import Observation
import OSLog
import RetroGuideKit
import UIKit

/// The "cable box": knows which channel is on, joins programs mid-stream,
/// follows the schedule from program to program and supports channel surfing.
/// Actual decoding is delegated to a ``PlaybackEngine``.
@MainActor
@Observable
final class Tuner {
    enum Signal: Equatable {
        case off
        case tuning
        case live
        case intermission
        case noSignal(String)
    }

    private enum Timing {
        /// While flipping through channels, wait this long after each press
        /// before starting a stream, so flipping never opens one per channel.
        static let surfSettle: Duration = .milliseconds(450)
        /// Presses closer together than this count as flipping; a single
        /// press starts its stream right away.
        static let flippingWindow: Duration = .seconds(1)
        /// Retry quietly (behind the tuning static) with these back-off
        /// delays before showing No Signal.
        static let quickRetryDelays: [Duration] = [.seconds(1), .seconds(2), .seconds(4)]
        /// A stream the server starts at a position (Apple player, remuxed)
        /// can only start on whole seconds; if preparing it put it this far
        /// behind, it's requested again at the current position.
        static let serverPositionTolerance: TimeInterval = 1
        /// After quick retries are exhausted, keep retrying at this interval.
        static let retryDelay: Duration = .seconds(15)
        /// A program not playing this long after its stream was opened won't
        /// start (typically a file with missing data, which the player would
        /// otherwise read for minutes): the channel moves on at the next program.
        static let startTimeout: Duration = .seconds(30)
        /// A stream that reports its end with more than this left of its program
        /// was cut off, not finished: a dropped connection can read as the end of the file.
        static let cutOffTolerance: TimeInterval = 30
        /// Rejoins after a cut-off stream for one program. A file that really is
        /// shorter than its metadata ends again at once and settles into the intermission.
        static let maxCutOffRejoins = 3
        /// A stream that played this long before it was cut off proves the file
        /// goes on: the rejoin count starts over, so a flaky connection during a
        /// long movie never runs out of rejoins.
        static let cutOffRearm: TimeInterval = 120
        /// How often the position is noted while watching from the beginning, so
        /// a cut-off stream can pick up where it was (the player forgets it at the end).
        static let positionSampleInterval: Duration = .seconds(5)
        /// A program watched from the beginning that ends again within this much
        /// of where it was picked up has reached its file's real end.
        static let minimumProgressAfterRejoin: TimeInterval = 10
        /// A playing stream stuck loading this long is treated as cut off. RetroGuide
        /// Player gives up on a dropped connection by itself; the Apple player
        /// would wait forever on the last frame.
        static let stallTimeout: Duration = .seconds(20)
    }

    private enum Message {
        static let didNotStart = String(localized: "This program won't start. Its file may be damaged.")
        static let serverOffline = String(localized: "The server for this channel isn't connected.")
    }

    /// Why a lineup has no channels.
    enum EmptyLineupReason: Equatable {
        case serversOffline
        /// The servers answer, but no channel has anything to show (library
        /// filters that match nothing, for one).
        case nothingToShow(message: String)
    }

    /// Set while the lineup is empty with a channel on: that channel is tuned
    /// again once it's back.
    private var emptyLineup: EmptyLineupReason?
    var isWaitingForServer: Bool { emptyLineup == .serversOffline }
    /// False while only the viewer can bring a picture back, by changing what's on.
    var retriesAutomatically: Bool { emptyLineup == nil || isWaitingForServer }

    private struct IndependentPlayback {
        let program: ScheduledProgram
        let originChannelID: String
        var position: TimeInterval = .zero
    }

    private var independentPlayback: IndependentPlayback?
    var isWatchingFromBeginning: Bool { independentPlayback != nil }
    var independentPlaybackPosition: TimeInterval? {
        guard let independentPlayback else { return nil }
        return engine.position ?? independentPlayback.position
    }
    private(set) var returnToGuideRequest = 0

    private(set) var channel: Channel?
    private(set) var program: ScheduledProgram?
    private(set) var signal: Signal = .off {
        didSet {
            if signal != oldValue {
                // Buffering only counts while a program is on screen.
                if signal != .live {
                    stallWatch.reset()
                    stallRecovery?.cancel()
                }
                onSignalChanged?()
                #if os(iOS)
                // Picture in Picture may start by itself only while a channel plays.
                if signal == .live, pictureInPicture == nil {
                    setUpPictureInPicture()
                }
                pictureInPicture?.playbackStateChanged(isPlaying: signal == .live)
                #endif
            }
        }
    }
    /// Increments on every tune so overlays can re-appear even on the same channel.
    private(set) var tuneGeneration = 0
    /// The tune the engine's current stream was started for.
    @ObservationIgnored private var playbackGeneration: Int?
    /// Channel changes the viewer made (not automatic retunes after a lineup
    /// rebuild), so a pending "return to the last channel" knows whether the
    /// viewer has moved on.
    private(set) var viewerTuneCount = 0
    /// The playing video's dynamic range and frame rate. Kept while surfing
    /// until the next video reports its own, so the TV doesn't switch modes in between.
    private(set) var videoFormat: VideoFormat?
    /// The shape of the picture on screen (width over height), so full screen
    /// can fit the video itself rather than a 16:9 frame. Kept until the next
    /// video reports its own; `nil` until the first does.
    private(set) var videoAspectRatio: Double?
    private(set) var engine: any PlaybackEngine

    @ObservationIgnored var commercialAllowed: (MediaItem) -> Bool = { _ in false }
    private var commercialPlayback: CommercialPlayback?
    var isPlayingCommercial: Bool { commercialPlayback != nil }
    var commercialItem: MediaItem? { commercialPlayback?.item }

    @ObservationIgnored var playbackAllowed: (MediaItem) -> Bool = { _ in true }

    @ObservationIgnored var onChannelChanged: ((String) -> Void)?
    /// Called with a server id when its streams keep failing, so reachability can be re-checked.
    @ObservationIgnored var onServerTrouble: ((String) -> Void)?
    /// Called when the screen shows No Signal for a program that couldn't play, with why.
    @ObservationIgnored var onNoSignal: ((UsageEvent.FailureReason) -> Void)?
    /// Notices long buffering on what's playing; its owner says what to do with it.
    @ObservationIgnored let stallWatch = StallWatch()
    /// Called when a stream stops long before its program ends and is rejoined, with where it came from.
    @ObservationIgnored var onStreamCutOff: ((UsageEvent.Location) -> Void)?
    /// Called when a channel change shows its picture, with how many seconds that took.
    @ObservationIgnored var onTuned: ((Double) -> Void)?
    /// Where the playing stream comes from, for ``stallWatch``.
    @ObservationIgnored private var streamLocation = UsageEvent.Location.home
    @ObservationIgnored var onVideoFormatChanged: (() -> Void)?
    /// Called when the Picture in Picture window is closed (not returned to the app from).
    @ObservationIgnored var onPictureInPictureClosed: (() -> Void)?
    #if os(iOS)
    @ObservationIgnored private var pictureInPicture: PictureInPictureController?
    #endif
    /// Called whenever ``signal`` changes (tuning, live, off…).
    @ObservationIgnored var onSignalChanged: (() -> Void)?
    /// The viewer's account language settings, for items they haven't chosen tracks for.
    @ObservationIgnored var languagePreferences: LanguagePreferences?
    /// The tuned program's audio and subtitle tracks (when the server says),
    /// and the ones playing.
    private(set) var currentTracks: ItemTracks?
    private(set) var currentSelection: TrackSelection?
    /// How far subtitles are moved for what's on now (see ``SubtitleTiming``).
    private(set) var subtitleDelay: TimeInterval = .zero
    @ObservationIgnored private var subtitleTiming = SubtitleTimingState()
    /// The viewer's audio and subtitle choices, each at its own scope.
    private(set) var trackRules = TrackRules()
    /// Called after the viewer changes a choice: the new rules, the item it
    /// was made on, and how far the change reaches (to save it to the server).
    @ObservationIgnored var onTrackRulesChanged: ((TrackRules, MediaItem, TrackScope) -> Void)?
    /// Called with every show's subtitle correction after the viewer adjusts one, to save them.
    @ObservationIgnored var onShowSubtitleOffsetsChanged: ((ShowSubtitleOffsets) -> Void)?

    var surfChannelIDs: Set<String>?
    @ObservationIgnored private var channels: [Channel] = []
    @ObservationIgnored private var previousChannelID: String?
    @ObservationIgnored private let clientProvider: (String) -> (any MediaServerClient)?
    @ObservationIgnored private var activeStream: ActiveStream?
    @ObservationIgnored private let playbackReporting = PlaybackReporting()
    @ObservationIgnored private var tuneTask: Task<Void, Never>?
    @ObservationIgnored private var boundaryTask: Task<Void, Never>?
    @ObservationIgnored private var startWatchdog: Task<Void, Never>?
    @ObservationIgnored private var failedAttempts = 0
    /// The program whose stream was last cut off, and how often it was rejoined.
    @ObservationIgnored private var cutOffProgram: ScheduledProgram?
    @ObservationIgnored private var cutOffRejoins = 0
    /// When the current stream started playing, to tell a long-running stream
    /// that was cut off from a file that ends right after it's joined.
    @ObservationIgnored private var liveSince: Date?
    @ObservationIgnored private var positionSampler: Task<Void, Never>?
    @ObservationIgnored private var stallRecovery: Task<Void, Never>?
    /// Where a program watched from the beginning was last picked up after a cut-off.
    @ObservationIgnored private var resumedAt: TimeInterval?
    /// When the viewer last flipped a channel (see ``Timing/flippingWindow``).
    @ObservationIgnored private var lastSurf: ContinuousClock.Instant?
    /// When the current tune started, for the time-to-picture log.
    @ObservationIgnored private var tuneStart: ContinuousClock.Instant?
    @ObservationIgnored private let logger = Logger(subsystem: AppIdentity.bundleIdentifier, category: "tuner")

    private struct ActiveStream {
        let client: any MediaServerClient
        let sessionID: String
    }

    init(engineKind: PlaybackEngineKind, clientProvider: @escaping (String) -> (any MediaServerClient)?) {
        self.clientProvider = clientProvider
        self.engine = PlaybackEngineFactory.make(engineKind)
        attach(engine)
    }

    init(engine: any PlaybackEngine, clientProvider: @escaping (String) -> (any MediaServerClient)?) {
        self.clientProvider = clientProvider
        self.engine = engine
        attach(engine)
    }

    /// Plays one selected item independently of its channel's clock.
    func watchFromBeginning(_ program: ScheduledProgram, on channel: Channel) {
        guard playbackAllowed(program.item) else { return }
        stopPlayback()
        tuneGeneration += 1
        viewerTuneCount += 1
        self.channel = channel
        self.program = program
        independentPlayback = IndependentPlayback(program: program, originChannelID: channel.id)
        resumedAt = nil
        failedAttempts = .zero
        signal = .tuning
        tuneTask = Task { [weak self] in await self?.startPlayback() }
    }

    func returnToLive() {
        guard let independentPlayback else { return }
        let origin = channels.first { $0.id == independentPlayback.originChannelID }
        self.independentPlayback = nil
        // Force a transition even when the originating channel is still selected.
        suspend()
        if let origin {
            tune(to: origin)
        } else {
            powerOff()
            returnToGuideRequest += 1
        }
    }

    private func rememberIndependentPosition() {
        guard independentPlayback != nil, playbackGeneration == tuneGeneration,
              let position = engine.position, position.isFinite, position >= .zero else { return }
        independentPlayback?.position = position
    }

    private func restartIndependentPlayback() {
        rememberIndependentPosition()
        stopPlayback()
        tuneGeneration += 1
        signal = .tuning
        tuneTask = Task { [weak self] in await self?.startPlayback() }
    }

    /// Closes the Picture in Picture window (the viewer is back in the app).
    func closePictureInPicture() {
        #if os(iOS)
        guard pictureInPicture?.isActive == true else { return }
        pictureInPicture?.stop()
        #endif
    }

    /// Whether the channel is showing in the Picture in Picture window.
    var isPictureInPictureActive: Bool {
        #if os(iOS)
        pictureInPicture?.isActive ?? false
        #else
        false
        #endif
    }

    // MARK: - In sight or not

    /// Whether anyone can see the channel: in the app or in Picture in Picture.
    var visibility: PlaybackVisibility {
        PlaybackVisibility(
            isInBackground: UIApplication.shared.applicationState == .background,
            isPictureInPictureActive: isPictureInPictureActive
        )
    }

    /// Every stream starts here or not at all, whether a command, the schedule
    /// or a new lineup asks for it. The channel is kept, and ``resume()``
    /// tunes in when the app is back.
    private func staysOffOutOfSight() -> Bool {
        guard !visibility.allowsPlayback else { return false }
        logger.notice("out of sight: not playing")
        suspend()
        return true
    }

    /// The app went out of sight. Returns whether the stream is held.
    func leavesSight() -> Bool {
        switch visibility.departure(isLive: signal == .live && commercialPlayback == nil) {
        case .continues:
            return false
        case .holds:
            pauseStream()
            return true
        case .releases:
            suspend()
            return false
        }
    }

    // MARK: - Engine

    /// Swaps the playback engine (from Settings) and rejoins the current channel.
    func useEngine(_ kind: PlaybackEngineKind) {
        guard kind != engine.kind else { return }
        let wasActive = signal != .off
        suspend()
        engine = PlaybackEngineFactory.make(kind)
        attach(engine)
        setVideoFormat(nil)
        if wasActive { resume() }
    }

    private func attach(_ engine: any PlaybackEngine) {
        engine.onEvent = { [weak self] event in
            self?.handle(event)
        }
        #if os(iOS)
        // Made once the new player shows a channel (see ``setUpPictureInPicture()``).
        pictureInPicture?.stop()
        pictureInPicture = nil
        #endif
    }

    #if os(iOS)
    /// Picture in Picture for the current player. Made once a channel is on
    /// screen: iOS only starts it by itself for a source that was showing
    /// when the controller was made.
    private func setUpPictureInPicture() {
        let engine = engine
        let pictureInPicture = PictureInPictureController(engine: engine)
        pictureInPicture?.onChangeChannel = { [weak self] direction in
            if direction > .zero {
                self?.channelUp()
            } else {
                self?.channelDown()
            }
        }
        pictureInPicture?.onSetPlaying = { [weak self] playing in
            if playing {
                self?.continueStream()
            } else {
                self?.pauseStream()
            }
        }
        pictureInPicture?.onActiveChanged = { [weak engine] active in
            engine?.setPictureInPictureActive(active)
        }
        pictureInPicture?.onClose = { [weak self] in
            self?.onPictureInPictureClosed?()
        }
        self.pictureInPicture = pictureInPicture
    }
    #endif

    // MARK: - Lineup

    /// Stops an existing viewing session when refreshed metadata no longer permits it.
    func enforcePlaybackAccess() {
        commercialPlayback?.enforceAccess()
        guard let item = (independentPlayback?.program ?? program)?.item,
              !playbackAllowed(item) else { return }
        let wasStopped = signal == .off
        stopWatching()
        if wasStopped {
            // Keep the channel: without one, the next lineup would start playing by itself.
            independentPlayback = nil
            program = nil
        } else {
            powerOff()
        }
    }

    /// Updates the channels available for surfing, keeping the current channel if it still exists.
    /// `whenEmpty` says why there are none, for the screen.
    func setChannels(_ channels: [Channel], whenEmpty: EmptyLineupReason) {
        self.channels = channels
        if let independentPlayback {
            if let updated = channels.first(where: { $0.id == independentPlayback.originChannelID }) {
                channel = updated
            }
            return
        }
        guard let current = channel else { return }
        if let updated = channels.first(where: { $0.id == current.id }) {
            channel = updated
            let wasEmpty = emptyLineup != nil
            emptyLineup = nil
            if wasEmpty, signal != .off {
                // The channels are back: carry on with the one that was on.
                tune(to: updated, isAutomatic: true)
            } else {
                refreshProgram(on: updated)
            }
        } else if channels.isEmpty {
            // Keep the channel for when the others are back. Playback that was
            // stopped (the sleep timer, a pause) stays stopped until it's resumed.
            emptyLineup = whenEmpty
            guard signal != .off else { return }
            // Say why, instead of leaving the last frame on screen.
            stopPlayback()
            switch whenEmpty {
            case .serversOffline:
                signal = .noSignal(Message.serverOffline)
                onNoSignal?(.unreachable)
            case let .nothingToShow(message):
                signal = .noSignal(message)
            }
        } else if let first = channels.first {
            if signal == .off {
                emptyLineup = nil
                channel = first
                program = first.timeline.program(at: .now)
            } else {
                tune(to: first, isAutomatic: true)
            }
        }
    }

    /// A rebuilt lineup can change what's on: rejoin live if the program
    /// changed, or follow its new end if only that moved. While suspended the
    /// next ``resume()`` tunes in anyway.
    private func refreshProgram(on channel: Channel) {
        let airing = channel.timeline.program(at: .now)
        let previous = program
        program = airing
        guard signal != .off, let previous, let airing else { return }
        if airing.item.id != previous.item.id || airing.start != previous.start {
            tune(to: channel, isAutomatic: true)
        } else if airing.contentEnd != previous.contentEnd || airing.slotEnd != previous.slotEnd || airing.commercials != previous.commercials {
            if commercialPlayback != nil { tune(to: channel, isAutomatic: true); return }
            scheduleBoundary(at: signal == .intermission ? airing.slotEnd : airing.contentEnd)
        }
    }

    /// The channel with `id`, including ids it had in earlier versions.
    func channel(withID id: String?) -> Channel? {
        guard let id else { return nil }
        return channels.first { $0.isIdentified(by: id) }
    }

    // MARK: - Audio and subtitles

    /// Shows subtitles `delay` seconds later (earlier when negative) for what's on now.
    func setSubtitleDelay(_ delay: TimeInterval) {
        guard engine.adjustsSubtitleTiming else { return }
        subtitleTiming.setDelay(delay)
        subtitleDelay = subtitleTiming.delay
        engine.setSubtitleDelay(subtitleDelay)
        onShowSubtitleOffsetsChanged?(subtitleTiming.showOffsets)
    }

    /// The subtitle corrections remembered for each show (saved from earlier sessions).
    func restoreShowSubtitleOffsets(_ offsets: ShowSubtitleOffsets) {
        subtitleTiming.restore(offsets)
    }

    /// Whether the viewer can pick tracks for what's playing right now.
    var canChooseTracks: Bool {
        engine.switchesTracksLive && currentTracks != nil
    }

    /// The scope of the audio choice covering what's on (`nil`: automatic).
    var audioScope: TrackScope? {
        program.flatMap { trackRules.audioRule(for: $0.item)?.scope }
    }

    /// The scope of the subtitle choice covering what's on (`nil`: automatic).
    var subtitleScope: TrackScope? {
        program.flatMap { trackRules.subtitleRule(for: $0.item)?.scope }
    }

    /// Takes rules that changed elsewhere (another device) and applies them to what's on.
    func replaceTrackRules(_ rules: TrackRules) {
        trackRules = rules
        guard let program, let tracks = currentTracks else { return }
        apply(rules.selection(for: program.item, tracks: tracks))
    }

    /// Plays `option` now and remembers it for everything `scope` covers.
    func chooseAudio(_ option: TrackOption, scope: TrackScope) {
        updateRules(scope: scope) { $0.setAudio(AudioRule(option), scope: scope, for: $1) }
    }

    /// Shows `option` (`nil`: subtitles off) now and remembers it for everything `scope` covers.
    func chooseSubtitles(_ option: TrackOption?, scope: TrackScope) {
        updateRules(scope: scope) { $0.setSubtitles(SubtitleRule(option), scope: scope, for: $1) }
    }

    /// Goes back to the server's and account's audio for this show.
    func resetAudio() {
        updateRules(scope: .show) { $0.resetAudio(for: $1) }
    }

    /// Goes back to the server's and account's subtitles for this show.
    func resetSubtitles() {
        updateRules(scope: .show) { $0.resetSubtitles(for: $1) }
    }

    private func updateRules(scope: TrackScope, _ change: (inout TrackRules, MediaItem) -> Void) {
        guard let program, let tracks = currentTracks else { return }
        change(&trackRules, program.item)
        onTrackRulesChanged?(trackRules, program.item, scope)
        apply(trackRules.selection(for: program.item, tracks: tracks))
    }

    private func apply(_ selection: TrackSelection) {
        currentSelection = selection
        subtitleTiming.select(selection.subtitle)
        subtitleDelay = subtitleTiming.delay
        engine.setSubtitleDelay(subtitleDelay)
        engine.selectTracks(selection)
        playbackReporting.select(selection)
    }

    /// The viewer's choices where they made any, otherwise the server's.
    private func resolvedSelection(for program: ScheduledProgram, tracks: ItemTracks) -> TrackSelection {
        trackRules.selection(for: program.item, tracks: tracks)
    }

    /// A settings change can finish after the viewer pauses or the sleep timer expires.
    func retuneIfActive() {
        guard signal != .off, let channel else { return }
        tune(to: channel, isAutomatic: true)
    }

    // MARK: - Remote actions

    /// `isAutomatic`: the app retuned (a rebuilt lineup, a reconnected server),
    /// not the viewer.
    func tune(to channel: Channel, surfing: Bool = false, isAutomatic: Bool = false) {
        // Retuning after a settings change can't bring back a channel that left the lineup.
        if isAutomatic, channels.isEmpty, case .nothingToShow = emptyLineup { return }
        emptyLineup = nil
        if let candidate = channel.timeline.program(at: .now), !playbackAllowed(candidate.item) { return }
        if independentPlayback != nil {
            if isAutomatic {
                restartIndependentPlayback()
                return
            }
            independentPlayback = nil
            suspend()
        }
        // Choosing the channel that's already on (the guide's picture, its
        // Watch button) keeps the stream; only a dead signal is worth a retry.
        if !isAutomatic, channel.id == self.channel?.id, isReceiving {
            return
        }
        if channel.id != self.channel?.id {
            previousChannelID = self.channel?.id
        }
        if !isAutomatic {
            viewerTuneCount += 1
        }
        self.channel = channel
        program = channel.timeline.program(at: .now)
        currentTracks = nil
        currentSelection = nil
        signal = .tuning
        failedAttempts = .zero
        tuneGeneration += 1
        onChannelChanged?(channel.id)
        // Cancel both program work and any commercial deadline before retuning.
        stopPlayback()
        let now = ContinuousClock.now
        tuneStart = now
        logger.notice("tune \(channel.number, privacy: .public)\(isAutomatic ? " (automatic)" : "", privacy: .public)")
        let isFlipping = surfing && lastSurf.map { now - $0 < Timing.flippingWindow } == true
        lastSurf = surfing ? now : nil
        tuneTask = Task { [weak self] in
            if isFlipping {
                try? await Task.sleep(for: Timing.surfSettle)
            }
            guard !Task.isCancelled else { return }
            await self?.startPlayback()
        }
    }

    func channelUp() {
        step(by: 1)
    }

    func channelDown() {
        step(by: -1)
    }

    /// Jumps back to the previously watched channel (the remote's "Last" button).
    func recall() {
        guard let previous = channel(withID: previousChannelID) else { return }
        tune(to: previous)
    }

    // MARK: - Lifecycle

    /// Holds the stream where it is while the app is briefly in the background
    /// (the app may keep running there, but its picture can't be drawn).
    func pauseStream() {
        guard isReceiving else { return }
        engine.setPaused(true)
        playbackReporting.pause(true)
        #if os(iOS)
        pictureInPicture?.playbackStateChanged(isPlaying: false)
        #endif
    }

    /// Continues a paused stream from where it stopped.
    func continueStream() {
        guard isReceiving, !staysOffOutOfSight() else { return }
        engine.setPaused(false)
        playbackReporting.pause(false)
        #if os(iOS)
        pictureInPicture?.playbackStateChanged(isPlaying: signal == .live)
        #endif
    }

    /// Releases the stream while the app is in the background.
    func suspend() {
        rememberIndependentPosition()
        tuneGeneration += 1
        stopPlayback()
        signal = .off
    }

    /// Ends a viewing session, including its Picture in Picture source.
    func stopWatching() {
        #if os(iOS)
        pictureInPicture?.finishPlayback()
        pictureInPicture = nil
        #endif
        suspend()
    }

    /// Rejoins the current channel live after ``suspend()``. Does nothing
    /// while the channel is still on (the app only went inactive, for
    /// Control Center or the app switcher), so the stream keeps playing.
    func resume() {
        guard signal == .off else { return }
        if independentPlayback != nil {
            restartIndependentPlayback()
            return
        }
        guard let channel else { return }
        if case let .nothingToShow(message) = emptyLineup {
            // It's no longer in the lineup: say so again rather than play it.
            signal = .noSignal(message)
            return
        }
        tune(to: channel, isAutomatic: true)
    }

    /// The channel is playing, starting or between programs: there's a
    /// stream (or a scheduled one) worth keeping.
    private var isReceiving: Bool {
        switch signal {
        case .tuning, .live, .intermission: true
        case .off, .noSignal: false
        }
    }

    func powerOff() {
        suspend()
        emptyLineup = nil
        independentPlayback = nil
        channel = nil
        program = nil
    }

    // MARK: - Playback

    private func step(by offset: Int) {
        let channels = channels.filter { surfChannelIDs?.contains($0.id) ?? true }
        guard !channels.isEmpty else { return }
        let currentIndex = channels.firstIndex { $0.id == channel?.id } ?? (offset > .zero ? -1 : .zero)
        let nextIndex = (currentIndex + offset + channels.count) % channels.count
        tune(to: channels[nextIndex], surfing: true)
    }

    private func startPlayback() async {
        guard !staysOffOutOfSight() else { return }
        guard let program = independentPlayback?.program ?? channel?.timeline.program(at: .now) else {
            signal = .noSignal(String(localized: "Nothing is scheduled on this channel."))
            return
        }
        guard playbackAllowed(program.item) else {
            self.program = nil
            signal = .noSignal(String(localized: "This program is restricted by parental controls."))
            return
        }
        self.program = program
        currentTracks = nil
        currentSelection = nil
        endActiveStream()

        let now = Date.now
        if independentPlayback == nil, program.isInIntermission(at: now) {
            enterIntermission(until: program.slotEnd)
            return
        }
        guard let client = clientProvider(program.item.serverID) else {
            signal = .noSignal(Message.serverOffline)
            onNoSignal?(.unreachable)
            return
        }
        // Every (re)start shows the tuning state until frames actually play.
        signal = .tuning
        let generation = tuneGeneration
        let independentPosition = independentPlayback?.position
        do {
            let item = program.item
            let preferences = languagePreferences
            let prepared = try await client.preparePlayback(
                for: item,
                startingAt: independentPosition ?? program.elapsed(at: now),
                capabilities: engine.capabilities,
                preferences: preferences
            )
            var request = prepared.request
            var tracks = prepared.tracks
            // A newer tune started while the stream was being prepared.
            guard generation == tuneGeneration, !Task.isCancelled else {
                if request.needsTeardown {
                    Task { await client.endStream(sessionID: request.sessionID) }
                }
                return
            }
            if request.needsTeardown {
                activeStream = ActiveStream(client: client, sessionID: request.sessionID)
            }
            // Preparing took time: join where the program is now, or move on
            // if it has ended meanwhile.
            let joinedAt = Date.now
            if independentPosition == nil && (!program.contains(joinedAt) || program.isInIntermission(at: joinedAt)) {
                endActiveStream()
                await startPlayback()
                return
            }
            if independentPosition == nil, request.startsAtPosition, program.elapsed(at: joinedAt) - request.startPosition >= Timing.serverPositionTolerance {
                endActiveStream()
                let previousVersion = request.versionIndex
                request = try await client.streamRequest(for: program.item, startingAt: program.elapsed(at: .now), capabilities: engine.capabilities)
                if request.versionIndex != previousVersion {
                    tracks = await client.tracks(for: item, version: request.versionIndex, preferences: preferences)
                }
                guard generation == tuneGeneration, !Task.isCancelled else {
                    if request.needsTeardown {
                        Task { await client.endStream(sessionID: request.sessionID) }
                    }
                    return
                }
                if request.needsTeardown {
                    activeStream = ActiveStream(client: client, sessionID: request.sessionID)
                }
            }
            guard playbackAllowed(program.item) else {
                endActiveStream()
                self.program = nil
                signal = .noSignal(String(localized: "This program is restricted by parental controls."))
                return
            }
            // The viewer may have left while the stream was being prepared.
            guard !staysOffOutOfSight() else { return }
            let selection = tracks.map { resolvedSelection(for: program, tracks: $0) }
            currentTracks = tracks
            currentSelection = selection
            playbackGeneration = generation
            subtitleTiming.prepare(
                itemID: program.item.id,
                versionIndex: request.versionIndex,
                show: SubtitleTimingState.show(of: program.item),
                subtitle: selection?.subtitle ?? .none
            )
            subtitleDelay = subtitleTiming.delay
            engine.setSubtitleDelay(subtitleDelay)
            let playingEngine = engine
            playbackReporting.prepare(client: client, item: item, request: request,
                tracks: tracks, selection: engine.switchesTracksLive ? selection : nil,
                position: { playingEngine.position })
            if let tuneStart {
                logger.notice("stream ready in \((ContinuousClock.now - tuneStart).milliseconds, privacy: .public) ms (\(String(describing: request.method), privacy: .public))")
            }
            streamLocation = NetworkLocation.isLikelyLocal(request.url) ? .home : .away
            engine.play(request.starting(at: independentPosition ?? program.elapsed(at: joinedAt)), tracks: selection)
            UIApplication.shared.isIdleTimerDisabled = true
            if independentPosition == nil { scheduleBoundary(at: program.contentEnd) }
            watchStart(of: program, generation: generation)
        } catch {
            guard generation == tuneGeneration, !Task.isCancelled else { return }
            fail(with: error.localizedDescription, reason: UsageEvent.FailureReason(error))
        }
    }

    private func handle(_ event: PlaybackEvent) {
        // Describes whatever the engine is drawing, a commercial or an earlier tune's stream included.
        if case let .aspectRatio(aspectRatio) = event {
            if aspectRatio != videoAspectRatio { videoAspectRatio = aspectRatio }
            return
        }
        if let commercialPlayback { commercialPlayback.handle(event); return }
        // Events from a stream started for an earlier tune (the viewer changed
        // channel before it reported) don't describe what's tuned now.
        guard playbackGeneration == tuneGeneration else { return }
        switch event {
        case .playing:
            guard signal == .tuning else { return }
            startWatchdog?.cancel()
            if let tuneStart {
                let elapsed = ContinuousClock.now - tuneStart
                logger.notice("live in \(elapsed.milliseconds, privacy: .public) ms")
                self.tuneStart = nil
                onTuned?(elapsed.seconds)
            }
            signal = .live
            liveSince = .now
            playbackReporting.started()
            failedAttempts = .zero
            if independentPlayback != nil { samplePosition() }
        case .ended:
            streamStopped(stalled: false)
        case let .failed(message, reason):
            guard signal == .tuning || signal == .live else { return }
            fail(with: message, reason: reason)
        case let .format(format):
            setVideoFormat(format)
        case let .buffering(isBuffering):
            guard signal == .live else { stallWatch.reset(); stallRecovery?.cancel(); return }
            stallWatch.buffering(isBuffering, location: streamLocation)
            if isBuffering { recoverIfStillStalled() } else { stallRecovery?.cancel() }
        case .aspectRatio:
            break // Taken above.
        }
    }

    /// The stream ended, or has been stuck loading too long (the Apple player
    /// waits forever for a server that's gone). Rejoins if the program goes on;
    /// otherwise a finished file fills until the next program and a stuck one
    /// retries like any failed stream.
    private func streamStopped(stalled: Bool) {
        if stalled { rememberIndependentPosition() }
        let playedFor = liveSince.map { Date.now.timeIntervalSince($0) } ?? .zero
        liveSince = nil
        if let independent = independentPlayback {
            // Cut off well before the program's end: carry on from where it was.
            let left = independent.program.item.duration - independent.position
            let progressed = resumedAt.map { independent.position - $0 } ?? .infinity
            if signal == .live, left > Timing.cutOffTolerance, progressed > Timing.minimumProgressAfterRejoin,
               rejoinCutOff(independent.program, after: playedFor, secondsLeft: left) {
                resumedAt = independent.position
                return
            }
            if stalled { fail(with: Message.serverOffline, reason: .unreachable) } else { returnToLive() }
            return
        }
        guard let program, signal == .live || signal == .tuning else { return }
        let left = program.contentEnd.timeIntervalSinceNow
        if signal == .live, left > Timing.cutOffTolerance, rejoinCutOff(program, after: playedFor, secondsLeft: left) {
            return
        }
        if stalled {
            fail(with: Message.serverOffline, reason: .unreachable)
            return
        }
        // The file ran shorter than its metadata (or ended as soon as it
        // was joined, past its real end); fill until the next program.
        startWatchdog?.cancel()
        enterIntermission(until: program.slotEnd)
    }

    /// Gives a stream that stopped to load ``Timing/stallTimeout`` to carry on.
    private func recoverIfStillStalled() {
        stallRecovery?.cancel()
        stallRecovery = Task { [weak self] in
            try? await Task.sleep(for: Timing.stallTimeout)
            guard !Task.isCancelled, let self, signal == .live else { return }
            logger.notice("stream stuck loading for \(Timing.stallTimeout.components.seconds, privacy: .public) s")
            streamStopped(stalled: true)
        }
    }

    /// The stream stopped well before its program ends: rejoin where the
    /// program is now, unless this program was already rejoined too often.
    private func rejoinCutOff(_ program: ScheduledProgram, after playedFor: TimeInterval, secondsLeft: TimeInterval) -> Bool {
        if cutOffProgram != program || playedFor >= Timing.cutOffRearm {
            cutOffProgram = program
            cutOffRejoins = .zero
        }
        guard cutOffRejoins < Timing.maxCutOffRejoins else { return false }
        cutOffRejoins += 1
        logger.notice("stream ended \(Int(secondsLeft), privacy: .public) s early after \(Int(playedFor), privacy: .public) s; rejoining")
        onStreamCutOff?(streamLocation)
        if independentPlayback != nil {
            restartIndependentPlayback()
            return true
        }
        endActiveStream()
        engine.stop()
        playbackGeneration = nil
        boundaryTask?.cancel()
        tuneTask?.cancel()
        signal = .tuning
        tuneTask = Task { [weak self] in await self?.startPlayback() }
        return true
    }

    /// Gives up on a program that hasn't started after ``Timing/startTimeout``
    /// and waits for the next one, rather than retrying the same file.
    private func watchStart(of program: ScheduledProgram, generation: Int) {
        startWatchdog?.cancel()
        startWatchdog = Task { [weak self] in
            try? await Task.sleep(for: Timing.startTimeout)
            guard !Task.isCancelled, let self, generation == tuneGeneration, signal == .tuning else { return }
            if independentPlayback != nil { fail(with: Message.didNotStart, reason: .didNotStart); return }
            endActiveStream()
            engine.stop()
            signal = .noSignal(Message.didNotStart)
            onNoSignal?(.didNotStart)
            scheduleBoundary(at: program.slotEnd)
        }
    }

    private func setVideoFormat(_ format: VideoFormat?) {
        guard format != videoFormat else { return }
        videoFormat = format
        onVideoFormatChanged?()
    }

    private func enterIntermission(until date: Date) {
        guard !staysOffOutOfSight() else { return }
        UIApplication.shared.isIdleTimerDisabled = true
        endActiveStream()
        engine.stop()
        playbackGeneration = nil
        currentTracks = nil
        currentSelection = nil
        signal = .intermission
        if independentPlayback == nil, let program, program.isInIntermission(at: .now), !program.commercials.isEmpty {
            boundaryTask?.cancel()
            commercialPlayback?.cancel()
            let playback = CommercialPlayback(engine: engine, clientProvider: clientProvider, languagePreferences: languagePreferences, allows: commercialAllowed,
                onPlaying: { [weak self] in self?.signal = .live },
                onCard: { [weak self] in self?.signal = .intermission },
                onFinished: { [weak self] in
                    guard let self else { return }
                    commercialPlayback = nil
                    signal = .tuning
                    tuneTask = Task { [weak self] in await self?.startPlayback() }
                }, onFormat: { [weak self] in self?.setVideoFormat($0) })
            commercialPlayback = playback
            playback.start(CommercialBreakPlan(program: program))
        } else {
            // A file may end just before its metadata does. Still enter the
            // scheduled commercial break when its start time arrives.
            let breakStart = program.flatMap { program -> Date? in
                guard !program.commercials.isEmpty, Date.now < program.contentEnd,
                      program.contentEnd < program.slotEnd else { return nil }
                return program.contentEnd
            }
            scheduleBoundary(at: breakStart ?? date)
        }
    }

    /// Sleeps until `date`, then follows the schedule (intermission or next program).
    private func scheduleBoundary(at date: Date) {
        guard independentPlayback == nil else { return }
        boundaryTask?.cancel()
        boundaryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(date.timeIntervalSinceNow, .zero)))
            guard !Task.isCancelled, let self, independentPlayback == nil else { return }
            if let program, program.isInIntermission(at: .now) {
                enterIntermission(until: program.slotEnd)
            } else {
                signal = .tuning
                await startPlayback()
            }
        }
    }

    private func fail(with message: String, reason: UsageEvent.FailureReason) {
        rememberIndependentPosition()
        startWatchdog?.cancel()
        endActiveStream()
        engine.stop()
        playbackGeneration = nil
        boundaryTask?.cancel()
        let delay: Duration
        let isQuickRetry = Timing.quickRetryDelays.indices.contains(failedAttempts)
        if isQuickRetry {
            delay = Timing.quickRetryDelays[failedAttempts]
            signal = .tuning
        } else {
            delay = Timing.retryDelay
            signal = .noSignal(message)
            onNoSignal?(reason)
        }
        // Check the server's address on the first failure (the viewer may have
        // left home), so the quick retries can already use the new address.
        if failedAttempts == .zero || !isQuickRetry, let serverID = program?.item.serverID {
            onServerTrouble?(serverID)
        }
        failedAttempts += 1
        boundaryTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.startPlayback()
        }
    }

    private func stopPlayback() {
        let commercial = commercialPlayback
        commercialPlayback = nil
        commercial?.cancel()
        stopTimers()
        endActiveStream()
        engine.stop()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func stopTimers() {
        tuneTask?.cancel()
        boundaryTask?.cancel()
        startWatchdog?.cancel()
        positionSampler?.cancel()
        stallRecovery?.cancel()
    }

    /// Notes the position every few seconds while watching from the beginning.
    private func samplePosition() {
        positionSampler?.cancel()
        positionSampler = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Timing.positionSampleInterval)
                guard !Task.isCancelled, let self, independentPlayback != nil else { return }
                rememberIndependentPosition()
            }
        }
    }

    /// Tells the server to release a repackaged stream.
    private func endActiveStream() {
        playbackReporting.end()
        guard let stream = activeStream else { return }
        activeStream = nil
        Task.detached(priority: .utility) {
            await stream.client.endStream(sessionID: stream.sessionID)
        }
    }
}

private extension Duration {
    var milliseconds: Int64 {
        components.seconds * 1000 + components.attoseconds / 1_000_000_000_000_000
    }

    var seconds: Double {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}
