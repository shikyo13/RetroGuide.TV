import RetroGuideKit
import SwiftUI

/// Dismissing the guide returns to the same setup step unless the viewer
/// selected a sign-in option for a shared library.
struct ServerHelpButtons: View {
    static let accessExplanation = String(localized: "Use your own library or one shared with you. No videos are included.")

    let onSharedLibrary: (ServerKind) -> Void
    @State private var selectedService: ServerKind?
    @State private var showsHelp = false
    @State private var showsGuide = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: DesignTokens.Spacing.md) { actions.fixedSize(horizontal: true, vertical: false) }
            VStack(alignment: .setupButtons, spacing: DesignTokens.Spacing.sm) { actions }
        }
        .buttonStyle(.retro)
        .appSheet(isPresented: $showsHelp, onDismiss: connectIfSelected) {
            ServerHelpView(showsGuide: $showsGuide) { kind in
                selectedService = kind
                showsHelp = false
            }
        }
    }

    @ViewBuilder private var actions: some View {
        Button("Preview Guide", systemImage: "rectangle.grid.3x2") { open(guide: true) }
            .accessibilityIdentifier("preview-guide")
        Button("Setup Help", systemImage: "questionmark.circle") { open(guide: false) }
            .accessibilityIdentifier("no-server-help")
    }

    private func connectIfSelected() {
        guard let selectedService else { return }
        self.selectedService = nil
        onSharedLibrary(selectedService)
    }

    private func open(guide: Bool) {
        showsGuide = guide
        showsHelp = true
    }
}

private struct ServerHelpView: View {
    private enum Layout {
        static let width = PlatformMetric.value(tv: CGFloat(1_400), touch: 760)
    }

    @Binding var showsGuide: Bool
    let connect: (ServerKind) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
                HStack(spacing: DesignTokens.Spacing.md) {
                    Text(showsGuide ? String(localized: "Sample guide") : String(localized: "Setup Help"))
                        .font(Typography.title)
                        .foregroundStyle(theme.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: .zero)
                    Button("Done") { dismiss() }
                        .buttonStyle(.retro)
                        .fixedSize()
                }
                if showsGuide {
                    SampleGuideView()
                    Text(ServerHelpButtons.accessExplanation)
                        .secondaryText()
                    Button("Setup Help", systemImage: "questionmark.circle") { showsGuide = false }
                        .accessibilityIdentifier("sample-no-server-help")
                        .buttonStyle(.retro)
                } else {
                    Label("For your own videos, install Plex Media Server or Jellyfin on your computer and add your folders.", systemImage: "desktopcomputer")
                        .secondaryText()
                    Text("Use a shared library")
                        .font(Typography.headline)
                        .foregroundStyle(theme.textPrimary)
                    instructions
                    Button("Preview Guide", systemImage: "rectangle.grid.3x2") { showsGuide = true }
                        .accessibilityIdentifier("help-preview-guide")
                        .buttonStyle(.retro)
                }
            }
            .frame(maxWidth: Layout.width, alignment: .leading)
            .padding(DesignTokens.Spacing.lg)
            .frame(maxWidth: .infinity)
        }
        .screenBackground()
        .onChange(of: showsGuide, initial: true) {
            let step: UsageEvent.SetupStep = showsGuide ? .guidePreview : .noServerHelp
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
