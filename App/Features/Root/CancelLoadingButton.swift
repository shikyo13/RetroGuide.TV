import SwiftUI

/// Cancel for the full-screen channel load. It waits a while before
/// appearing: a long first load is normal, and an early Cancel is easy to hit
/// by mistake (on Apple TV it's the only thing a click can reach, so there it
/// also asks first, with Keep Loading chosen).
struct CancelLoadingButton: View {
    private enum Timing {
        static let delay = PlatformMetric.value(tv: Duration.seconds(10), touch: .seconds(20))
    }

    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var isShown = false
    @State private var isConfirming = false
    /// On Apple TV a view that appears later doesn't get focus by itself, and
    /// this is the only thing on the screen a click could reach.
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.sm) {
            if isShown {
                #if !os(tvOS)
                Text("Taking a while?", comment: "Above the button that cancels a long channel load")
                    .font(Typography.callout)
                    .foregroundStyle(theme.textSecondary)
                #endif
                Button("Cancel Channel Loading") {
                    #if os(tvOS)
                    isConfirming = true
                    #else
                    model.cancelStartup()
                    #endif
                }
                .buttonStyle(.retro)
                .focused($isFocused)
                .transition(.opacity)
            }
        }
        .animation(DesignTokens.Motion.relaxedEase, value: isShown)
        .task {
            try? await Task.sleep(for: Timing.delay)
            isShown = true
            #if os(tvOS)
            isFocused = true
            #endif
        }
        .confirmationDialog("Stop loading channels?", isPresented: $isConfirming, titleVisibility: .visible) {
            Button("Keep Loading", role: .cancel) {}
            Button("Stop Loading", role: .destructive) { model.cancelStartup() }
        }
    }
}
