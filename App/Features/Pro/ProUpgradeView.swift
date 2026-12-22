import RetroGuideKit
import SwiftUI

/// What RetroGuide Pro includes, with the purchase and restore buttons.
struct ProUpgradeView: View {
    private enum Layout {
        /// Left-aligned under the list on Apple TV; centered in the pinned bar elsewhere.
        static let controlsAlignment = PlatformMetric.value(tv: HorizontalAlignment.leading, touch: .center)
        static let statusAlignment = PlatformMetric.value(tv: TextAlignment.leading, touch: .center)
        static let controlsSpacing = PlatformMetric.value(tv: DesignTokens.Spacing.md, touch: DesignTokens.Spacing.xxs)
        /// Between the holiday price and the button it belongs to, over the usual spacing.
        static let noticeSpacing = PlatformMetric.value(tv: CGFloat.zero, touch: DesignTokens.Spacing.xs)
    }

    var featuredBenefit: ProBenefit?
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    @Environment(\.proEntry) private var entry

    var body: some View {
        let pro = app.pro
        let featured = pro.isPro ? nil : (featuredBenefit ?? entry.featuredBenefit)
        SettingsPage(title: featured?.title ?? "RetroGuide Pro", wrapsTitleOnTouch: featured != nil) {
            if let featured {
                Text(featured.detail)
                    .font(Typography.bodyEmphasis)
                    .foregroundStyle(theme.textPrimary)
            }
            Text(pro.isPro ? "You have RetroGuide Pro. Thank you for supporting the app!" : "One purchase, no subscription. It unlocks Pro on your iPhone, iPad and Apple TV.")
                .font(Typography.body)
                .foregroundStyle(theme.textSecondary)
            #if os(tvOS)
            // Focus starts on Upgrade: above the list, the page doesn't scroll
            // its title away to reach it.
            if !pro.isPro {
                purchaseControls(pro)
            }
            #endif
            SettingsSection(String(localized: "Included", comment: "Heading above the list of features RetroGuide Pro adds")) {
                ForEach(ProBenefit.all.filter { $0.id != featured?.id }) { benefit in
                    ProBenefitRow(benefit: benefit)
                }
            }
        }
        #if !os(tvOS)
        // The pinned bar below already leaves room for the PiP window.
        .transformEnvironment(\.pictureInPictureClearance) { if !pro.isPro { $0.bottom = .zero } }
        // Pinned below the list so Upgrade and Restore are always on screen.
        .safeAreaInset(edge: .bottom, spacing: .zero) {
            if !pro.isPro {
                ProPurchaseBar { purchaseControls(pro) }
            }
        }
        #endif
        .task { await pro.loadProductIfNeeded() }
        .onAppear {
            if !pro.isPro { app.recordUsage(.proViewed, detail: entry.rawValue) }
        }
    }

    @ViewBuilder
    private func purchaseControls(_ pro: ProStore) -> some View {
        VStack(alignment: Layout.controlsAlignment, spacing: Layout.controlsSpacing) {
            if pro.holidayPrice != nil {
                Text("Holiday price through December 31")
                    .font(Typography.bodyEmphasis)
                    .foregroundStyle(theme.textPrimary)
                    .multilineTextAlignment(Layout.statusAlignment)
                    .padding(.bottom, Layout.noticeSpacing)
            }
            Button {
                Task { await pro.purchase() }
            } label: {
                Label { buyTitle(pro) } icon: { Image(systemName: "star.fill") }
                    #if !os(tvOS)
                    .frame(maxWidth: .infinity)
                    #endif
            }
            .buttonStyle(.retroPrimary)
            .disabled(pro.product == nil || pro.purchaseState == .purchasing || pro.purchaseState == .restoring)

            if pro.product == nil, !pro.isLoadingProduct {
                Button {
                    Task { await pro.loadProductIfNeeded() }
                } label: {
                    Label("Try Again", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.retro)
            }

            Button {
                Task { await pro.restore() }
            } label: {
                Label("Restore Purchase", systemImage: "arrow.clockwise")
            }
            #if os(tvOS)
            .buttonStyle(.retro)
            #else
            .buttonStyle(.retroText)
            .labelStyle(.titleOnly)
            #endif
            .disabled(pro.purchaseState == .restoring || pro.purchaseState == .purchasing)

            if let status = statusMessage(pro) {
                Text(status)
                    .font(Typography.caption)
                    .foregroundStyle(theme.textSecondary)
                    .multilineTextAlignment(Layout.statusAlignment)
            }
        }
    }

    @ViewBuilder
    private func buyTitle(_ pro: ProStore) -> some View {
        if let price = pro.displayPrice {
            PriceText(price: price) { String(localized: "Upgrade for \($0)") }
        } else {
            Text(pro.isLoadingProduct ? String(localized: "Contacting the App Store…") : String(localized: "Couldn't reach the App Store"))
        }
    }

    private func statusMessage(_ pro: ProStore) -> String? {
        switch pro.purchaseState {
        case .idle: nil
        case .purchasing: String(localized: "Contacting the App Store…")
        case .pending: String(localized: "Waiting for approval. Pro unlocks as soon as the purchase goes through.")
        case .failed(let message): String(localized: "The purchase didn't go through: \(message)")
        case .unverified: String(localized: "The App Store couldn't verify the purchase. Try Restore Purchase.")
        case .restoring: String(localized: "Checking your purchases…")
        case .restored: String(localized: "Pro restored.")
        case .nothingToRestore: String(localized: "No RetroGuide Pro purchase was found for this Apple Account.")
        case .restoreFailed(let message): String(localized: "Couldn't reach the App Store: \(message)")
        }
    }
}

/// One line of the Pro feature list.
private struct ProBenefitRow: View {
    let benefit: ProBenefit
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.md) {
            Image(systemName: benefit.systemImage)
                .foregroundStyle(theme.accent)
                .frame(width: DesignTokens.Spacing.xl)
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.hairline) {
                Text(benefit.title)
                    .font(Typography.bodyEmphasis)
                    .foregroundStyle(theme.textPrimary)
                Text(benefit.detail)
                    .font(Typography.caption)
                    .foregroundStyle(theme.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
