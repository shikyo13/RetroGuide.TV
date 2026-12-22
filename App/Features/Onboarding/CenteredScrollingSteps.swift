import SwiftUI

extension View {
    /// Centers a setup step, and scrolls it when it doesn't fit (a phone in
    /// landscape). Apple TV steps are laid out to fit the screen.
    func centeredScrollingStep() -> some View {
        #if os(tvOS)
        self
        #else
        GeometryReader { proxy in
            ScrollView {
                frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        #endif
    }
}
