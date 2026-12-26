import SwiftUI

/// A round, icon-only button for compact toolbars on iPhone and iPad. The
/// label's title remains its accessibility label.
struct RetroIconButtonStyle: ButtonStyle {
    /// Apple's minimum comfortable touch target.
    static let diameter: CGFloat = 44

    func makeBody(configuration: Configuration) -> some View {
        RetroIconButtonBody(configuration: configuration)
    }
}

private struct RetroIconButtonBody: View {
    let configuration: ButtonStyleConfiguration

    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.isIconButtonFaded) private var isFaded

    var body: some View {
        let opacity: Double = isFaded ? 0 : 1
        configuration.label
            .labelStyle(.iconOnly)
            .font(Typography.bodyEmphasis)
            .foregroundStyle((isEnabled ? theme.textPrimary : theme.textSecondary.opacity(DesignTokens.Opacity.muted)).opacity(opacity))
            .frame(width: RetroIconButtonStyle.diameter, height: RetroIconButtonStyle.diameter)
            .background(theme.surface.opacity(opacity), in: Circle())
            // With no circle to aim for, taps anywhere in the button frame
            // must still change the channel instead of hiding the banner.
            .contentShape(RoundedRectangle(cornerRadius: isFaded ? 0 : RetroIconButtonStyle.diameter / 2))
            .scaleEffect(configuration.isPressed ? DesignTokens.Scale.pressed : 1)
            .animation(DesignTokens.Motion.quickEase, value: configuration.isPressed)
    }
}

extension EnvironmentValues {
    /// Icon buttons are out of sight for a moment but still take taps, so
    /// quick repeated taps keep working.
    @Entry var isIconButtonFaded = false
}

extension ButtonStyle where Self == RetroIconButtonStyle {
    static var retroIcon: RetroIconButtonStyle { RetroIconButtonStyle() }
}
