import RetroGuideKit
import SwiftUI

struct WelcomeStepView: View {
    private enum Layout {
        static let textWidth = PlatformMetric.value(tv: CGFloat(1_100), touch: 560)
    }

    let onPlex: () -> Void
    let onJellyfin: () -> Void
    let onSharedLibrary: (ServerKind) -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.xl) {
            Image(systemName: "sparkles.tv")
                .font(Typography.display)
                .foregroundStyle(theme.accent)
            Text("Connect Your Library")
                .font(Typography.title)
                .foregroundStyle(theme.textPrimary)
                .multilineTextAlignment(.center)
            Text(ServerHelpButtons.accessExplanation)
                .font(Typography.body)
                .foregroundStyle(theme.textSecondary)
                .multilineTextAlignment(.center)
                .columnWidth(Layout.textWidth)
            ServerKindButtons(onPlex: onPlex, onJellyfin: onJellyfin)
            ServerHelpButtons(onSharedLibrary: onSharedLibrary)
        }
    }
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
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) { buttons(singleLine: false) }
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

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.lg) {
            ProgressView()
            Text(serverName.map { String(localized: "Connecting to \($0)…") } ?? String(localized: "Connecting to your Plex account…"))
                .font(Typography.headline)
                .foregroundStyle(theme.textPrimary)
        }
    }
}

struct FailureStepView: View {
    let message: String
    let onRetry: () -> Void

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
        }
    }
}
