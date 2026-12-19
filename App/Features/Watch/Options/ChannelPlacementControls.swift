import RetroGuideKit
import SwiftUI

/// "Why is this here?" for what's on, and (with RetroGuide Pro) taking it off
/// the channel when it doesn't belong.
struct ChannelPlacementControls: View {
    let channel: Channel
    let item: MediaItem

    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    @State private var isExplaining = false
    @State private var isConfirmingRemoval = false
    /// The title just removed, so it can be put back right away (the
    /// channel has moved on to something else by then).
    @State private var removed: (showID: String, name: String)?

    var body: some View {
        controls
            // A new program has its own reasons.
            .onChange(of: item.showID) { isExplaining = false }
            .onChange(of: channel.id) { removed = nil }
    }

    @ViewBuilder
    private var controls: some View {
        Button {
            isExplaining.toggle()
        } label: {
            SettingsRowLabel(title: String(localized: "Why is this here?"), systemImage: "questionmark.circle", value: nil, accessory: isExplaining ? "chevron.up" : "chevron.down")
        }
        .buttonStyle(.retroRow)
        if isExplaining {
            note(PlacementText.explanation(
                of: app.libraryIndex.placement(of: item, under: channel.definition.rule),
                title: item.headline,
                on: channel
            ))
        }
        if let removed, !app.parentalControls.needsAuthorization,
           app.customization.removals(for: channel.definition).contains(removed.showID) {
            note(String(localized: "\(removed.name) is removed from \(channel.name). Settings › Advanced › Removed from channels lists everything you've removed."))
            Button {
                app.restoreTitle(showID: removed.showID, on: channel.definition)
                self.removed = nil
            } label: {
                SettingsRowLabel(title: String(localized: "Undo: put \(removed.name) back"), systemImage: "arrow.uturn.backward", value: nil, accessory: nil)
            }
            .buttonStyle(.retroRow)
        }
        if channel.definition.source != .series {
            if app.parentalControls.needsAuthorization {
                note(String(localized: "Unlock Settings to change this channel."))
            } else if app.pro.access.canRemoveFromChannels {
                Button {
                    isConfirmingRemoval = true
                } label: {
                    SettingsRowLabel(title: removeTitle, systemImage: "minus.circle", value: nil, accessory: nil)
                }
                .buttonStyle(.retroRow)
                .confirmationDialog("Remove \(item.headline) from \(channel.name)?", isPresented: $isConfirmingRemoval, titleVisibility: .visible) {
                    Button("Remove", role: .destructive) {
                        if app.removeTitle(showID: item.showID, fromChannel: channel.id) {
                            removed = (item.showID, item.headline)
                        }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text(removalExplanation)
                }
            } else {
                ProLockedButton(
                    title: removeTitle, systemImage: "minus.circle", entry: .other,
                    featuredBenefit: ProBenefit(
                        id: "removal", systemImage: "minus.circle", title: removeTitle,
                        detail: removalExplanation
                    )
                )
            }
        }
    }

    private var removalExplanation: String {
        String(localized: "It stays on your other channels. You can put it back any time in Settings › Advanced › Removed from channels.")
    }

    /// "Remove this show from this channel", or "…movie…" for a movie.
    private var removeTitle: String {
        item.series == nil
            ? String(localized: "Remove this movie from this channel")
            : String(localized: "Remove this show from this channel")
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(Typography.body)
            .foregroundStyle(theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
