import RetroGuideKit
import SwiftUI

/// Typing a Jellyfin server's address.
struct JellyfinAddressStepView: View {
    private enum Layout {
        static let columnWidth = PlatformMetric.value(tv: CGFloat(1_000), touch: 520)
    }

    private enum Example {
        static let hosted = "https://jellyfin.example.com"
    }

    let message: String?
    let onConnect: (String) -> Void
    let onBack: () -> Void
    let onSearch: ((String) -> Void)?

    @Environment(\.theme) private var theme
    @State private var address: String

    /// `address` starts as what was typed last, so a failed try can be corrected.
    init(address: String, message: String?, onConnect: @escaping (String) -> Void, onBack: @escaping () -> Void, onSearch: ((String) -> Void)? = nil) {
        _address = State(initialValue: address)
        self.message = message
        self.onConnect = onConnect
        self.onBack = onBack
        self.onSearch = onSearch
    }
    @FocusState private var isFieldFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
            Text("Connect Jellyfin")
                .font(Typography.title)
                .foregroundStyle(theme.textPrimary)
            Text("Server address")
                .font(Typography.headline)
                .foregroundStyle(theme.textPrimary)
            // Verbatim (not Markdown), so the example addresses aren't links to sites that don't exist.
            Text(verbatim: String(localized: "At home, like 192.168.1.20:8096. Over the internet, an HTTPS address like https://jellyfin.example.com."))
                .secondaryText()
            TextField("Server address", text: $address, prompt: Text(verbatim: Example.hosted))
                .accessibilityIdentifier("jellyfin-address")
                #if os(iOS)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .textFieldStyle(.roundedBorder)
                #endif
                .autocorrectionDisabled()
                .focused($isFieldFocused)
                .onSubmit(connect)
            if let message {
                Text(message)
                    .font(Typography.callout)
                    .foregroundStyle(theme.accent)
            }
            Button("Connect", systemImage: "link", action: connect)
                .buttonStyle(.retroPrimary)
                .disabled(address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("jellyfin-connect")
            if let onSearch {
                Divider()
                Button("Find Servers on My Network", systemImage: "magnifyingglass") {
                    isFieldFocused = false
                    onSearch(address)
                }
                .buttonStyle(.retro)
                .accessibilityIdentifier("jellyfin-search")
            }
            Button("Back", action: onBack)
                .buttonStyle(.retro)
        }
        .columnWidth(Layout.columnWidth, alignment: .leading)
        .panel(padding: DesignTokens.Spacing.lg)
        #if os(tvOS)
        // The remote needs somewhere to start. On iPhone and iPad this would raise the
        // keyboard over the network search.
        .onAppear { isFieldFocused = true }
        #endif
    }

    private func connect() {
        guard !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        onConnect(address)
    }
}
