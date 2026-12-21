import RetroGuideKit
import SwiftUI

/// The main experience: live TV with the guide and settings layered on top.
///
/// The live picture is a single view: full screen behind the player chrome,
/// inside the guide's preview window, or picture-in-picture over Settings.
struct WatchView: View {
    private enum Overlay: Equatable {
        case none
        case guide
        case search
        case settings

        /// Full-screen TV, unless a development launch option asks for a menu.
        static var initial: Overlay {
            switch DebugLaunchOptions.overlay {
            case .guide: .guide
            case .search: .search
            case .settings: .settings
            case .options, nil: .none
            }
        }
    }

    @Environment(AppModel.self) private var app
    @State private var overlay = Overlay.initial
    @State private var previewFrame: CGRect?
    @State private var screenSize = CGSize.zero
    /// The safe area's frame on screen (see `safeArea`).
    @State private var safeFrame = CGRect.zero
    /// Height of the on-screen keyboard (iPhone and iPad), so the PiP window stays above it.
    @State private var keyboardHeight: CGFloat = .zero
    /// Height of the free version's ad banner under the menus (iPhone and iPad).
    @State private var bannerHeight: CGFloat = .zero
    /// Apple TV: the guide's top row (Search, Settings, Options) can take focus.
    @State private var isGuideTopBarActive = false
    @State private var isShowingOptions = DebugLaunchOptions.overlay == .options
    @State private var guideFocusRequest: GuideFocusRequest?
    @State private var liveControlsFocusSerial = 0
    /// Apple TV: the guide was opened with Back, so it acts as the app's top level.
    @State private var isGuideHome = false
    /// Times the viewer came back to the guide from Settings or Search.
    @State private var finishedTasks = 0

