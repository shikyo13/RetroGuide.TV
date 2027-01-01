import RetroGuideKit
import SwiftUI

/// Signed in to Plex, but the account has no server and none is shared with
/// it: what to do in each situation.
struct EmptyPlexAccountView: View {
    private enum Layout {
        static let width = PlatformMetric.value(tv: CGFloat(1_120), touch: 600)
        static let codeSize: CGFloat = 250
    }

    let displayName: String?
    /// `nil` where the demo isn't offered (adding a server in Settings).
    let onDemo: (() -> Void)?
    let onSearchAgain: () -> Void
    let onAnotherAccount: () -> Void
    let onJellyfin: () -> Void
    let onCancel: () -> Void

    @Environment(\.openURL) private var openURL
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: DesignTokens.Spacing.xl) {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
                heading
                noServer
                invitation
                otherLibrary
                Button("Cancel", action: onCancel)
                    .buttonStyle(.retro)
            }
            .columnWidth(Layout.width, alignment: .leading)
            #if os(tvOS)
            setupGuideCode
            #endif
        }
        .panel(padding: DesignTokens.Spacing.lg)
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
            Text("No Plex library found")
                .font(Typography.title)
                .foregroundStyle(theme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            PlexAccountLabel(displayName: displayName)
            Text("This account has no Plex server and none is shared with it.")
                .secondaryText()
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var noServer: some View {
        #if os(tvOS)
        if let onDemo {
            group(String(localized: "No server yet")) { demoButton(onDemo) }
        }
        #else
        group(String(localized: "No server yet")) {
            if let onDemo { demoButton(onDemo) }
            Button("Server Setup Guide", systemImage: "book") {
                record(.serverGuide)
                openURL(AppIdentity.serverSetupURL)
            }
            .buttonStyle(.retro)
            .accessibilityIdentifier("server-setup-guide")
        }
        #endif
    }

    private func demoButton(_ action: @escaping () -> Void) -> some View {
        Button("Try Demo", systemImage: "play.fill", action: action)
            .buttonStyle(.retroPrimary)
            .accessibilityIdentifier("try-demo")
    }

    private var invitation: some View {
        group(String(localized: "Invited to a shared library")) {
            #if os(tvOS)
            Text("Accept the invitation on your phone or computer first.")
                .secondaryText()
                .fixedSize(horizontal: false, vertical: true)
            Button("Search Again", systemImage: "arrow.clockwise", action: onSearchAgain)
                .buttonStyle(.retro)
            #else
            Button("Check Plex Invitations", systemImage: "envelope") {
                record(.plexOpenInvitations)
                openURL(PlexInvitations.url)
            }
            .buttonStyle(.retro)
            .accessibilityIdentifier("plex-invitations")
            #endif
        }
    }

    private var otherLibrary: some View {
        group(String(localized: "Library on another account or server")) {
            Button("Use Another Plex Account", action: onAnotherAccount)
                .buttonStyle(.retro)
                .accessibilityIdentifier("plex-switch")
            Button("Connect Jellyfin", action: onJellyfin)
                .buttonStyle(.retro)
        }
    }

    /// A situation and its choices, in a row where they fit.
    private func group(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
            Text(title)
                .font(Typography.bodyEmphasis)
                .foregroundStyle(theme.textPrimary)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: DesignTokens.Spacing.md) { content() }
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) { content() }
            }
        }
    }

    #if os(tvOS)
    private var setupGuideCode: some View {
        VStack(spacing: DesignTokens.Spacing.sm) {
            QRCodeView(url: AppIdentity.serverSetupURL)
                .frame(width: Layout.codeSize, height: Layout.codeSize)
                .padding(DesignTokens.Spacing.md)
                .background(Color.white, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.medium))
            Text("Server Setup Guide")
                .font(Typography.caption)
                .foregroundStyle(theme.textSecondary)
        }
    }
    #endif

    private func record(_ step: UsageEvent.SetupStep) {
        PurchaseAttribution.shared.record(UsageEvent(.setup, detail: step.rawValue))
    }
}

/// Where Plex lists pending library invitations.
enum PlexInvitations {
    static let url = URL(string: "https://app.plex.tv/desktop/#!/settings/manage-library-access")!
}

/// The signed-in Plex account's name.
struct PlexAccountLabel: View {
    let displayName: String?

    var body: some View {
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
}
