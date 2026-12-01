import SwiftUI

private enum ProPurchaseBarLayout {
    /// Keeps the buttons a readable width on iPad.
    static let maxWidth: CGFloat = 480
}

/// The purchase buttons pinned below the Pro page on iPhone and iPad, so they
/// stay on screen however long the feature list is and however small the phone.
/// Over live TV the buttons sit above the picture-in-picture window and the free
/// version's banner (beside the window in landscape), so neither covers them.
struct ProPurchaseBar<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.theme) private var theme
    @Environment(\.pictureInPictureClearance) private var pictureInPictureClearance
    @Environment(\.adBannerClearance) private var adBannerClearance

    var body: some View {
        content()
            .columnWidth(ProPurchaseBarLayout.maxWidth)
            .padding(.horizontal, DesignTokens.Spacing.md)
            .padding(.trailing, pictureInPictureClearance.trailing)
            .padding(.top, DesignTokens.Spacing.sm)
            .padding(.bottom, max(pictureInPictureClearance.bottom, adBannerClearance))
            .frame(maxWidth: .infinity)
            .background {
                (theme.backgroundColors.last ?? theme.surface)
                    .ignoresSafeArea(edges: [.bottom, .horizontal])
            }
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(theme.textPrimary.opacity(DesignTokens.Opacity.faint))
                    .frame(height: DesignTokens.Stroke.thin)
            }
    }
}
