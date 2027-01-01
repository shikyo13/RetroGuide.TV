import RetroGuideKit
import SwiftUI

/// The first screen: what the app does, the servers to connect and a sample
/// guide, beside the text on Apple TV and below the buttons elsewhere.
struct WelcomeStepView: View {
    private enum Layout {
        #if os(tvOS)
        static let textWidth: CGFloat = 780
        #else
        static let columnWidth: CGFloat = 560
        #endif
    }

    let onPlex: () -> Void
    let onJellyfin: () -> Void
    let onDemo: () -> Void
    let onSharedLibrary: (ServerKind) -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        #if os(tvOS)
        HStack(spacing: DesignTokens.Spacing.xxl) {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
                title
                purpose
                access
                connectButtons
                helpButtons
            }
            .frame(width: Layout.textWidth, alignment: .leading)
            sampleGuide
                .frame(maxWidth: .infinity)
        }
        #else
        VStack(spacing: DesignTokens.Spacing.lg) {
            title
            purpose
            connectButtons
            access
            sampleGuide
            helpButtons
        }
        .multilineTextAlignment(.center)
        .columnWidth(Layout.columnWidth)
        #endif
    }

    private var title: some View {
        Text("Connect Your Library")
            .font(Typography.title)
            .foregroundStyle(theme.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    private var purpose: some View {
        Text("RetroGuide.TV turns your Plex or Jellyfin library into live TV channels with a program guide.")
            .font(Typography.headline)
            .foregroundStyle(theme.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var access: some View {
        Text(ServerHelpButtons.accessExplanation)
            .font(Typography.body)
            .foregroundStyle(theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var connectButtons: some View {
        ServerKindButtons(onPlex: onPlex, onJellyfin: onJellyfin)
    }

    private var helpButtons: some View {
        ServerHelpButtons(onDemo: onDemo, onSharedLibrary: onSharedLibrary)
    }

    /// A picture: the demo has the guide to move around in.
    private var sampleGuide: some View {
        SampleGuideView()
            .multilineTextAlignment(.leading)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

extension HorizontalAlignment {
    /// Setup buttons stacked because they don't fit side by side, in line with
    /// the text above them: to the left on Apple TV, centered elsewhere.
    static let setupButtons = PlatformMetric.value(tv: HorizontalAlignment.leading, touch: .center)
}

/// "Connect Plex" and "Connect Jellyfin", side by side. Plex has focus
/// whenever they appear, including coming back from a cancelled setup.
struct ServerKindButtons: View {
    let onPlex: () -> Void
    let onJellyfin: () -> Void

    @FocusState private var focused: ServerKind?

    var body: some View {
        // Side by side when both names fit on one line; stacked otherwise
        // (longer translations would be cut off).
        ViewThatFits(in: .horizontal) {
            HStack(spacing: DesignTokens.Spacing.lg) { buttons(singleLine: true) }
            VStack(alignment: .setupButtons, spacing: DesignTokens.Spacing.md) { buttons(singleLine: false) }
        }
        .onAppear { focused = .plex }
    }

    @ViewBuilder
    private func buttons(singleLine: Bool) -> some View {
        Button(action: onPlex) {
            Label("Connect Plex", systemImage: "link")
                .lineLimit(singleLine ? 1 : nil)
                .fixedSize(horizontal: singleLine, vertical: true)
        }
        .buttonStyle(.retroPrimary)
        .focused($focused, equals: .plex)
        .accessibilityIdentifier("connect-plex")
        Button(action: onJellyfin) {
            Label("Connect Jellyfin", systemImage: "link")
                .lineLimit(singleLine ? 1 : nil)
                .fixedSize(horizontal: singleLine, vertical: true)
        }
        .buttonStyle(.retroPrimary)
        .focused($focused, equals: .jellyfin)
        .accessibilityIdentifier("connect-jellyfin")
    }
}

/// Adding a server: which kind.
struct ServerKindStepView: View {
    let onPlex: () -> Void
    let onJellyfin: () -> Void
    let onCancel: () -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.xl) {
            Text("Add a server")
                .font(Typography.title)
                .foregroundStyle(theme.textPrimary)
            Text("Channels can mix programs from every server you add.")
                .font(Typography.body)
                .foregroundStyle(theme.textSecondary)
                .multilineTextAlignment(.center)
            ServerKindButtons(onPlex: onPlex, onJellyfin: onJellyfin)
            Button("Cancel", action: onCancel)
                .buttonStyle(.retro)
        }
    }
}

struct ConnectingStepView: View {
    /// `nil` for the saved Plex account.
    let serverName: String?
    let onCancel: () -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.lg) {
            ProgressView()
            Text(serverName.map { String(localized: "Connecting to \($0)…") } ?? String(localized: "Connecting to your Plex account…"))
                .font(Typography.headline)
                .foregroundStyle(theme.textPrimary)
                .multilineTextAlignment(.center)
            SetupCancelButton(action: onCancel)
        }
        #if os(tvOS)
        // Without something to focus, Back leaves the app instead of stopping.
        .focusable()
        #endif
    }
}

struct FailureStepView: View {
    let message: String
    let onRetry: () -> Void
    let onCancel: () -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.lg) {
            Text("Something went wrong")
                .font(Typography.title)
                .foregroundStyle(theme.textPrimary)
            Text(message)
                .font(Typography.body)
                .foregroundStyle(theme.textSecondary)
                .multilineTextAlignment(.center)
            Button("Try Again", action: onRetry)
                .buttonStyle(.retroPrimary)
            SetupCancelButton(action: onCancel)
        }
    }
}

/// Leaves a step that has nothing else to press. Apple TV has Back on the remote,
/// and a button here would take the focus while connecting.
private struct SetupCancelButton: View {
    let action: () -> Void

    var body: some View {
        #if os(iOS)
        Button("Cancel", action: action)
            .buttonStyle(.retro)
        #endif
    }
}