    var body: some View {
        let tuner = app.tuner
        ZStack {
            Color.black.ignoresSafeArea()
            switch overlay {
            case .guide:
                guide(tuner: tuner)
                    .disabled(isShowingOptions)
                    .transition(.opacity)
            case .settings:
                SettingsView(onClose: { overlay = .guide })
                    .transition(.opacity)
            case .search:
                SearchView(onClose: { overlay = .guide }) { channel in
                    tuner.tune(to: channel)
                    overlay = .none
                }
                .transition(.opacity)
            case .none:
                EmptyView()
            }
            liveVideo(tuner: tuner)
            if overlay == .guide, !app.browsingChannels.isEmpty, let previewFrame {
                liveControls(tuner: tuner, pictureFrame: previewFrame)
            }
            #if os(iOS)
            if isPictureInPicture {
                returnToFullScreenTarget
            }
            #endif
            if app.sleepTimer.didExpire {
                VStack(spacing: DesignTokens.Spacing.md) {
                    Text("Sleep timer finished").font(Typography.title)
                    Button("Resume watching") {
                        app.sleepTimer.resumeWatching()
                        tuner.resume()
                    }.buttonStyle(.retroPrimary)
                }
                .panel()
                .padding(DesignTokens.Spacing.lg)
            }
            if overlay == .none && !app.sleepTimer.didExpire {
                PlayerChromeView(
                    tuner: tuner,
                    isActive: !isShowingOptions,
                    onOpenGuide: { isGuideHome = false; overlay = .guide },
                    onGoBack: { isGuideHome = true; overlay = .guide },
                    onOpenOptions: { isShowingOptions = true }
                )
                    .transition(.opacity)
            }
        }
        .alert("Program reminder", isPresented: Binding(get: { app.reminders.due != nil }, set: { if !$0 { app.reminders.due = nil } }), presenting: app.reminders.due) { reminder in
            Button("Watch now") {
                if let url = WhatsOnStore.url(forChannel: reminder.channelID) { app.open(url); overlay = .none }
                app.reminders.due = nil
            }
            Button("Dismiss", role: .cancel) { app.reminders.due = nil }
        } message: { reminder in
            Text("\(reminder.title) is starting on \(app.channelLabel(for: reminder)).")
        }
        .alert("Reminders", isPresented: Binding(get: { app.reminders.message != nil }, set: { if !$0 { app.reminders.message = nil } })) {
            Button("OK", role: .cancel) { app.reminders.message = nil }
        } message: { Text(app.reminders.message ?? "") }
        .alert("Server not added", isPresented: Binding(get: { app.serverNotSaved != nil }, set: { if !$0 { app.serverNotSaved = nil } })) {
            Button("OK", role: .cancel) { app.serverNotSaved = nil }
        } message: { Text(app.serverNotSaved ?? "") }
        .onAppear {
            // A library with no schedulable programs has nothing to show full screen.
            if overlay == .none, app.visibleChannels.isEmpty {
                overlay = .guide
            }
        }
        .onChange(of: tuner.returnToGuideRequest) { overlay = .guide }
        .watchOptions(isPresented: $isShowingOptions, tuner: tuner)
        #if os(iOS)
        .freeVersionAds(isWatchingFullScreen: overlay == .none, isGuideOpen: overlay == .guide, tuner: tuner, bannerHeight: $bannerHeight)
        .ratingPrompt(finishedTasks: finishedTasks, tuner: tuner)
        #endif
        .onChange(of: overlay) { _, current in
            isGuideTopBarActive = false
            isShowingOptions = false
            if current == .guide, !app.visibleChannels.isEmpty {
                finishedTasks += 1
            }
        }
        .onPreferenceChange(LivePreviewFrameKey.self) { frame in
            previewFrame = frame
        }
        .background {
            // Spans the whole screen, so it reports the full size.
            GeometryReader { _ in
                Color.clear
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { screenSize = $0 }
            }
            .ignoresSafeArea()
        }
        .background {
            // Where the safe area sits on screen. Reading the insets from the
            // full-screen reader above reports zero on iPhone Duo, whose camera
            // column and home indicator area the layout still keeps clear of.
            GeometryReader { _ in
                Color.clear
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { safeFrame = $0 }
            }
            .ignoresSafeArea(.keyboard)
        }
        #if os(iOS)
        .background {
            // Ignores only the container safe area, so its bottom inset is the keyboard.
            GeometryReader { _ in
                Color.clear
                    .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { keyboardHeight = $0 }
            }
            .ignoresSafeArea(.container)
        }
        #endif
        .environment(\.pictureInPictureClearance, pictureInPictureClearance)
        .environment(\.adBannerClearance, bannerHeight)
        #if os(iOS)
        .statusBarHidden(overlay == .none)
        .persistentSystemOverlays(overlay == .none ? .hidden : .automatic)
        .keepsScreenAwake(enabled: !app.sleepTimer.didExpire)
        #endif
        .animation(DesignTokens.Motion.pictureInPicture, value: overlay)
        .animation(DesignTokens.Motion.pictureInPicture, value: previewFrame)
        #if DEBUG
        .task { await debugAutoTune(tuner: tuner) }
        #endif
    }

    #if DEBUG
    /// Picks the next channel from the guide after a delay (``DebugLaunchOptions/autoTuneDelay``).
    private func debugAutoTune(tuner: Tuner) async {
        guard let delay = DebugLaunchOptions.autoTuneDelay else { return }
        try? await Task.sleep(for: delay)
        let channels = app.visibleChannels
        guard let current = channels.firstIndex(where: { $0.id == tuner.channel?.id }) else { return }
        tuner.tune(to: channels[(current + 1) % channels.count])
        overlay = .none
    }
    #endif

