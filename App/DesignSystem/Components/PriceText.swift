import SwiftUI

/// A localized one-line sentence with a price in it, the price laid out on its
/// own so it gets the standard font. Text in some scripts (Odia) is drawn with
/// that script's font, whose Latin digits have their own shapes: "$9.99" set
/// inside it can read as a different number.
struct PriceText: View {
    let price: String
    /// Builds the localized sentence around what it's given; called with a
    /// marker to find where the price goes.
    let format: (String) -> String

    var body: some View {
        let parts = format(Self.marker).components(separatedBy: Self.marker)
        if parts.count == 2 {
            HStack(spacing: DesignTokens.Spacing.xs) {
                fragment(parts[0])
                Self.amount(price, size: Typography.Size.body)
                fragment(parts[1])
            }
        } else {
            Text(verbatim: format(price))
        }
    }

    /// The same for a sentence that can run over several lines, in the font size it's shown at.
    static func sentence(price: String, size: CGFloat, format: (String) -> String) -> Text {
        let parts = format(marker).components(separatedBy: marker)
        guard parts.count == 2, needsLatinDigitsFont else { return Text(verbatim: format(price)) }
        return Text("\(Text(verbatim: parts[0]))\(amount(price, size: size))\(Text(verbatim: parts[1]))")
    }

    @ViewBuilder
    private func fragment(_ text: String) -> some View {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty { Text(verbatim: trimmed) }
    }

    /// The price in a Latin font where the app's language needs one; elsewhere
    /// it keeps the surrounding font.
    private static func amount(_ price: String, size: CGFloat) -> Text {
        let amount = Text(verbatim: price)
        guard needsLatinDigitsFont else { return amount }
        return amount.font(.custom(Typography.LatinDigits.fontName, fixedSize: size))
    }

    /// True in app languages whose system font draws Latin digits in the
    /// script's own style (Odia's "9" looks like its "2").
    private static let needsLatinDigitsFont: Bool = {
        let shown = Bundle.main.preferredLocalizations.first ?? ""
        return Typography.LatinDigits.languages.contains(shown)
    }()
    /// Unlikely in any translation; stands in for the price.
    private static let marker = "\u{E000}"
}
