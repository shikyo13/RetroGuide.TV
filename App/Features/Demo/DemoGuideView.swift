import RetroGuideKit
import SwiftUI

/// The demo's program guide, with the live picture, the sample channels and
/// the buttons for connecting a library.
struct DemoGuideView: View {
    #if os(tvOS)
    private enum Focus: Hashable {
        case plex
        case jellyfin
        case exit
        case grid
    }
    #endif

    private enum Layout {
        #if os(tvOS)
        static let previewHeight: CGFloat = 480
        static let visibleSlots = 2
        #else
        /// What the details, channels and header need below a picture across the
        /// full width. Landscape and short screens (iPhone SE) have less, and
        /// keep the picture beside the details.
        static let heightBesidesPicture: CGFloat = 430
        #endif
    }

    let session: DemoSession
    let onWatch: (Channel) -> Void
    let onConnect: (ServerKind) -> Void
    let onExit: () -> Void

    @State private var model: GuideModel
    @Environment(\.theme) private var theme
    @Environment(\.isNarrowLayout) private var isNarrowLayout
    #if os(tvOS)
    @FocusState private var focus: Focus?
    @State private var isHeaderFocusable = false
    #endif

    init(
        session: DemoSession,
        onWatch: @escaping (Channel) -> Void,
        onConnect: @escaping (ServerKind) -> Void,
        onExit: @escaping () -> Void
    ) {
        self.session = session
        self.onWatch = onWatch
        self.onConnect = onConnect
        self.onExit = onExit
        _model = State(initialValue: GuideModel(
            channels: session.channels,
            focusedChannelID: session.tuner.channel?.id ?? DemoLineup.openingChannelID
        ))
    }

    var body: some View {
        layout
            .screenBackground()
            .followsLiveTime(model)
            // Short films end between two updates: the details change with the picture.
            .onChange(of: session.tuner.program?.id) { model.followLiveTime() }
            .animation(DesignTokens.Motion.quickEase, value: model.focusedRow)
            .animation(DesignTokens.Motion.quickEase, value: model.windowStart)
    }

    private var credit: some View {
        Text("Sample films © Blender Foundation, CC BY")
            .font(Typography.micro)
            .foregroundStyle(theme.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var demoTag: some View {
        Text("Demo", comment: "Label beside the logo while the demo with sample films is open")
            .font(Typography.captionEmphasis)
            .foregroundStyle(theme.accentSecondary)
            .padding(.horizontal, DesignTokens.Spacing.sm)
            .padding(.vertical, DesignTokens.Spacing.xxs)
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.Radius.small)
                    .strokeBorder(theme.accentSecondary, lineWidth: DesignTokens.Stroke.thin)
            )
            .fixedSize()
    }

    private func watchFocusedChannel() {
        if let channel = model.focusedChannel { onWatch(channel) }
    }

    @ViewBuilder
    private var connectButtons: some View {
        connectButton("Connect Plex", kind: .plex)
        connectButton("Connect Jellyfin", kind: .jellyfin)
    }

    private func connectButton(_ title: LocalizedStringKey, kind: ServerKind) -> some View {
        Button(title, systemImage: "link") { onConnect(kind) }
            .buttonStyle(.retroPrimary)
            #if os(tvOS)
            .focused($focus, equals: kind == .plex ? .plex : .jellyfin)
            #endif
            .accessibilityIdentifier(kind == .plex ? "demo-connect-plex" : "demo-connect-jellyfin")
    }

    #if os(tvOS)
    // MARK: - Apple TV

    private var layout: some View {
        VStack(spacing: DesignTokens.Spacing.md) {
            header
            GuidePreviewPanel(
                tuner: session.tuner,
                channel: model.focusedChannel,
                program: model.focusedProgram,
                height: Layout.previewHeight
            )
            Button(action: watchFocusedChannel) {
                GuideGridView(model: model, tunedChannelID: session.tuner.channel?.id, showsFocus: focus == .grid, rows: session.channels.count)
            }
            .buttonStyle(InvisibleButtonStyle())
            .crtEffect(isFullScreen: false)
            .focused($focus, equals: .grid)
            .onMoveCommand(perform: moveInGrid)
            .accessibilityIdentifier("demo-guide")
            credit
            Spacer(minLength: .zero)
        }
        .remoteExitCommand(perform: goBack)
        .onAppear {
            model.setVisibleSlots(Layout.visibleSlots)
            if session.startsOnConnect {
                session.startsOnConnect = false
                focusHeader()
            } else {
                focus = .grid
            }
        }
        .onChange(of: focus) { _, newFocus in
            if newFocus == .grid { isHeaderFocusable = false }
        }
    }

