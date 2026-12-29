import Foundation
import Libmpv
import OSLog
import QuartzCore
import RetroGuideKit

/// Owns one libmpv instance: configuration, commands and the event loop.
///
/// libmpv is thread-safe; events are drained on a private serial queue and
/// forwarded with the generation of the load they belong to.
final class MPVCore: @unchecked Sendable {
    typealias EventHandler = @Sendable (PlaybackEvent, Int) -> Void

    /// mpv options (https://mpv.io/manual/stable/#options).
    private enum Option {
        static let values: [(String, String)] = [
            // Cheap scalers and no debanding: TV-box friendly, avoids dropped frames at 4K.
            ("profile", "fast"),
            // Rendering: Vulkan via MoltenVK onto our CAMetalLayer, hardware decoding.
            ("vo", "gpu-next"),
            ("gpu-api", "vulkan"),
            ("gpu-context", "moltenvk"),
            ("hwdec", "videotoolbox"),
            // Audio through AVSampleBufferAudioRenderer: it's what Control Center's speaker
            // picker (HomePod, AirPlay) can route, and it follows route changes. Our libmpv
            // patch paces it and accounts for the route's latency (see MPVAudioRouteTiming
            // for tvOS 27). The AudioUnit output (also patched to survive route changes) is
            // the fallback.
            ("ao", "avfoundation,audiounit"),
            // Don't register as mixable audio: Control Center only routes the Now Playing
            // app's audio, and mixable audio never is.
            ("audio-exclusive", "yes"),
            // Measure each scene's real brightness when tone mapping HDR to SDR. Static
            // metadata (mastered for 1000–4000 nits) makes most scenes far too dark.
            ("hdr-compute-peak", "yes"),
            // Bounded network cache keeps memory predictable on Apple TV.
            ("cache", "yes"),
            ("demuxer-max-bytes", "64MiB"),
            ("demuxer-max-back-bytes", "16MiB"),
            ("network-timeout", "10"),
            // Join a channel at the keyframe before the live position instead of
            // decoding up to the exact second: starts sooner, a second or two early.
            ("hr-seek", "no"),
            // Fallback only: the server's per-user track selection (see MPVTrackSelector)
            // overrides these once the file loads. Without it, behave like Plex's
            // "shown with foreign audio": subtitles in
            // the viewer's language appear when the audio is in another language; when the
            // audio already matches, only forced subtitles (signs, foreign dialogue) show.
            // A file's default track in some other language is never picked.
            ("subs-match-os-language", "yes"),
            ("subs-fallback", "no"),
            ("subs-fallback-forced", "yes"),
            ("subs-with-matching-audio", "forced"),
            // Behave like an embedded engine, not a desktop player.
            ("idle", "yes"),
            ("keep-open", "no"),
            ("input-default-bindings", "no"),
            ("ytdl", "no"),
            ("terminal", "no"),
            ("audio-client-name", "RetroGuide.TV"),
            // Check the server's certificate: stream addresses carry its access token.
            // Without this, FFmpeg would hand them to anyone presenting a certificate.
            ("tls-verify", "yes"),
            (streamProtocols, secureProtocols),
            (demuxerProtocols, secureProtocols),
        ]
        static let streamProtocols = "stream-lavf-o"
        static let demuxerProtocols = "demuxer-lavf-o"
        static let secureProtocols = "protocol_whitelist=[https,tls,tcp,crypto,data,file]," + reconnect
        /// Only for a stream that is itself a plain-HTTP address the viewer allowed
        /// (home network or VPN): an HTTPS stream can never fall back to HTTP.
        static let plainProtocols = "protocol_whitelist=[http,https,tls,tcp,crypto,data,file]," + reconnect
        /// A dropped connection picks up where it left off (a ranged request to the
        /// same address) instead of ending the file. Bounded, so a server that's
        /// really gone still ends the stream and the tuner rejoins or retries.
        static let reconnect = "reconnect=1,reconnect_streamed=1,reconnect_on_network_error=1,"
            + "reconnect_delay_max=2,reconnect_delay_total_max=8,reconnect_max_retries=4"
        /// FFmpeg's TLS (GnuTLS) can't read Apple's trust store, so it checks against
        /// a bundled copy of Mozilla's (see Tools/CABundle).
        static let certificateAuthoritiesFile = "tls-ca-file"
        static let certificateAuthorities = (name: "cacert", type: "pem")
        /// Outputs HDR as HDR instead of tone mapping it to standard range.
        static let colorspaceHint = "target-colorspace-hint"
        static let targetPrimaries = "target-prim"
        static let targetTransfer = "target-trc"
        static let referenceWhite = "hdr-reference-white"
        enum TargetColorspace {
            case display
            case standardRange

