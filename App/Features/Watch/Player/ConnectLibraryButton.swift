import SwiftUI

/// The demo banner's button for connecting a library. On Apple TV, Right moves
/// to it from the picture, and Back or any other direction returns.
struct ConnectLibraryButton: View {
    let focus: FocusState<PlayerChromeFocus?>.Binding
    let onConnect: () -> Void
    let onLeave: () -> Void

    var body: some View {
        Button("Connect Your Library", systemImage: "link", action: onConnect)
            .buttonStyle(.retroPrimary)
            .focused(focus, equals: .connect)
            .accessibilityIdentifier("demo-connect-library")
            #if os(tvOS)
            .fixedSize()
            .onMoveCommand { _ in onLeave() }
            .remoteExitCommand(perform: onLeave)
            #endif
    }
}
