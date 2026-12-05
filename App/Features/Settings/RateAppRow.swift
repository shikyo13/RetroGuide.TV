import SwiftUI

/// Rating from Settings. iPhone and iPad open the App Store's review sheet;
/// Apple TV can't open it, so it shows a code to scan with a phone. Someone
/// who chooses to rate is never asked automatically again.
struct RateAppRow: View {
    @Environment(AppModel.self) private var app
    #if os(iOS)
    @Environment(\.openURL) private var openURL
    #endif

    private var title: String { String(localized: "Rate \(AppIdentity.productName)") }

    var body: some View {
        #if os(tvOS)
        NavigationLink {
            RateAppCodeView()
                .onAppear { app.recordUsage(.rateTapped) }
        } label: {
            SettingsRowLabel(title: title, systemImage: "star.bubble", value: nil)
        }
        #else
        Button {
            RatingPrompter.choseToRate()
            app.recordUsage(.rateTapped)
            openURL(AppIdentity.writeReviewURL)
        } label: {
            SettingsRowLabel(title: title, systemImage: "star.bubble", value: nil, accessory: nil)
        }
        #endif
    }
}

#if os(tvOS)
/// The App Store review page as a code to scan.
private struct RateAppCodeView: View {
    private enum Layout {
        static let codeSize: CGFloat = 320
        static let codePadding: CGFloat = 20
    }

    @Environment(\.theme) private var theme

    var body: some View {
        SettingsPage(title: String(localized: "Rate \(AppIdentity.productName)")) {
            HStack(alignment: .center, spacing: DesignTokens.Spacing.xl) {
                QRCodeView(url: AppIdentity.writeReviewURL)
                    .frame(width: Layout.codeSize, height: Layout.codeSize)
                    .padding(Layout.codePadding)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.medium))
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                    Text("Enjoying \(AppIdentity.productName)?", comment: "Heading beside the code that opens the App Store review page")
                        .font(Typography.headline)
                        .foregroundStyle(theme.textPrimary)
                    Text("Scan the code with your iPhone or iPad camera to rate it on the App Store. A rating takes a few seconds and helps other people find the app.", comment: "Beside the code that opens the App Store review page on a phone")
                        .font(Typography.body)
                        .foregroundStyle(theme.textSecondary)
                }
            }
        }
    }
}
#endif
