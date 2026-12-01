import RetroGuideKit
import SwiftUI

/// The Pro page shown on its own as a sheet, with its title and a Done button
/// (a sheet has no navigation bar of its own to carry them).
struct ProUpgradeSheet: View {
    let entry: UsageEvent.ProEntry
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ProUpgradeView().proEntry(entry)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        // The sheet covers live TV's PiP window and the ad banner.
        .environment(\.pictureInPictureClearance, EdgeInsets())
        .environment(\.adBannerClearance, .zero)
    }
}