            /// Rec. 709 colors with a TV's standard gamma, or whatever the display reports.
            var primaries: String { self == .standardRange ? "bt.709" : "auto" }
            var transfer: String { self == .standardRange ? "bt.1886" : "auto" }
            /// The HDR brightness (nits) shown as SDR white. mpv's default (203) leaves
            /// most scenes flat and dim on an SDR TV; 120 lifts faces and highlights
            /// without clipping (measured on Dolby Vision and HDR10 test frames).
            var referenceWhite: String { self == .standardRange ? "120" : "auto" }
        }
        /// The Simulator's Metal driver rejects the large shared buffers libplacebo
        /// (vo=gpu-next) allocates when uploading software-decoded frames (AV1,
        /// MPEG-4, RealVideo…), aborting the app. The classic renderer uploads
        /// differently and works there. Devices keep gpu-next.
        ///
        /// iPhone and iPad show HDR on their own displays (EDR), so HDR is
        /// always passed through there. Apple TV passes it through only while
        /// the TV is in an HDR mode (see `setHDROutput`).
        #if targetEnvironment(simulator)
        static let platformValues: [(String, String)] = [("vo", "gpu")]
        #elseif os(iOS)
        static let platformValues: [(String, String)] = [(colorspaceHint, "yes")]
        #else
        static let platformValues: [(String, String)] = []
        #endif
        static let startPositionProperty = "start"
        static let noStartPosition = "none"
        static let windowID = "wid"
        static let trackListProperty = "track-list"
        static let positionProperty = "time-pos"
        /// True while playback waits for the network cache to refill.
        static let pausedForCacheProperty = "paused-for-cache"
        static let subtitleDelayProperty = "sub-delay"
        static let pauseProperty = "pause"
        /// The audio track that is playing, and the choice the next file starts with.
        static let audioTrack = "aid"
        static let audioTrackOption = "options/aid"
        static let maxBytesProperty = "demuxer-max-bytes"
        static let readaheadProperty = "demuxer-readahead-secs"
        /// libmpv log verbosity forwarded to the unified log in debug builds.
        static let debugLogLevel = "info"
        static let logFile = "log-file"
        static let mute = "mute"
        /// Whether one audio output is kept across files.
        static let gaplessAudio = "gapless-audio"
        static let disabled = "no"
        /// Seconds to shift sound against the picture (negative plays it earlier).
        static let audioDelay = "audio-delay"
        static let enabled = "yes"
        static let logFileName = "mpv.log"
        /// Where a debug play-URL override starts, well inside any episode.
        static let debugOverrideStart = "60"
    }

    private static let logger = Logger(subsystem: "com.adamhunt.retroguide", category: "mpv")

    var position: TimeInterval? {
        guard let handle else { return nil }
        var value: Double = .zero
        guard mpv_get_property(handle, Option.positionProperty, MPV_FORMAT_DOUBLE, &value) >= .zero,
              value.isFinite else { return nil }
        return value
    }

    var onEvent: EventHandler?

    // mpv holds an unretained window ID until its video thread shuts down.
    private let renderLayer: CAMetalLayer
    private var handle: OpaquePointer?
    private let queue = DispatchQueue(label: "com.adamhunt.retroguide.mpv", qos: .userInitiated)
    /// The load most recently asked for.
    private var currentGeneration = 0
    /// The load whose file mpv is actually playing: events are reported for it.
    /// It changes only when mpv starts that load's file, so events still queued
    /// from the previous file (its end, its last restart) can't pass for the new one.
    private var eventGeneration = 0
    /// Which load each playlist entry came from, learned from loadfile's reply.
    private var entryGenerations: [Int64: Int] = [:]
    /// Track selection to apply once the file for `currentGeneration` has loaded.
    private var pendingTracks: TrackSelection?
    /// The sidecar subtitles being downloaded for the current selection, added when they arrive.
    private var awaitedSubtitle: URL?
    private let subtitleFiles = SubtitleFileCache.shared
    private let generationLock = NSLock()
    /// What a paused stream goes on with. Used on the main thread.
    private var held: HeldAudio?
    private var audioTrackForNextFile: String?

