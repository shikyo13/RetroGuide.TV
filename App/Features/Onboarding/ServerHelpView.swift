import RetroGuideKit
import SwiftUI

/// "Try Demo" and "Setup Help". Closing the help returns to the same setup
/// step unless the viewer chose the demo or a sign-in option there.
struct ServerHelpButtons: View {
    static let accessExplanation = String(localized: "Use your own library or one shared with you. The demo includes sample films.")

    private enum Choice {
        case demo
        case sharedLibrary(ServerKind)
    }

    let onDemo: () -> Void
    let onSharedLibrary: (ServerKind) -> Void
    @State private var choice: Choice?
    @State private var showsHelp = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: DesignTokens.Spacing.md) { actions.fixedSize(horizontal: true, vertical: false) }
            VStack(alignment: .setupButtons, spacing: DesignTokens.Spacing.sm) { actions }
        }
        .buttonStyle(.retro)
        .appSheet(isPresented: $showsHelp, onDismiss: openChoice) {
            ServerHelpView(
                tryDemo: { choose(.demo) },
                connect: { choose(.sharedLibrary($0)) }
            )
        }
    }

    @ViewBuilder private var actions: some View {
        Button("Try Demo", systemImage: "play.fill", action: onDemo)
            .accessibilityIdentifier("try-demo")
        Button("Setup Help", systemImage: "questionmark.circle") { showsHelp = true }
            .accessibilityIdentifier("no-server-help")
    }

    private func choose(_ choice: Choice) {
        self.choice = choice
        showsHelp = false
    }

    /// Once the sheet is gone, so the next screen isn't covered by it.
    private func openChoice() {
        guard let choice else { return }
        self.choice = nil
        switch choice {
        case .demo: onDemo()
        case let .sharedLibrary(kind): onSharedLibrary(kind)
        }
    }
}

private struct ServerHelpView: View {
    private enum Layout {
        static let width = PlatformMetric.value(tv: CGFloat(1_400), touch: 760)
    }

    let tryDemo: () -> Void
    let connect: (ServerKind) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
                HStack(spacing: DesignTokens.Spacing.md) {
                    Text("Setup Help")
                        .font(Typography.title)
                        .foregroundStyle(theme.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: .zero)
                    Button("Done") { dismiss() }
                        .buttonStyle(.retro)
                        .fixedSize()
                }
                Label("For your own videos, install Plex Media Server or Jellyfin on your computer and add your folders.", systemImage: "desktopcomputer")
                    .secondaryText()
                Text("Use a shared library")
                    .font(Typography.headline)
                    .foregroundStyle(theme.textPrimary)
                instructions
                Button("Try Demo", systemImage: "play.fill", action: tryDemo)
                    .accessibilityIdentifier("help-try-demo")
                    .buttonStyle(.retro)
            }
            .frame(maxWidth: Layout.width, alignment: .leading)
            .padding(DesignTokens.Spacing.lg)
            .frame(maxWidth: .infinity)
        }
        .screenBackground()
        .onAppear {
            let step = UsageEvent.SetupStep.noServerHelp
            PurchaseAttribution.shared.record(UsageEvent(.setup, detail: step.rawValue))
        }
    }

    private var instructions: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
            Text("Accept your friend’s Plex invitation, then sign in with the Plex account they invited.")
            Button("Connect Plex", systemImage: "link") { connect(.plex) }
                .accessibilityIdentifier("shared-plex")
                .buttonStyle(.retroPrimary)
            Divider()
            Text("Ask your friend for their Jellyfin server address and an account of your own.")
            Button("Enter Address", systemImage: "keyboard") { connect(.jellyfin) }
                .accessibilityIdentifier("shared-jellyfin")
                .buttonStyle(.retroPrimary)
        }
        .font(Typography.body)
        .foregroundStyle(theme.textPrimary)
        .fixedSize(horizontal: false, vertical: true)
        .panel(padding: DesignTokens.Spacing.lg)
    }
}
