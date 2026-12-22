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

    private enum Field: Hashable {
        case address, connect
    }
    @FocusState private var focus: Field?

    private var hasAddress: Bool {
        !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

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
                .fixedSize(horizontal: false, vertical: true)
            TextField("Server address", text: $address, prompt: Text(verbatim: Example.hosted))
                .accessibilityIdentifier("jellyfin-address")
                #if os(iOS)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .textFieldStyle(.roundedBorder)
                #endif
                .autocorrectionDisabled()
                .focused($focus, equals: .address)
                .onSubmit(connect)
                #if os(tvOS)
                // Down would go to the button under the middle of the field, not the one that's next.
                .onMoveCommand { direction in
                    if direction == .down, hasAddress { focus = .connect }
                }
                #endif
            if let message {
                Text(message)
                    .font(Typography.callout)
                    .foregroundStyle(theme.accent)
                    .fixedSize(horizontal: false, vertical: true)
            }
            #if os(tvOS)
            // Side by side: the screen doesn't scroll, and a long message needs the height.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: DesignTokens.Spacing.md) {
                    connectButton
                    searchButton
                    backButton
                }
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                    HStack(spacing: DesignTokens.Spacing.md) {
                        connectButton
                        backButton
                    }
                    searchButton
                }
            }
            #else
            connectButton
            if onSearch != nil { Divider() }
            searchButton
            backButton
            #endif
        }
        .columnWidth(Layout.columnWidth, alignment: .leading)
        .panel(padding: DesignTokens.Spacing.lg)
        #if os(tvOS)
        // The remote needs somewhere to start. On iPhone and iPad this would raise the
        // keyboard over the network search.
        .onAppear { focus = .address }
        #endif
    }

    private var connectButton: some View {
        Button("Connect", systemImage: "link", action: connect)
            .buttonStyle(.retroPrimary)
            .disabled(!hasAddress)
            .focused($focus, equals: .connect)
            .accessibilityIdentifier("jellyfin-connect")
    }

    @ViewBuilder
    private var searchButton: some View {
        if let onSearch {
            Button("Find Servers on My Network", systemImage: "magnifyingglass") {
                focus = nil
                onSearch(address)
            }
            .buttonStyle(.retro)
            .accessibilityIdentifier("jellyfin-search")
        }
    }

    private var backButton: some View {
        Button("Back", action: onBack)
            .buttonStyle(.retro)
    }

    private func connect() {
        guard hasAddress else { return }
        onConnect(address)
    }
}