    private struct HeldAudio {
        let track: String
        /// Chosen while the stream was paused.
        var tracks: TrackSelection?
    }

    init?(layer: CAMetalLayer) {
        renderLayer = layer
        guard let handle = mpv_create() else { return nil }
        self.handle = handle
        var windowID = Int64(Int(bitPattern: Unmanaged.passUnretained(renderLayer).toOpaque()))
        mpv_set_option(handle, Option.windowID, MPV_FORMAT_INT64, &windowID)
        for (name, value) in Option.values + Option.platformValues {
            mpv_set_option_string(handle, name, value)
        }
        if MPVAudioRouteTiming.systemTimesWirelessRoutes {
            // A new audio output for every file (see MPVAudioRouteTiming).
            mpv_set_option_string(handle, Option.gaplessAudio, Option.disabled)
        }
        if let authorities = Bundle.main.path(forResource: Option.certificateAuthorities.name, ofType: Option.certificateAuthorities.type) {
            mpv_set_option_string(handle, Option.certificateAuthoritiesFile, authorities)
        } else {
            // Verification stays on, so streams fail rather than go unchecked.
            assertionFailure("cacert.pem is missing from the app bundle")
        }
        #if DEBUG
        if DebugLaunchOptions.isMuted {
            mpv_set_option_string(handle, Option.mute, Option.enabled)
        }
        if let audioDelay = DebugLaunchOptions.audioDelay {
            mpv_set_option_string(handle, Option.audioDelay, audioDelay)
        }
        if DebugLaunchOptions.probesAudio,
           let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first {
            mpv_set_option_string(handle, Option.logFile, folder.appending(path: Option.logFileName).path)
        }
        mpv_request_log_messages(handle, Option.debugLogLevel)
        for property in Diagnostics.observedProperties {
            mpv_observe_property(handle, .zero, property, MPV_FORMAT_INT64)
        }
        #endif
        mpv_observe_property(handle, .zero, Option.pausedForCacheProperty, MPV_FORMAT_FLAG)
        guard mpv_initialize(handle) >= .zero else {
            mpv_terminate_destroy(handle)
            self.handle = nil
            return nil
        }
        mpv_set_wakeup_callback(handle, { context in
            guard let context else { return }
            Unmanaged<MPVCore>.fromOpaque(context).takeUnretainedValue().drainEvents()
        }, Unmanaged.passUnretained(self).toOpaque())
    }

    deinit {
        guard let handle else { return }
        mpv_set_wakeup_callback(handle, nil, nil)
        mpv_terminate_destroy(handle)
    }

    // MARK: - Commands

    /// Loads `url`, optionally starting at `startPosition` seconds. When the server
    /// supplied a track selection it is applied as soon as the file has loaded.
    func load(_ url: URL, startPosition: TimeInterval?, tracks: TrackSelection?, buffer: BufferProfile, generation: Int) {
        guard let handle else { return }
        setGeneration(generation, tracks: tracks)
        let cache = MPVBufferSettings(buffer)
        mpv_set_property_string(handle, Option.maxBytesProperty, cache.maxBytes)
        mpv_set_property_string(handle, Option.readaheadProperty, cache.readaheadSeconds)
        var start = startPosition.map { String(format: "%.1f", $0) } ?? Option.noStartPosition
        if DebugLaunchOptions.playURLOverride != nil {
            start = DebugLaunchOptions.playStartOverride ?? Option.debugOverrideStart
        }
        mpv_set_property_string(handle, Option.startPositionProperty, start)
        if DebugLaunchOptions.audioDelay == nil {
            mpv_set_property_string(handle, Option.audioDelay, MPVAudioRouteTiming.audioDelay)
        }
        // A released background stream may have left the player paused.
        held = nil
        if let audioTrackForNextFile {
            mpv_set_property_string(handle, Option.audioTrack, audioTrackForNextFile)
        }
        audioTrackForNextFile = nil
        mpv_set_property_string(handle, Option.pauseProperty, Option.disabled)
        let file = DebugLaunchOptions.playURLOverride ?? url
        let protocols = file.scheme?.lowercased() == "http" ? Option.plainProtocols : Option.secureProtocols
        mpv_set_property_string(handle, Option.streamProtocols, protocols)
        mpv_set_property_string(handle, Option.demuxerProtocols, protocols)
        command(["loadfile", file.absoluteString, "replace"], replyTag: LoadReply.tag | UInt64(UInt32(truncatingIfNeeded: generation)))
    }

