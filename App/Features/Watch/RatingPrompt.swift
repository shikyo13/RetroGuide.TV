#if os(iOS)
import RetroGuideKit
import StoreKit
import SwiftUI

/// Requests a rating on a return to the guide after enough watching, or
/// after a Pro purchase.
private struct RatingPrompt: ViewModifier {
    private enum Timing {
        /// How often watching time is saved. Time is counted exactly: a
        /// channel change or a trip to the guide keeps what was watched.
        static let saveInterval: Duration = .seconds(15)
    }

    /// Increases each time the viewer returns to the guide.
    let finishedTasks: Int
    let tuner: Tuner

    @Environment(AppModel.self) private var app
    @Environment(AdsController.self) private var ads
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.requestReview) private var requestReview
    @State private var prompter = RatingPrompter()

    /// A picture is playing on screen: full screen, in the guide's preview
    /// or in the small window over Settings and search.
    private var isCountingWatchTime: Bool {
        scenePhase == .active && tuner.signal == .live
    }

    private func returnedToGuide() {
        // The notice about Pro has this return to the guide to itself.
        guard scenePhase == .active, !app.parentalControls.policy.isEnabled,
              !app.isShowingProNotice, app.proNoticePrice == nil else { return }
        let blockedByAd = ads.isPresentingInterstitial || (app.pro.access.showsAds && ads.isInterstitialDue)
        switch prompter.decisionOnGuideReturn(isPlaying: tuner.signal == .live, blockedByAd: blockedByAd) {
        case .skip:
            break
        case let .deferred(reason):
            app.recordUsage(.ratingDeferred, detail: reason.rawValue)
        case .request:
            prompter.requested()
            app.recordUsage(.ratingRequested)
            requestReview()
        }
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: isCountingWatchTime, initial: true) { _, watching in
                prompter.setWatching(watching)
            }
            .onDisappear { prompter.setWatching(false) }
            .task(id: isCountingWatchTime) {
                guard isCountingWatchTime else { return }
                while !Task.isCancelled {
                    do {
                        try await Task.sleep(for: Timing.saveInterval)
                    } catch { return }
                    prompter.flushWatching()
                }
            }
            .onChange(of: finishedTasks) { returnedToGuide() }
    }
}

extension View {
    /// Asks for an App Store rating now and then (see ``RatingPrompt``).
    func ratingPrompt(finishedTasks: Int, tuner: Tuner) -> some View {
        modifier(RatingPrompt(finishedTasks: finishedTasks, tuner: tuner))
    }
}
#endif