    private var header: some View {
        HStack(spacing: DesignTokens.Spacing.lg) {
            BrandMark()
                .fixedSize()
            demoTag
            Spacer(minLength: DesignTokens.Spacing.sm)
            connectButtons
            Button("Exit Demo", systemImage: "xmark", action: onExit)
                .buttonStyle(.retro)
                .focused($focus, equals: .exit)
                .accessibilityIdentifier("demo-exit")
        }
        .lineLimit(1)
        .crtEffect(isFullScreen: false)
        .disabled(!isHeaderFocusable)
        .onMoveCommand { direction in
            if direction == .down { focus = .grid }
        }
    }

    private func moveInGrid(_ direction: MoveCommandDirection) {
        switch direction {
        case .up:
            if !model.moveUp() { focusHeader() }
        case .down: model.moveDown()
        case .left: model.moveLeft()
        case .right: model.moveRight()
        @unknown default: break
        }
    }

    /// As in the guide: Back goes to the top row first, then leaves.
    private func goBack() {
        if focus == .grid {
            focusHeader()
        } else {
            onExit()
        }
    }

    private func focusHeader() {
        isHeaderFocusable = true
        Task { @MainActor in focus = .plex }
    }
    #else
    // MARK: - iPhone and iPad

    private var layout: some View {
        GeometryReader { screen in
            VStack(spacing: DesignTokens.Spacing.sm) {
                header
                GuidePreviewPanel(
                    tuner: session.tuner,
                    channel: model.focusedChannel,
                    program: model.focusedProgram,
                    onWatch: watchFocusedChannel,
                    isStacked: fitsStackedPicture(in: screen.size)
                )
                GuideTouchGrid(
                    model: model,
                    tunedChannelID: session.tuner.channel?.id,
                    onTune: onWatch,
                    offersProgramMenu: false
                )
                .frame(maxHeight: GuideLayout.gridHeight(rows: session.channels.count))
                .crtEffect(isFullScreen: false)
                credit
                Spacer(minLength: .zero)
            }
            .padding(.horizontal, DesignTokens.Spacing.md)
            .padding(.top, DesignTokens.Spacing.xs)
        }
        .safeAreaInset(edge: .bottom, spacing: .zero) { connectBar }
        .onAppear(perform: fitWindowToWidth)
        .onChange(of: isNarrowLayout) { fitWindowToWidth() }
    }

    private var header: some View {
        HStack(spacing: DesignTokens.Spacing.md) {
            BrandMark()
                .fixedSize()
            demoTag
            Spacer(minLength: DesignTokens.Spacing.sm)
            Button("Exit Demo", systemImage: "xmark", action: onExit)
                .buttonStyle(.retroIcon)
                .accessibilityIdentifier("demo-exit")
        }
    }

    private var connectBar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: DesignTokens.Spacing.lg) {
                connectTitle
                Spacer(minLength: DesignTokens.Spacing.md)
                connectButtons.fixedSize()
            }
            VStack(spacing: DesignTokens.Spacing.sm) {
                connectTitle
                // Without the icon, both fit beside each other on most iPhones.
                HStack(spacing: DesignTokens.Spacing.sm) { connectButtons.fixedSize().labelStyle(.titleOnly) }
            }
            VStack(spacing: DesignTokens.Spacing.sm) {
                connectTitle
                connectButtons
            }
        }
        .padding(DesignTokens.Spacing.md)
        .frame(maxWidth: .infinity)
        .background(theme.surface.ignoresSafeArea(edges: [.bottom, .horizontal]))
    }

    private var connectTitle: some View {
        Text("Watch your own library")
            .font(Typography.bodyEmphasis)
            .foregroundStyle(theme.textPrimary)
    }

    private func fitsStackedPicture(in size: CGSize) -> Bool {
        size.height - size.width / GuideLayout.previewAspectRatio >= Layout.heightBesidesPicture
    }

    private func fitWindowToWidth() {
        model.setVisibleSlots(isNarrowLayout ? GuideLayout.Time.compactVisibleSlots : GuideLayout.Time.visibleSlots)
    }
    #endif
}
