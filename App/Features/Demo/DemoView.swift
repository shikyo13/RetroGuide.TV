import RetroGuideKit
import SwiftUI

/// The demo: a guide with three channels of sample films, watched in the
/// guide or full screen. Connecting a library is always one step away.
struct DemoView: View {
    let session: DemoSession
    let onConnect: (ServerKind) -> Void
    let onExit: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    @State private var previewFrame: CGRect?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if !session.isFullScreen {
                DemoGuideView(
                    session: session,
                    onWatch: watch,
                    onConnect: connect,
                    onExit: onExit
                )
                .transition(.opacity)
            }
            picture
            if session.isFullScreen {
                PlayerChromeView(
                    tuner: session.tuner,
                    onOpenGuide: closeFullScreen,
                    onGoBack: closeFullScreen,
                    onConnectLibrary: closeFullScreenToConnect
                )
                .transition(.opacity)
            }
        }
        .onPreferenceChange(LivePreviewFrameKey.self) { frame in
            // None while full screen: the picture returns to where it was.
            if let frame { previewFrame = frame }
        }
        .animation(DesignTokens.Motion.pictureInPicture, value: session.isFullScreen)
        .environment(\.artworkResolver, session.artwork)
        #if os(iOS)
        .keepsScreenAwake()
        .statusBarHidden(session.isFullScreen)
        .persistentSystemOverlays(session.isFullScreen ? .hidden : .automatic)
        #endif
        .onAppear(perform: session.start)
        .onDisappear(perform: session.end)
        .onChange(of: scenePhase) { _, phase in session.scenePhaseChanged(to: phase) }
    }

    private var picture: some View {
        GeometryReader { screen in
            LiveVideoStack(tuner: session.tuner, window: session.isFullScreen ? nil : previewFrame ?? .zero, screen: screen.size)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private func watch(_ channel: Channel) {
        session.tuner.tune(to: channel)
        session.isFullScreen = true
    }

    private func closeFullScreen() {
        session.isFullScreen = false
    }

    /// Back to the guide with its Connect buttons, which name both kinds of server.
    private func closeFullScreenToConnect() {
        session.startsOnConnect = true
        closeFullScreen()
    }

    private func connect(_ kind: ServerKind) {
        DemoSession.record(kind == .plex ? .demoConnectPlex : .demoConnectJellyfin)
        onConnect(kind)
    }
}