    /// Full screen, the guide's preview window, or PiP in the bottom-right corner over Settings.
    private func liveVideo(tuner: Tuner) -> some View {
        GeometryReader { screen in
            LiveVideoStack(tuner: tuner, window: frame(in: screen.size), screen: screen.size)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private func frame(in screen: CGSize) -> CGRect? {
        switch overlay {
        case .none: nil
        case .guide: app.browsingChannels.isEmpty ? WatchLayout.pictureInPictureFrame(in: screen, safeArea: pictureInPictureSafeArea) : previewFrame
        case .settings, .search: WatchLayout.pictureInPictureFrame(in: screen, safeArea: pictureInPictureSafeArea)
        }
    }

    private var isPictureInPicture: Bool {
        overlay == .settings || overlay == .search || (overlay == .guide && app.browsingChannels.isEmpty)
    }

    /// The screen's safe-area insets, from where the safe area sits within it.
    private var safeArea: EdgeInsets {
        guard safeFrame != .zero, screenSize != .zero else { return EdgeInsets() }
        return EdgeInsets(
            top: max(safeFrame.minY, .zero),
            leading: max(safeFrame.minX, .zero),
            bottom: max(screenSize.height - safeFrame.maxY, .zero),
            trailing: max(screenSize.width - safeFrame.maxX, .zero)
        )
    }

    /// Room menus leave for the PiP window. The window sits above the free
    /// version's banner, so in portrait the banner's height is added: otherwise
    /// a page's last lines can't scroll out from under the window.
    private var pictureInPictureClearance: EdgeInsets {
        var clearance = WatchLayout.pictureInPictureClearance(in: screenSize)
        if clearance.bottom > .zero { clearance.bottom += bannerHeight }
        return clearance
    }

    /// Apple TV's PiP insets already account for overscan. On iPhone and iPad
    /// the window also moves up above the on-screen keyboard.
    private var pictureInPictureSafeArea: EdgeInsets {
        var insets = PlatformMetric.value(tv: EdgeInsets(), touch: safeArea)
        insets.bottom = max(insets.bottom + bannerHeight, keyboardHeight)
        return insets
    }

    #if os(iOS)
    /// Tapping the PiP window goes back to watching full screen.
    private var returnToFullScreenTarget: some View {
        GeometryReader { screen in
            let window = WatchLayout.pictureInPictureFrame(in: screen.size, safeArea: pictureInPictureSafeArea)
            Button {
                overlay = .none
            } label: {
                Color.clear
            }
            .buttonStyle(InvisibleButtonStyle())
            .frame(width: window.width, height: window.height)
            .offset(x: window.minX, y: window.minY)
            .accessibilityLabel("Watch full screen")
        }
        .ignoresSafeArea()
    }
    #endif

    /// The guide's controls on the live picture (above the video layer).
    private func liveControls(tuner: Tuner, pictureFrame: CGRect) -> some View {
        var controls = GuideLiveControls(
            pictureFrame: pictureFrame,
            isTopBarActive: isGuideTopBarActive,
            isShowingOptions: $isShowingOptions,
            focusSerial: liveControlsFocusSerial,
            onCloseGuide: isGuideHome ? nil : { overlay = .none }
        )
        #if os(tvOS)
        controls.onMoveOut = moveFocusFromLiveControls
        #endif
        return controls
    }

    #if os(tvOS)
    /// Up or Right from the picture's controls returns to Search, Down to the grid.
    private func moveFocusFromLiveControls(_ direction: MoveCommandDirection) {
        let serial = (guideFocusRequest?.serial ?? .zero) + 1
        switch direction {
        case .up, .right: guideFocusRequest = GuideFocusRequest(target: .topBar, serial: serial)
        case .down: guideFocusRequest = GuideFocusRequest(target: .grid, serial: serial)
        default: break
        }
    }
    #endif

    private func guide(tuner: Tuner) -> some View {
        GuideView(
            channels: app.browsingChannels,
            lineupRevision: app.lineupRevision,
            isTopBarActive: $isGuideTopBarActive,
            focusRequest: guideFocusRequest,
            tuner: tuner,
            actions: GuideActions(
                onTune: { channel in
                    tuner.tune(to: channel)
                    overlay = .none
                },
                onClose: { overlay = .none },
                onOpenSearch: { overlay = .search },
                onOpenSettings: { overlay = .settings },
                onFocusLiveControls: { liveControlsFocusSerial += 1 },
                leavesAppOnBack: isGuideHome
            )
        )
    }
}
