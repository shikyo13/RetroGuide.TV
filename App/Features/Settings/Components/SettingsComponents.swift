import SwiftUI

/// Scrollable settings page with a large title. Content sits to the left so
/// the picture-in-picture live picture has the bottom-right corner.
private enum SettingsLayout {
    static let contentWidth = PlatformMetric.value(tv: CGFloat(1_150), touch: 720)
    /// Left on Apple TV, beside the picture-in-picture window; centered on
    /// iPhone and iPad, where the window sits below or beside the content.
    static let columnAlignment = PlatformMetric.value(tv: Alignment.leading, touch: .center)
}

struct SettingsPage<Content: View>: View {
    let title: String
    var wrapsTitleOnTouch = false
    /// Closes Settings from its first page (Menu on Apple TV, Done on iPhone
    /// and iPad). Pages pushed inside Settings leave it `nil` to go back one level.
    var onExit: (() -> Void)?
    @ViewBuilder var content: () -> Content

    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.pictureInPictureClearance) private var pictureInPictureClearance

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xl) {
                #if os(tvOS)
                heading
                #else
                if wrapsTitleOnTouch { heading }
                #endif
                content()
            }
            .columnWidth(SettingsLayout.contentWidth, alignment: .leading)
            .padding(.vertical, DesignTokens.Spacing.xl)
            .frame(maxWidth: .infinity, alignment: SettingsLayout.columnAlignment)
        }
        .screenBackground()
        .crtEffect()
        #if os(tvOS)
        // Focused rows grow slightly; let them draw past the scroll edges.
        .scrollClipDisabled()
        .toolbar(.hidden, for: .navigationBar)
        // Menu goes back one level, or closes Settings from its first page.
        .remoteExitCommand { (onExit ?? { dismiss() })() }
        #else
        .contentMargins(.leading, DesignTokens.Spacing.md, for: .scrollContent)
        .contentMargins(.trailing, DesignTokens.Spacing.md + pictureInPictureClearance.trailing, for: .scrollContent)
        .contentMargins(.bottom, pictureInPictureClearance.bottom, for: .scrollContent)
        .navigationTitle(wrapsTitleOnTouch ? "" : title)
        .navigationBarTitleDisplayMode(wrapsTitleOnTouch ? .inline : .large)
        .toolbar {
            if let onExit {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: onExit)
                }
            }
        }
        #endif
    }

    private var heading: some View {
        Text(title)
            .font(Typography.title)
            .foregroundStyle(theme.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A titled group of settings rows.
struct SettingsSection<Content: View, Action: View>: View {
    let title: String
    @ViewBuilder var action: () -> Action
    @ViewBuilder var content: () -> Content

    @Environment(\.theme) private var theme

    init(_ title: String, @ViewBuilder action: @escaping () -> Action, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.action = action
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
            HStack(spacing: DesignTokens.Spacing.sm) {
                Text(title.localizedUppercase)
                    .font(Typography.captionEmphasis)
                    .foregroundStyle(theme.accentSecondary)
                Spacer(minLength: 0)
                action()
            }
            VStack(spacing: DesignTokens.Spacing.sm) {
                content()
            }
            .buttonStyle(.retroRow)
        }
    }
}

extension SettingsSection where Action == EmptyView {
    init(_ title: String, @ViewBuilder content: @escaping () -> Content) {
        self.init(title, action: { EmptyView() }, content: content)
    }
}

/// Icon, title and trailing value, adapting its colors when the row is focused.
struct SettingsRowLabel: View {
    let title: String
    let systemImage: String
    let value: String?
    /// Shown in place of `value` where that doesn't fit beside the title on one line.
    var shortValue: String?
    /// The whole value below the title, as with accessibility text sizes.
    var isStacked = false
    var accessory: String? = "chevron.right"
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        if let shortValue {
            ViewThatFits(in: .horizontal) {
                row(value: value)
                row(value: shortValue)
            }
        } else {
            row(value: value)
        }
    }

    private var stacksValue: Bool {
        isStacked || textSize.isAccessibilitySize
    }

    private func row(value: String?) -> some View {
        HStack(spacing: DesignTokens.Spacing.md) {
            Image(systemName: systemImage)
                .font(Typography.body)
                .frame(width: DesignTokens.Spacing.xl)
            if stacksValue, let value {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
                    Text(title)
                    Text(value).font(Typography.settingsCaption).secondaryText()
                }
                .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(title)
            }
            Spacer(minLength: DesignTokens.Spacing.md)
            if let value, !stacksValue {
                Text(value)
                    .font(Typography.settingsCaption)
                    .secondaryText()
                    .lineLimit(1)
            }
            if let accessory {
                Image(systemName: accessory)
                    .secondaryText()
            }
        }
    }
}

/// A selectable row with a checkmark, for single- and multi-choice lists.
struct CheckmarkRow: View {
    let title: String
    var detail: String?
    let isSelected: Bool
    let action: () -> Void

    /// iPhone in portrait: the detail goes under the title so neither is squeezed.
    @Environment(\.isNarrowLayout) private var isNarrowLayout

    var body: some View {
        Button(action: action) {
            HStack(spacing: DesignTokens.Spacing.md) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                if isNarrowLayout {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.hairline) {
                        titleText
                        if let detail {
                            Text(detail).secondaryText()
                        }
                    }
                    Spacer(minLength: .zero)
                } else {
                    titleText
                    Spacer(minLength: DesignTokens.Spacing.md)
                    if let detail {
                        Text(detail).secondaryText()
                    }
                }
            }
        }
        .buttonStyle(.retroRow)
    }

    /// The option's name gets room before its description, and a second line
    /// when a translation needs it, so it's never cut off.
    private var titleText: some View {
        Text(title)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
            .layoutPriority(1)
    }
}

/// Short values repeated across settings rows, with one translation each.
enum SettingsValueText {
    static var on: String { String(localized: "On", comment: "Settings row value: the option is turned on") }
    static var off: String { String(localized: "Off", comment: "Settings row value: the option is turned off") }

    static func onOff(_ isOn: Bool) -> String { isOn ? on : off }
}
