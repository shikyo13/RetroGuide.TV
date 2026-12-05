import RetroGuideKit
import SwiftUI

/// A row for a Pro feature the viewer doesn't have yet, where there's no
/// navigation to push a page (the Options panel): it opens the Pro page as a sheet.
struct ProLockedButton: View {
    let title: String
    let systemImage: String
    let entry: UsageEvent.ProEntry
    @State private var showsUpgrade = false

    var body: some View {
        Button {
            showsUpgrade = true
        } label: {
            SettingsRowLabel(title: title, systemImage: systemImage, value: ProLockedRow.badge, accessory: "lock.fill")
        }
        .buttonStyle(.retroRow)
        .appSheet(isPresented: $showsUpgrade) { ProUpgradeSheet(entry: entry) }
    }
}
