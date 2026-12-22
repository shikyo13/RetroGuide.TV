import RetroGuideKit
import SwiftUI

struct ChannelTitlesView: View {
    let channel: Channel
    var onExit: (() -> Void)?

    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    @State private var query = ""
    @State private var removedOnly = false
    @State private var rows: [ChannelTitle]?
    @State private var showsUpgrade = false
    #if os(tvOS)
    private enum Focus: Hashable {
        case filter(Bool)
        case title(String)
    }
    @FocusState private var focus: Focus?
    #endif

    private var removed: Set<String> { app.customization.removals(for: channel.definition) }

    var body: some View {
        SettingsPage(title: channel.name, onExit: onExit) {
            if app.parentalControls.needsAuthorization {
                Text("Unlock Settings to change this channel.").secondaryText()
            } else {
                TextField("Search", text: $query)
                    .font(Typography.settingsBody)
                    .padding(.horizontal, DesignTokens.Spacing.md)
                    .frame(minHeight: DesignTokens.Control.minimumHeight)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.medium))
                HStack(spacing: DesignTokens.Spacing.md) {
                    filterButton("All", removed: false)
                    filterButton("Removed", removed: true)
                }
                if let rows { titleList(rows) } else { ProgressView() }
            }
        }
        .task(id: app.lineupRevision) {
            let items = app.lineup.first { $0.id == channel.id }?.items ?? []
            let catalog = app.libraryIndex
            let exclusions = removed
            let task = Task.detached(priority: .userInitiated) {
                ChannelTitle.rows(items: items, removed: exclusions, catalog: catalog)
            }
            let result = await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
            guard !Task.isCancelled else { return }
            rows = result
        }
        .appSheet(isPresented: $showsUpgrade) {
            ProUpgradeSheet(entry: .guide, featuredBenefit: .removal(title: String(localized: "Remove from \(channel.name)")))
        }
    }

    private func filterButton(_ label: LocalizedStringKey, removed: Bool) -> some View {
        let selected = removed == removedOnly
        return Button {
            removedOnly = removed
        } label: {
            HStack(spacing: DesignTokens.Spacing.sm) {
                #if os(tvOS)
                if selected { Image(systemName: "checkmark").accessibilityHidden(true) }
                #endif
                Text(label)
            }
        }
        .buttonStyle(selected ? .retroPrimary : .retro)
        .accessibilityAddTraits(selected ? .isSelected : [])
        #if os(tvOS)
        .focused($focus, equals: .filter(removed))
        #endif
    }

    @ViewBuilder
    private func titleList(_ rows: [ChannelTitle]) -> some View {
        let word = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let excluded = removed
        let matches = rows.filter { (!removedOnly || excluded.contains($0.id)) && $0.matches(word) }
        if matches.isEmpty {
            if word.isEmpty && removedOnly {
                Text("No removed titles").secondaryText()
            } else {
                Text("No matching titles").secondaryText()
            }
        }
        LazyVStack(spacing: DesignTokens.Spacing.sm) {
            ForEach(matches) { title in
                let isOut = excluded.contains(title.id)
                let detail = isOut ? (removedOnly ? String(localized: "Put back") : String(localized: "Removed")) : nil
                CheckmarkRow(title: name(for: title), detail: detail, isSelected: !isOut) {
                    if isOut {
                        #if os(tvOS)
                        if removedOnly, let index = matches.firstIndex(where: { $0.id == title.id }) {
                            if matches.count == 1 {
                                focus = .filter(true)
                            } else {
                                let neighbor = index == matches.count - 1 ? index - 1 : index + 1
                                focus = .title(matches[neighbor].id)
                            }
                        }
                        #endif
                        app.restoreTitle(showID: title.id, on: channel.definition)
                    } else if app.pro.access.canRemoveFromChannels {
                        app.removeTitle(showID: title.id, fromChannel: channel.id)
                    } else {
                        showsUpgrade = true
                    }
                }
                .accessibilityAddTraits(isOut ? [] : .isSelected)
                #if os(tvOS)
                .focused($focus, equals: .title(title.id))
                #endif
            }
        }
    }

    private func name(for title: ChannelTitle) -> String {
        guard let name = title.name else { return String(localized: "A show no longer in your library") }
        if let year = title.year { return "\(name) (\(year))" }
        return name
    }
}
