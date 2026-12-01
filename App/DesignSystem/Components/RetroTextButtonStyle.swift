import SwiftUI

/// A quiet text-only button for a secondary action beside a primary one
/// (Restore Purchase under Upgrade), still a full-size touch target.
struct RetroTextButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        RetroTextButtonBody(configuration: configuration)
    }
}

private struct RetroTextButtonBody: View {
    let configuration: ButtonStyleConfiguration

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.theme) private var theme

    var body: some View {
        configuration.label
            .font(Typography.caption)
            .foregroundStyle(theme.textSecondary)
            .frame(minHeight: DesignTokens.Control.minimumHeight)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed || !isEnabled ? DesignTokens.Opacity.muted : 1)
    }
}

extension ButtonStyle where Self == RetroTextButtonStyle {
    static var retroText: RetroTextButtonStyle { RetroTextButtonStyle() }
}
