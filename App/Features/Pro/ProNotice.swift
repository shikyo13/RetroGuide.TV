import RetroGuideKit
import SwiftUI

extension AppModel {
    /// The price for the guide's notice about Pro, or nil when it isn't due.
    /// Like the rating request, it leaves a guide with Parental Controls alone.
    var proNoticePrice: String? {
        guard pro.hasLoaded, !pro.isPro, !parentalControls.policy.isEnabled, store.proNoticePacing.isDue() else { return nil }
        return pro.displayPrice
    }
}

/// Shows what Pro adds, over the guide, when it opens (see ``ProNoticePacing``).
private struct ProNoticePresenter: ViewModifier {
    private enum Layout {
        static let bottomPadding = PlatformMetric.value(tv: CGFloat(140), touch: .zero)
        /// Over the channels, clear of the live picture, which is drawn on top.
        static let alignment = Alignment.bottom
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
                    ProNotice(price: price, onClose: { close() }) {
                        close(openingPro: true)
                        showsPro = true
                    }
                    .padding(.bottom, Layout.bottomPadding)
                }
            }
            .onAppear(perform: showIfDue)
            .onDisappear { close() }
            // Bought on another device while the notice was up.
            .onChange(of: app.pro.isPro) { _, isPro in if isPro { close() } }
            .appSheet(isPresented: $showsPro) { ProUpgradeSheet(entry: .notice) }
    }

    private func showIfDue() {
        guard !isGuideEmpty, price == nil else { return }
        // What was watched until now belongs before this notice.
        app.countWatchTime()
        guard let due = app.proNoticePrice else { return }
        price = due
        app.isShowingProNotice = true
        // Saved right away: the app may be closed with the notice still up.
        app.store.proNoticePacing.shown()
    }

    private func close(openingPro: Bool = false) {
        guard price != nil else { return }
        price = nil
        app.isShowingProNotice = false
        if !openingPro, !app.pro.isPro { app.store.proNoticePacing.dismissed() }
    }
}

private struct ProNotice: View {
    private enum Layout {
        static let width = PlatformMetric.value(tv: CGFloat(1_000), touch: 520)
        static let period = "."
    }

    let price: String
    let onClose: () -> Void
    let onShowPro: () -> Void

    @Environment(\.theme) private var theme
    @Environment(\.isShortLayout) private var isShortLayout
    @FocusState private var isCloseFocused: Bool
    @AccessibilityFocusState private var isTitleFocused: Bool

    /// Some currencies end in a period ("129,00 kr."), as the sentence after the price does.
    private var sentencePrice: String {
        price.hasSuffix(Layout.period) ? String(price.dropLast()) : price
    }

    var body: some View {
        // On iPhone in landscape, the live picture leaves little height.
        VStack(alignment: .leading, spacing: isShortLayout ? DesignTokens.Spacing.sm : DesignTokens.Spacing.md) {
            Text(verbatim: ProStore.productName)
                .font(Typography.headline)
                .foregroundStyle(theme.textPrimary)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($isTitleFocused)
            ProNoticeBenefits()
            PriceText.sentence(price: sentencePrice, size: Typography.Size.body) {
                String(localized: "\($0). One purchase, no subscription.",
                       comment: "The price of RetroGuide Pro, in a notice over the guide")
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
        .panel(padding: isShortLayout ? DesignTokens.Spacing.md : DesignTokens.Spacing.lg)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.large, style: .continuous))
        .shadow(color: .black.opacity(DesignTokens.Shadow.opacity), radius: DesignTokens.Shadow.radius, y: DesignTokens.Shadow.offsetY)
        .padding(isShortLayout ? DesignTokens.Spacing.sm : DesignTokens.Spacing.lg)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .onAppear {
            isCloseFocused = true
            #if os(iOS)
            // VoiceOver reads the notice out; on Apple TV it follows the remote's focus.
            isTitleFocused = true
            #endif
        }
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

/// The main Pro features, in two columns where they fit.
private struct ProNoticeBenefits: View {
    @Environment(\.isShortLayout) private var isShortLayout

    var body: some View {
        if isShortLayout {
            // One column would reach the live picture.
            grid(columns: 2)
                .lineLimit(1)
                .minimumScaleFactor(Typography.minimumScaleFactor)
        } else {
            ViewThatFits(in: .horizontal) {
                grid(columns: 2)
                grid(columns: 1)
            }
        }
    }

    private func grid(columns: Int) -> some View {
        let benefits = ProBenefit.highlights
        return Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: DesignTokens.Spacing.xl, verticalSpacing: DesignTokens.Spacing.sm) {
            ForEach(Array(stride(from: .zero, to: benefits.count, by: columns)), id: \.self) { start in
                GridRow {
                    ForEach(benefits[start..<min(start + columns, benefits.count)]) { ProNoticeBenefit(benefit: $0) }
                }
            }
        }
    }
}

private struct ProNoticeBenefit: View {
    let benefit: ProBenefit
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.md) {
            Image(systemName: benefit.systemImage)
                .foregroundStyle(theme.accent)
                .frame(width: DesignTokens.Spacing.xl)
                .accessibilityHidden(true)
            Text(benefit.title)
                .foregroundStyle(theme.textPrimary)
        }
        .font(Typography.bodyEmphasis)
    }
}

extension View {
    /// Shows the notice about RetroGuide Pro over the guide when it's due.
    func proNotice(isGuideEmpty: Bool) -> some View {
        modifier(ProNoticePresenter(isGuideEmpty: isGuideEmpty))
    }
}
