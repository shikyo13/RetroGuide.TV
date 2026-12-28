import MediaPlayer
import RetroGuideKit
#if os(tvOS)
import UIKit

enum RemotePlaybackNotification {
    static let playPause = Notification.Name("com.adamhunt.retroguide.remote.playpause")
}
#endif

/// Tells the system what's on (Control Center, the lock screen) and makes
/// RetroGuide.TV the Now Playing app. On Apple TV this is what lets the
/// Control Center speaker picker (HomePod, AirPlay) move the app's audio.
@MainActor
final class NowPlayingPublisher {
    struct Actions {
        /// Out of sight only Pause counts. Headphones, a car or the system send
        /// Play to the app that played last, and nobody has asked for a channel then.
        let isInSight: () -> Bool
        let play: () -> Void
        let pause: () -> Void
        let channelUp: () -> Void
        let channelDown: () -> Void
    }

    private enum Rate {
        static let playing = 1.0
        static let stopped = 0.0
    }

    private let center = MPNowPlayingInfoCenter.default()
    private var commandTargets: [(MPRemoteCommand, Any)] = []

    init(actions: Actions) {
        let commands = MPRemoteCommandCenter.shared()
        register(commands.playCommand, when: { actions.isInSight() }) {
            #if os(tvOS)
            if Self.routeForegroundPlayPause() { return }
            #endif
            actions.play()
        }
        register(commands.pauseCommand, when: { true }) {
            #if os(tvOS)
            if Self.routeForegroundPlayPause() { return }
            #endif
            actions.pause()
        }
        register(commands.nextTrackCommand, when: { actions.isInSight() }) { actions.channelUp() }
        register(commands.previousTrackCommand, when: { actions.isInSight() }) { actions.channelDown() }
    }

    isolated deinit {
        for (command, target) in commandTargets {
            command.removeTarget(target)
        }
    }

    /// Publishes the program on `channel`, or clears Now Playing when nothing is on.
    func update(channel: Channel?, program: ScheduledProgram?, isPlaying: Bool, independentPosition: TimeInterval? = nil) {
        guard let channel, let program else {
            center.nowPlayingInfo = nil
            center.playbackState = .stopped
            return
        }
        center.nowPlayingInfo = [
            MPMediaItemPropertyTitle: program.item.headline,
            MPMediaItemPropertyArtist: channel.name,
            MPMediaItemPropertyPlaybackDuration: program.contentEnd.timeIntervalSince(program.start),
            MPNowPlayingInfoPropertyElapsedPlaybackTime: independentPosition ?? Date.now.timeIntervalSince(program.start),
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Rate.playing : Rate.stopped,
            MPNowPlayingInfoPropertyIsLiveStream: independentPosition == nil,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
        ]
        center.playbackState = isPlaying ? .playing : .paused
    }

    #if os(tvOS)
    /// System playback commands can take the Siri Remote press before the
    /// focused view receives it. In the active app it means Last Channel or
    /// the guide's menu shortcut; Control Center keeps normal play and pause.
    private static func routeForegroundPlayPause() -> Bool {
        guard UIApplication.shared.applicationState == .active else { return false }
        NotificationCenter.default.post(name: RemotePlaybackNotification.playPause, object: nil)
        return true
    }
    #endif

    private func register(_ command: MPRemoteCommand, when isAllowed: @escaping @MainActor () -> Bool, perform action: @escaping @MainActor () -> Void) {
        command.isEnabled = true
        let target = command.addTarget { _ in
            MainActor.assumeIsolated {
                guard isAllowed() else { return .noActionableNowPlayingItem }
                action()
                return .success
            }
        }
        commandTargets.append((command, target))
    }
}