    /// loadfile replies carry this tag with the load's generation in the low bits.
    private enum LoadReply {
        static let tag: UInt64 = 0x4C4F_4144 << 32
        static let tagMask: UInt64 = 0xFFFF_FFFF << 32
        static let entryIDKey = "playlist_entry_id"
    }

    func stop() {
        command(["stop"])
    }

    /// Switches audio and subtitles on the file that's playing (or, while it's
    /// still loading, replaces the selection it will start with).
    func selectTracks(_ tracks: TrackSelection) {
        guard let handle else { return }
        generationLock.lock()
        let isLoading = pendingTracks != nil
        if isLoading {
            pendingTracks = tracks
        }
        generationLock.unlock()
        guard !isLoading else { return }
        guard held == nil else {
            held?.tracks = tracks
            return
        }
        apply(tracks, handle: handle)
    }

    /// Pausing also closes the sound output. An open one starts itself again when
    /// the output changes, for example when another app takes the microphone of
    /// the headphones. A file that is still loading has none yet, and mpv still
    /// names the audio track of the file before it.
    func setPaused(_ paused: Bool) {
        guard let handle else { return }
        if paused {
            mpv_set_property_string(handle, Option.pauseProperty, Option.enabled)
            guard held == nil, !isLoading, let track = string(Option.audioTrack) else { return }
            held = HeldAudio(track: track)
            audioTrackForNextFile = audioTrackForNextFile ?? string(Option.audioTrackOption)
            mpv_set_property_string(handle, Option.audioTrack, Option.disabled)
        } else {
            if let held {
                self.held = nil
                mpv_set_property_string(handle, Option.audioTrack, held.track)
                if let tracks = held.tracks { apply(tracks, handle: handle) }
            }
            mpv_set_property_string(handle, Option.pauseProperty, Option.disabled)
        }
    }

    private func string(_ property: String) -> String? {
        guard let handle, let value = mpv_get_property_string(handle, property) else { return nil }
        defer { mpv_free(value) }
        return String(cString: value)
    }

    /// Shows subtitles `seconds` later (earlier when negative). mpv keeps it across files.
    func setSubtitleDelay(_ seconds: TimeInterval) {
        guard let handle else { return }
        var delay = seconds
        let status = mpv_set_property(handle, Option.subtitleDelayProperty, MPV_FORMAT_DOUBLE, &delay)
        if status < .zero {
            Self.logger.error("Could not set subtitle timing: \(String(cString: mpv_error_string(status)), privacy: .public)")
        }
    }

    /// Passes HDR through to the display (`true`) or tone maps it to standard range.
    /// For standard range the target is stated explicitly: left to guess from the
    /// Metal layer, mpv outputs wide-gamut HDR values that look dark and washed out
    /// on an SDR TV (Dolby Vision profile 5 especially).
    func setHDROutput(_ enabled: Bool) {
        guard let handle else { return }
        mpv_set_property_string(handle, Option.colorspaceHint, enabled ? "yes" : "no")
        let target = enabled ? Option.TargetColorspace.display : Option.TargetColorspace.standardRange
        mpv_set_property_string(handle, Option.targetPrimaries, target.primaries)
        mpv_set_property_string(handle, Option.targetTransfer, target.transfer)
        mpv_set_property_string(handle, Option.referenceWhite, target.referenceWhite)
    }

    private func command(_ arguments: [String], replyTag: UInt64 = .zero) {
        guard let handle else { return }
        let cStrings = arguments.map { strdup($0) }
        defer { cStrings.forEach { free($0) } }
        var pointers = cStrings.map { UnsafePointer<CChar>($0) } + [nil]
        mpv_command_async(handle, replyTag, &pointers)
    }

    // MARK: - Events

    private func setGeneration(_ generation: Int, tracks: TrackSelection?) {
        generationLock.lock()
        currentGeneration = generation
        pendingTracks = tracks
        awaitedSubtitle = nil
        generationLock.unlock()
    }

