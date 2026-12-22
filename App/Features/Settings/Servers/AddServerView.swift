import RetroGuideKit
import SwiftUI

/// Adds another server, reusing the onboarding steps: Plex (straight to the
/// server list with a saved Plex account, otherwise a link code first) or Jellyfin.
struct AddServerView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var model: OnboardingModel?

    var body: some View {
        VStack {
            if let model {
                ServerSetupStepsView(model: model, onCancel: { dismiss() }) { pending, selected in
                    var account = pending.account
                    account.selectedLibraryIDs = selected
                    dismiss()
                    Task { await app.addServer(account, token: pending.token, accountToken: pending.accountToken) }
                }
                .centeredScrollingStep()
            }
        }
        // The same side margins as first-run setup, so titles don't touch the edge.
        .padding(.horizontal, PlatformMetric.value(tv: .zero, touch: DesignTokens.Spacing.md))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .screenBackground()
        .crtEffect()
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            guard model == nil else { return }
            let savedToken = DebugLaunchOptions.relinksPlex ? nil : app.servers.plexAccountToken
            let setup = OnboardingModel(
                identities: app.identities,
                accountToken: savedToken,
                excludedServerIDs: Set(app.servers.accounts.map(\.id)),
                showsWelcome: false,
                onPlexAccountTokenChanged: app.servers.savePlexAccountToken
            )
            model = setup
            if savedToken != nil { setup.beginPlex() }
        }
        .onDisappear { model?.cancel() }
    }
}
