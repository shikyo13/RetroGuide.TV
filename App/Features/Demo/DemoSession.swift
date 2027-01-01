import Foundation
import Observation
import RetroGuideKit
import SwiftUI

/// One visit to the demo: its own channels and player. Nothing here reaches
/// the saved lineup, the watch history, widgets or viewing measurements.
@MainActor
@Observable
final class DemoSession {
    /// The setup screen the demo was opened from.
    enum Origin {
        case setup
        /// A Plex account without servers.
        case emptyAccount
    }

    let tuner: Tuner
    let channels = DemoLineup.channels()
    let artwork: ArtworkResolver
    var isFullScreen = false
    /// Apple TV: the guide opens with focus on its Connect buttons.
    var startsOnConnect = false

    @ObservationIgnored private let backgroundHold = BackgroundStreamHold()
    @ObservationIgnored private var hasPlayed = false

    init(engineKind: PlaybackEngineKind, origin: Origin) {
        let client = DemoMediaClient()
        tuner = Tuner(engineKind: engineKind) { _ in client }
        artwork = ArtworkResolver { _, reference, size in client.imageURL(for: reference, size: size) }
        tuner.setChannels(channels, whenEmpty: .serversOffline)
        tuner.onSignalChanged = { [weak self] in self?.notePicture() }
        tuner.onPictureInPictureClosed = { [weak self] in
            guard let tuner = self?.tuner, !tuner.visibility.allowsPlayback else { return }
            tuner.suspend()
        }
        Self.record(.demoStarted)
        if origin == .emptyAccount { Self.record(.demoFromEmptyAccount) }
    }

    func start() {
        guard tuner.channel == nil, let opening = channels.first(where: { $0.id == DemoLineup.openingChannelID }) ?? channels.first else { return }
        tuner.tune(to: opening)
    }

    func end() {
        backgroundHold.cancel()
        tuner.stopWatching()
    }

    func scenePhaseChanged(to phase: ScenePhase) {
        switch phase {
        case .background:
            backgroundHold.enteredBackground(tuner)
        case .active:
            backgroundHold.becameActive(tuner)
            tuner.continueStream()
            tuner.resume()
        default: break
        }
    }

    private func notePicture() {
        guard !hasPlayed, tuner.signal == .live else { return }
        hasPlayed = true
        Self.record(.demoPlayed)
    }

    static func record(_ step: UsageEvent.SetupStep) {
        PurchaseAttribution.shared.record(UsageEvent(.setup, detail: step.rawValue))
    }
}