    /// Whether the latest load has not started, or its tracks have yet to be chosen.
    private var isLoading: Bool {
        generationLock.lock()
        defer { generationLock.unlock() }
        return pendingTracks != nil || eventGeneration != currentGeneration
    }

    private func takePendingTracks() -> TrackSelection? {
        generationLock.lock()
        defer { generationLock.unlock() }
        // The tracks belong to the latest load: not to an earlier file finishing loading.
        guard eventGeneration == currentGeneration else { return nil }
        let tracks = pendingTracks
        pendingTracks = nil
        return tracks
    }

    /// Selects the server's audio/subtitle tracks for the file that just loaded.
    private func applyPendingTracks(_ handle: OpaquePointer) {
        guard let tracks = takePendingTracks() else { return }
        apply(tracks, handle: handle)
    }

    /// Applies `tracks` to the loaded file. Sidecar subtitles not downloaded yet
    /// start off and are added once the file arrives, so they never hold up the picture.
    private func apply(_ tracks: TrackSelection, handle: OpaquePointer) {
        var selection = tracks
        var download: URL?
        if case let .external(url) = tracks.subtitle {
            if let file = subtitleFiles.cachedFile(for: url) {
                selection = TrackSelection(audioStreamIndex: tracks.audioStreamIndex, subtitle: .external(file))
            } else {
                selection = TrackSelection(audioStreamIndex: tracks.audioStreamIndex, subtitle: .none)
                download = url
            }
        }
        generationLock.lock()
        awaitedSubtitle = download
        let generation = currentGeneration
        generationLock.unlock()
        run(selection, handle: handle)
        guard let download else { return }
        Task { [weak self, subtitleFiles] in
            guard let file = await subtitleFiles.download(download) else {
                Self.logger.error("Subtitles could not be downloaded; playing without them")
                return
            }
            self?.addDownloadedSubtitle(file, for: download, generation: generation)
        }
    }

    /// Adds subtitles that finished downloading, unless the channel or the choice changed meanwhile.
    private func addDownloadedSubtitle(_ file: URL, for url: URL, generation: Int) {
        guard let handle else { return }
        generationLock.lock()
        let isStillWanted = currentGeneration == generation && awaitedSubtitle == url
        if isStillWanted {
            awaitedSubtitle = nil
        }
        generationLock.unlock()
        guard isStillWanted else { return }
        run(TrackSelection(audioStreamIndex: nil, subtitle: .external(file)), handle: handle)
    }

    private func run(_ selection: TrackSelection, handle: OpaquePointer) {
        guard let rawTrackList = mpv_get_property_string(handle, Option.trackListProperty) else { return }
        let trackList = String(cString: rawTrackList)
        mpv_free(rawTrackList)
        MPVTrackSelector.commands(for: selection, trackListJSON: trackList).forEach { command($0) }
    }

    /// The load events are reported for: the file mpv is playing.
    private var generation: Int {
        generationLock.lock()
        defer { generationLock.unlock() }
        return eventGeneration
    }

    /// Notes which load a playlist entry came from, and when its file starts,
    /// reports events for that load from then on. A file whose load reply hasn't
    /// arrived yet counts as the latest load, as before.
    private func track(_ event: mpv_event) {
        switch event.event_id {
        case MPV_EVENT_COMMAND_REPLY:
            guard event.error >= .zero, event.reply_userdata & LoadReply.tagMask == LoadReply.tag,
                  let entry = Self.playlistEntryID(inReply: event) else { return }
            let generation = Int(Int32(truncatingIfNeeded: UInt32(truncatingIfNeeded: event.reply_userdata)))
            generationLock.lock()
            entryGenerations[entry] = generation
            generationLock.unlock()
        case MPV_EVENT_START_FILE:
            guard let entry = event.data?.assumingMemoryBound(to: mpv_event_start_file.self).pointee.playlist_entry_id else { return }
            generationLock.lock()
            eventGeneration = entryGenerations[entry] ?? currentGeneration
            generationLock.unlock()
        case MPV_EVENT_END_FILE:
            guard let entry = event.data?.assumingMemoryBound(to: mpv_event_end_file.self).pointee.playlist_entry_id else { return }
            generationLock.lock()
            entryGenerations[entry] = nil
            generationLock.unlock()
        default:
            break
        }
    }

