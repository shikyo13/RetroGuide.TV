import SwiftUI

/// The app's standard focusable button: a themed capsule that fills with the
/// focus color and lifts slightly when focused. On iPhone and iPad, where
/// nothing is focused, a primary button always wears the focus color so the
/// next step stands out.
struct RetroButtonStyle: ButtonStyle {
    enum Prominence {
        case primary
        case secondary
    }

    var prominence: Prominence = .secondary
    var scaleAnchor: UnitPoint = .center
    var expandsOnFocus = true

    func makeBody(configuration: Configuration) -> some View {
        RetroButtonBody(configuration: configuration, prominence: prominence, scaleAnchor: scaleAnchor, expandsOnFocus: expandsOnFocus)
    }
}

private struct RetroButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let prominence: RetroButtonStyle.Prominence
    let scaleAnchor: UnitPoint
    let expandsOnFocus: Bool

    @Environment(\.isFocused) private var isFocused
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.theme) private var theme

    var body: some View {
        configuration.label
            .font(Typography.bodyEmphasis)
            .foregroundStyle(isHighlighted ? theme.textOnFocus : theme.textPrimary)
            .padding(.horizontal, DesignTokens.Spacing.lg)
            .padding(.vertical, DesignTokens.Spacing.sm)
            .frame(minHeight: DesignTokens.Control.minimumHeight)
            .background(background)
            .clipShape(Capsule())
            .scaleEffect(scale, anchor: scaleAnchor)
            .shadow(
                color: .black.opacity(isFocused ? DesignTokens.Shadow.opacity : .zero),
                radius: DesignTokens.Shadow.radius,
                y: DesignTokens.Shadow.offsetY
            )
            .animation(DesignTokens.Motion.quickEase, value: isFocused)
            .animation(DesignTokens.Motion.quickEase, value: configuration.isPressed)
            .opacity(isEnabled ? 1 : DesignTokens.Opacity.muted)
    }

    private var isHighlighted: Bool {
        #if os(tvOS)
        isFocused
        #else
        isFocused || prominence == .primary
        #endif
    }

    private var background: Color {
        if isHighlighted { return theme.focusFill }
        return prominence == .primary ? theme.surfaceRaised : theme.surface
    }

    private var scale: CGFloat {
        if configuration.isPressed { return DesignTokens.Scale.pressed }
        return isFocused && expandsOnFocus ? DesignTokens.Scale.focused : 1
    }
}

extension ButtonStyle where Self == RetroButtonStyle {
    static var retro: RetroButtonStyle { RetroButtonStyle() }
    static var retroPrimary: RetroButtonStyle { RetroButtonStyle(prominence: .primary) }
}
