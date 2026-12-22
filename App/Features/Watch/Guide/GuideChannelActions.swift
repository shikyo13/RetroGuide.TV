import Observation
import RetroGuideKit
import SwiftUI

@MainActor @Observable
final class GuideChannelActions {
    struct Removal: Identifiable {
        let id = UUID()
        let channel: ChannelDefinition
        let title: String
        let name: String
    }

    var managed: Channel?
    var removal: Removal?
    var showsUpgrade = false
    /// Names the Pro page after what the viewer tried to do. Kept while the page closes.
    private(set) var upgradeTitle = ""

    func offerUpgrade(toRemoveFrom channel: Channel) {
        upgradeTitle = String(localized: "Remove from \(channel.name)")
        showsUpgrade = true
    }

    func pendingUndo(in app: AppModel) -> Removal? {
        guard let removal, !app.parentalControls.needsAuthorization,
              app.customization.removals(for: removal.channel).contains(removal.title) else { return nil }
        return removal
    }

    func undo(in app: AppModel) {
        guard let removal = pendingUndo(in: app) else { return }
        app.restoreTitle(showID: removal.title, on: removal.channel)
        self.removal = nil
    }
}

struct GuideTitleMenu: View {
    let channel: Channel
    let item: MediaItem

    @Environment(AppModel.self) private var app
    @Environment(GuideChannelActions.self) private var actions

    var body: some View {
        if channel.supportsTitleList && !app.parentalControls.needsAuthorization {
            Button("Remove from \(channel.name)", systemImage: "minus.circle") {
                if !app.pro.access.canRemoveFromChannels {
                    actions.offerUpgrade(toRemoveFrom: channel)
                } else if app.removeTitle(showID: item.showID, fromChannel: channel.id) {
                    actions.removal = .init(channel: channel.definition, title: item.showID, name: item.headline)
                }
            }
            Button("Manage \(channel.name)", systemImage: "list.bullet") {
                actions.removal = nil
                actions.managed = channel
            }
        }
    }
}

extension Channel {
    var supportsTitleList: Bool { definition.source != .series && definition.source != .custom }
}

struct GuideChannelControls: ViewModifier {
    private enum Timing {
        static let undoDuration: Duration = .seconds(8)
    }

    @Environment(AppModel.self) private var app
    @State private var actions = GuideChannelActions()
    #if os(tvOS)
    @FocusState private var undoFocused: Bool
    #endif

    func body(content: Content) -> some View {
        content
            .environment(actions)
            .overlay(alignment: .top) {
                if let removal = actions.pendingUndo(in: app) {
                    HStack(spacing: DesignTokens.Spacing.md) {
                        Text("\(removal.name) removed")
                            .font(Typography.settingsBody)
                            .lineLimit(2)
                        Button("Undo") { actions.undo(in: app) }
                            .buttonStyle(.retroPrimary)
                            #if os(tvOS)
                            .focused($undoFocused)
                            .defaultFocus($undoFocused, true)
                            .onMoveCommand { _ in actions.removal = nil }
                            .remoteExitCommand { actions.removal = nil }
                            #endif
                    }
                    .panel()
                    .padding(DesignTokens.Spacing.md)
                    .onDisappear {
                        if actions.removal?.id == removal.id { actions.removal = nil }
                    }
                    .task(id: removal.id) {
                        do { try await Task.sleep(for: Timing.undoDuration) } catch { return }
                        if actions.removal?.id == removal.id { actions.removal = nil }
                    }
                }
            }
            .fullScreenCover(item: $actions.managed) { channel in
                NavigationStack {
                    ChannelTitlesView(channel: channel, onExit: { actions.managed = nil })
                }
            }
            .appSheet(isPresented: $actions.showsUpgrade) {
                ProUpgradeSheet(entry: .guide, featuredBenefit: .removal(title: actions.upgradeTitle))
            }
    }
}
