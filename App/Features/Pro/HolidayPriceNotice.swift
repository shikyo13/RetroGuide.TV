import RetroGuideKit
import SwiftUI

extension ProStore {
    /// The price of Pro while it's the holiday price and there's someone to
    /// tell: without Pro, and once the App Store has said what it is.
    var holidayPrice: String? {
        guard hasLoaded, !isPro, HolidayPrice.isOn(at: .now) else { return nil }
        return displayPrice
    }
}

extension AppModel {
    /// The price for the guide's one-time notice, or nil when it isn't due.
    /// Like the rating request, it leaves a guide with Parental Controls alone.
    var holidayPriceToAnnounce: String? {
        guard !store.holidayPriceAnnounced, !parentalControls.policy.isEnabled else { return nil }
        return pro.holidayPrice
    }
}

/// Mentions the holiday price once, over the guide, the first time it opens
/// with a price to show.
private struct HolidayPriceAnnouncement: ViewModifier {
    private enum Layout {
        static let alignment = PlatformMetric.value(tv: Alignment.bottom, touch: .center)
        /// Apple TV: over the channels, clear of the live picture, which is drawn on top.
        static let bottomPadding = PlatformMetric.value(tv: CGFloat(140), touch: .zero)
    }

    let isGuideEmpty: Bool

    @Environment(AppModel.self) private var app
    @State private var price: String?
    @State private var showsPro = false

    func body(content: Content) -> some View {
        content
            #if os(tvOS)
            // The remote moves within the notice until it's answered.
            .disabled(price != nil)
            #endif
            .overlay(alignment: Layout.alignment) {
                if let price {
                    HolidayPriceNotice(price: price, onClose: close) {
                        close()
                        showsPro = true
                    }
                    .padding(.bottom, Layout.bottomPadding)
                }
            }
            .onAppear {
                if !isGuideEmpty { price = app.holidayPriceToAnnounce }
            }
            .onDisappear(perform: close)
            .appSheet(isPresented: $showsPro) { ProUpgradeSheet(entry: .other) }
    }

    private func close() {
        guard price != nil else { return }
        price = nil
        app.store.holidayPriceAnnounced = true
    }
}

private struct HolidayPriceNotice: View {
    private enum Layout {
        static let width = PlatformMetric.value(tv: CGFloat(1_000), touch: 520)
    }

    let price: String
    let onClose: () -> Void
    let onShowPro: () -> Void

    @Environment(\.theme) private var theme
    @FocusState private var isCloseFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
            Text("Holiday price on RetroGuide Pro")
                .font(Typography.headline)
                .foregroundStyle(theme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            PriceText.sentence(price: price, size: Typography.Size.body) {
                String(localized: "\($0) through December 31. One purchase, no subscription.")
            }
            .font(Typography.body)
            .foregroundStyle(theme.textSecondary)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: DesignTokens.Spacing.md) { buttons }
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) { buttons }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: Layout.width, alignment: .leading)
        .panel()
        .background(theme.surface, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.large, style: .continuous))
        .shadow(color: .black.opacity(DesignTokens.Shadow.opacity), radius: DesignTokens.Shadow.radius, y: DesignTokens.Shadow.offsetY)
        .padding(DesignTokens.Spacing.lg)
        .accessibilityElement(children: .contain)
        .onAppear { isCloseFocused = true }
        #if os(tvOS)
        .remoteExitCommand(perform: onClose)
        #endif
    }

    @ViewBuilder
    private var buttons: some View {
        Button("Not Now", action: onClose)
            .buttonStyle(.retro)
            .focused($isCloseFocused)
        Button("See Pro", action: onShowPro)
            .buttonStyle(.retroPrimary)
    }
}

extension View {
    /// Mentions RetroGuide Pro's holiday price once, the first time the guide opens.
    func holidayPriceAnnouncement(isGuideEmpty: Bool) -> some View {
        modifier(HolidayPriceAnnouncement(isGuideEmpty: isGuideEmpty))
    }
}
