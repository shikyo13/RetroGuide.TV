import RetroGuideKit
import SwiftUI

struct ServerPickerStepView: View {
    private enum Copy {
        static let accessURL = URL(string: "https://app.plex.tv/desktop/#!/settings/manage-library-access")!
        static let allAdded = String(localized: "Every Plex server on this account is already added.")
    }

    private enum Layout {
        static let listWidth = PlatformMetric.value(tv: CGFloat(1_120), touch: 600)
        static let codeSize: CGFloat = 250
    }

    let servers: [PlexServerCandidate]
    /// False when the account has no server, neither its own nor shared with it.
    let accountHasServers: Bool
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
    @Environment(\.openURL) private var openURL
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
        HStack(spacing: DesignTokens.Spacing.xl) {
            recovery
            #if os(tvOS)
            if issues.contains(.accountEmpty) {
                VStack(spacing: DesignTokens.Spacing.sm) {
                    QRCodeView(url: Copy.accessURL)
                        .frame(width: Layout.codeSize, height: Layout.codeSize)
                        .padding(DesignTokens.Spacing.md)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.medium))
                    Text("Check Plex Invitations")
                        .font(Typography.caption)
                        .foregroundStyle(theme.textSecondary)
                }
            }
            #endif
        }
        .panel(padding: DesignTokens.Spacing.lg)
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { leftForPlex = true }
            if leftForPlex, phase == .active {
                leftForPlex = false
                onReturn()
            }
        }
    }

    private var accountLabel: some View {
        // The name arrives after the servers: its line is kept, so they don't move.
        Label {
            Text(verbatim: displayName ?? " ")
                .lineLimit(1)
                .truncationMode(.middle)
        } icon: {
            Image(systemName: "person.crop.circle")
        }
        .secondaryText()
        .opacity(displayName == nil ? .zero : 1)
        .accessibilityHidden(displayName == nil)
    }

    private var recovery: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
            Text(issues.contains(.accountEmpty) ? String(localized: "No Plex servers found") : String(localized: "Can’t connect to Plex"))
                .font(Typography.title)
                .foregroundStyle(theme.textPrimary)
            accountLabel
            if issues.contains(.missingAddress) {
                Text("Check that Plex Media Server is running and signed in.")
                    .secondaryText()
            } else if issues.contains(.missingAccess) {
                Text("Sign in with the Plex account that has your server, or the one a friend shared their server with.")
                    .secondaryText()
            } else {
                Text("Use an account with your own library or accept a shared library invitation.")
                    .secondaryText()
                #if os(iOS)
                Button("Check Plex Invitations", systemImage: "envelope") {
                    let step = UsageEvent.SetupStep.plexOpenInvitations
                    PurchaseAttribution.shared.record(UsageEvent(.setup, detail: step.rawValue))
                    openURL(Copy.accessURL)
                }
                .buttonStyle(.retroPrimary)
                .accessibilityIdentifier("plex-invitations")
                #endif
            }
            Button("Use Another Plex Account", action: onAnotherAccount)
                .buttonStyle(.retro)
                .accessibilityIdentifier("plex-switch")
            Button("Search Again", systemImage: "arrow.clockwise", action: onSearchAgain)
                .buttonStyle(.retro)
            Divider()
            if let onSharedLibrary {
                ServerHelpButtons(onSharedLibrary: onSharedLibrary)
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
            accountLabel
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