    private static func playlistEntryID(inReply event: mpv_event) -> Int64? {
        guard let reply = event.data?.assumingMemoryBound(to: mpv_event_command.self).pointee,
              reply.result.format == MPV_FORMAT_NODE_MAP,
              let list = reply.result.u.list?.pointee, let keys = list.keys, let values = list.values else { return nil }
        for index in 0..<Int(list.num) {
            guard let key = keys[index], String(cString: key) == LoadReply.entryIDKey, values[index].format == MPV_FORMAT_INT64 else { continue }
            return values[index].u.int64
        }
        return nil
    }

    private func drainEvents() {
        queue.async { [weak self] in
            guard let self, let handle = self.handle else { return }
            while let event = mpv_wait_event(handle, .zero), event.pointee.event_id != MPV_EVENT_NONE {
                Self.log(event.pointee)
                self.track(event.pointee)
                if event.pointee.event_id == MPV_EVENT_FILE_LOADED {
                    applyPendingTracks(handle)
                }
                if event.pointee.event_id == MPV_EVENT_VIDEO_RECONFIG, let format = MPVVideoFormat.read(from: handle) {
                    onEvent?(.format(format), generation)
                }
                if event.pointee.event_id == MPV_EVENT_VIDEO_RECONFIG, let aspectRatio = MPVVideoFormat.aspectRatio(from: handle) {
                    onEvent?(.aspectRatio(aspectRatio), generation)
                }
                if let mapped = Self.map(event.pointee) {
                    onEvent?(mapped, generation)
                }
            }
        }
    }

    /// Playback health counters logged in debug builds.
    private enum Diagnostics {
        static let observedProperties = ["frame-drop-count", "decoder-frame-drop-count", "vo-delayed-frame-count"]
    }

    private static func log(_ event: mpv_event) {
        #if DEBUG
        if event.event_id == MPV_EVENT_PROPERTY_CHANGE,
           let property = event.data?.assumingMemoryBound(to: mpv_event_property.self).pointee,
           property.format == MPV_FORMAT_INT64,
           let value = property.data?.assumingMemoryBound(to: Int64.self).pointee {
            logger.notice("stat \(String(cString: property.name), privacy: .public)=\(value)")
        } else if event.event_id == MPV_EVENT_LOG_MESSAGE {
            // Player messages can contain authenticated URLs or request headers.
            // Keep raw messages out of logs, including development builds.
            return
        } else if let name = mpv_event_name(event.event_id) {
            logger.notice("event \(String(cString: name), privacy: .public)")
        }
        #endif
    }

    private static func map(_ event: mpv_event) -> PlaybackEvent? {
        switch event.event_id {
        case MPV_EVENT_PROPERTY_CHANGE:
            guard let property = event.data?.assumingMemoryBound(to: mpv_event_property.self).pointee,
                  property.format == MPV_FORMAT_FLAG,
                  String(cString: property.name) == Option.pausedForCacheProperty,
                  let flag = property.data?.assumingMemoryBound(to: Int32.self).pointee else { return nil }
            return .buffering(flag != .zero)
        case MPV_EVENT_PLAYBACK_RESTART:
            return .playing
        case MPV_EVENT_END_FILE:
            guard let data = event.data?.assumingMemoryBound(to: mpv_event_end_file.self).pointee else { return nil }
            switch data.reason {
            case MPV_END_FILE_REASON_EOF:
                return .ended
            case MPV_END_FILE_REASON_ERROR:
                let message = mpv_error_string(data.error).map { String(cString: $0) } ?? String(localized: "Playback error")
                // Loading failed: the stream couldn't be read from the server.
                // Anything else is the file itself (format, tracks, decoding).
                let reason: UsageEvent.FailureReason = data.error == MPV_ERROR_LOADING_FAILED.rawValue ? .unreachable : .player
                return .failed(String(localized: "The video couldn't be played (\(message)).", comment: "The player's technical error message, in parentheses"),
                               reason)
            default:
                return nil
            }
        default:
            return nil
        }
    }
}

/// Network cache sizes per ``BufferProfile``. Extended buffering reads far
/// ahead to ride out slow or uneven connections to remote servers.
struct MPVBufferSettings {
    let maxBytes: String
    let readaheadSeconds: String

    init(_ profile: BufferProfile) {
        switch profile {
        case .standard:
            maxBytes = "64MiB"
            readaheadSeconds = "20"
        case .extended:
            maxBytes = "192MiB"
            readaheadSeconds = "120"
        }
    }
}
