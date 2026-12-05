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

    private var isGoodMoment: Bool {
        scenePhase == .active
            && tuner.signal == .live
            && !ads.isPresentingInterstitial
            && !app.parentalControls.policy.isEnabled
            && !(app.pro.access.showsAds && ads.isInterstitialDue)
    }

    func body(content: Content) -> some View {
        content
            .task(id: isCountingWatchTime) {
                guard isCountingWatchTime else { return }
                var counted = ContinuousClock.now
                while !Task.isCancelled {
                    // Ends early when counting stops; the partial time is still saved.
                    try? await Task.sleep(for: Timing.saveInterval)
                    let now = ContinuousClock.now
                    prompter.recordWatching((now - counted) / .seconds(1))
                    counted = now
                }
            }
            .onChange(of: finishedTasks) {
                guard isGoodMoment, prompter.isRequestDue else { return }
                prompter.requested()
                app.recordUsage(.ratingRequested)
                requestReview()
            }
    }
}

extension View {
    /// Asks for an App Store rating now and then (see ``RatingPrompt``).
    func ratingPrompt(finishedTasks: Int, tuner: Tuner) -> some View {
        modifier(RatingPrompt(finishedTasks: finishedTasks, tuner: tuner))
    }
}
#endif
