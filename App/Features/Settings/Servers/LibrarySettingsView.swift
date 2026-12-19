import RetroGuideKit
import SwiftUI

struct LibrarySettingsView: View {
    let account: ServerAccount

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    @State private var libraries: [MediaLibrary]?
    @State private var errorMessage: String?
    @State private var opened: Set<String> = []
    @State private var conflict = false

    var body: some View {
        SettingsPage(title: account.name) {
            if let libraries {
                LibraryPickerView(
                    libraries: libraries,
                    initiallySelected: opened,
                    confirmTitle: app.isManagingStartup ? String(localized: "Save Libraries") : String(localized: "Save and Rebuild Channels"),
                    filterDestination: filterDestination,
                    filteredIDs: Set(libraries.filter { !app.libraryChannelFilter(libraryID: $0.id, account: account).isUnconstrained }.map(\.id))
                ) { selection in
                    let update = app.updateLibrarySelection(account: account, selected: selection,
                                                            available: Set(libraries.map(\.id)), opened: opened)
                    if update == .conflict { conflict = true }
                    else { dismiss() }
                }
                .id(opened)
            } else if let errorMessage {
                Text(errorMessage).font(Typography.body).foregroundStyle(theme.textSecondary)
            } else {
                ProgressView()
            }
        }
        .task {
            guard libraries == nil else { return }
            do {
                let available = try await app.servers.libraries(forServer: account.id)
                opened = app.currentAccount(account)?.selectedLibraryIDs ?? account.selectedLibraryIDs
                libraries = available.filter { !app.preferences.commercials.libraryIDs.contains($0.id) }
            } catch {
                guard !Task.isCancelled else { return }
                errorMessage = error.localizedDescription
            }
        }
        .alert("Libraries changed on another device", isPresented: $conflict) {
            Button("Reload") { opened = app.currentAccount(account)?.selectedLibraryIDs ?? opened }
            Button("Cancel", role: .cancel) { dismiss() }
        }
    }

    private func filterDestination(_ library: MediaLibrary) -> LibraryFilterSettingsView {
        LibraryFilterSettingsView(account: account, library: library, rule: Binding(
            get: { app.libraryChannelFilter(libraryID: library.id, account: account) },
            set: { app.setLibraryChannelFilter($0, libraryID: library.id, account: account) }
        ))
    }
}

struct LibraryFilterSettingsView: View {
    let account: ServerAccount
    let library: MediaLibrary
    @Binding var rule: ChannelRule

    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    @State private var facets: LibraryFacets?
    @State private var errorMessage: String?

    var body: some View {
        SettingsPage(title: String(localized: "Filter What’s On")) {
            if app.parentalControls.needsAuthorization {
                Text("Unlock Settings").secondaryText()
            } else {
                SettingsSection(library.title) {
                    Text("Custom channels won’t change.").secondaryText()
                    if !rule.isUnconstrained {
                        Button("Clear filters") { rule = ChannelRule() }
                            .buttonStyle(.retro)
                    }
                }
                if let facets {
                    WhatsOnFilters(rule: $rule, facets: facets, libraryKind: library.kind)
                } else if let errorMessage {
                    Text(errorMessage).font(Typography.body).foregroundStyle(theme.textSecondary)
                } else {
                    ProgressView()
                }
            }
        }
        .task(id: library.id) {
            do {
                let loaded = try await app.libraryFilterFacets(for: library, account: account)
                guard !Task.isCancelled else { return }
                facets = loaded
            } catch {
                guard !Task.isCancelled else { return }
                errorMessage = error.localizedDescription
            }
        }
    }
}
