import RetroGuideKit
import SwiftUI

struct ServerPickerStepView: View {
    private enum Copy {
        static let allAdded = String(localized: "Every Plex server on this account is already added.")
    }

    private enum Layout {
        static let listWidth = PlatformMetric.value(tv: CGFloat(1_120), touch: 600)
    }

    let servers: [PlexServerCandidate]
    /// False when the account has no server, neither its own nor shared with it.
    let accountHasServers: Bool
    /// `nil` where the demo and a shared library aren't offered (adding a server).
    let onDemo: (() -> Void)?
    let onSharedLibrary: ((ServerKind) -> Void)?
    let onChoose: (PlexServerCandidate) -> Void
    let onSearchAgain: () -> Void
    /// Back in the app, perhaps from accepting an invitation at Plex.
    let onReturn: () -> Void
    let onAnotherAccount: () -> Void
    let onJellyfin: () -> Void
    let onCancel: () -> Void
    var displayName: String? = nil
    var issues: Set<PlexServerListing.Issue> = []

    @Environment(\.scenePhase) private var scenePhase
    @State private var leftForPlex = false
    @FocusState private var focusedServer: String?

    @Environment(\.theme) private var theme

    var body: some View {
        if accountHasServers {
            serverList
        } else {
            noServers
        }
    }

    private var noServers: some View {
        Group {
            if issues.contains(.accountEmpty) {
                EmptyPlexAccountView(
                    displayName: displayName,
                    onDemo: onDemo,
                    onSearchAgain: onSearchAgain,
                    onAnotherAccount: onAnotherAccount,
                    onJellyfin: onJellyfin,
                    onCancel: onCancel
                )
            } else {
                recovery
                    .panel(padding: DesignTokens.Spacing.lg)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { leftForPlex = true }
            if leftForPlex, phase == .active {
                leftForPlex = false
                onReturn()
            }
        }
    }

    /// The account has a server that can't be used.
    private var recovery: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
            Text("Can’t connect to Plex")
                .font(Typography.title)
                .foregroundStyle(theme.textPrimary)
            PlexAccountLabel(displayName: displayName)
            if issues.contains(.missingAddress) {
                Text("Check that Plex Media Server is running and signed in.")
                    .secondaryText()
            } else {
                Text("Sign in with the Plex account that has your server, or the one a friend shared their server with.")
                    .secondaryText()
            }
            Button("Use Another Plex Account", action: onAnotherAccount)
                .buttonStyle(.retro)
                .accessibilityIdentifier("plex-switch")
            Button("Search Again", systemImage: "arrow.clockwise", action: onSearchAgain)
                .buttonStyle(.retro)
            Divider()
            if let onDemo, let onSharedLibrary {
                ServerHelpButtons(onDemo: onDemo, onSharedLibrary: onSharedLibrary)
            }
            alternateActions
        }
        .columnWidth(Layout.listWidth, alignment: .leading)
    }

    private var serverList: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
            Text("Choose a server")
                .font(Typography.title)
                .foregroundStyle(theme.textPrimary)
            PlexAccountLabel(displayName: displayName)
            ScrollView {
                VStack(spacing: DesignTokens.Spacing.sm) {
                    if servers.isEmpty {
                        Text(Copy.allAdded)
                            .secondaryText()
                    }
                    ForEach(servers) { server in
                        Button {
                            onChoose(server)
                        } label: {
                            HStack {
                                Image(systemName: "server.rack")
                                Text(server.name)
                                Spacer()
                                Text(server.isOwned ? "Your server" : "Shared with you")
                                    .secondaryText()
                            }
                        }
                        .buttonStyle(.retroRow)
                        .focused($focusedServer, equals: server.id)
                    }
                }
                .padding(DesignTokens.Spacing.md)
            }
            Button("Use Another Plex Account", action: onAnotherAccount)
                .buttonStyle(.retro)
            alternateActions
        }
        .columnWidth(Layout.listWidth)
        .defaultFocus($focusedServer, servers.first?.id)
        .onAppear { focusedServer = servers.first?.id }
    }

    private var alternateActions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: DesignTokens.Spacing.md) { alternatives }
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) { alternatives }
        }
    }

    @ViewBuilder
    private var alternatives: some View {
        Button("Connect Jellyfin", action: onJellyfin)
            .buttonStyle(.retro)
        Button("Cancel", action: onCancel)
            .buttonStyle(.retro)
    }
}
