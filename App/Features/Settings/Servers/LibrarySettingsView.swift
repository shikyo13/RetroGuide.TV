import RetroGuideKit
import SwiftUI

/// Lets the user change which libraries of a server feed the channels.
struct LibrarySettingsView: View {
    let account: ServerAccount

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    @State private var libraries: [MediaLibrary]?
    @State private var errorMessage: String?
    @State private var filterEdits: [String: ChannelRule] = [:]

    var body: some View {
        SettingsPage(title: account.name) {
            if let libraries {
                LibraryPickerView(
                    libraries: libraries,
                    initiallySelected: account.selectedLibraryIDs,
                    confirmTitle: saveTitle,
                    filterDestination: filterDestination
                ) { selection in
                    let filters = filterEdits
                    dismiss()
                    Task { await app.updateLibrarySelection(serverID: account.id, libraryIDs: selection, filters: filters) }
                }
            } else if let errorMessage {
                Text(errorMessage)
                    .font(Typography.body)
                    .foregroundStyle(theme.textSecondary)
            } else {
                ProgressView()
            }
        }
        .task {
            do {
                libraries = try await app.servers.libraries(forServer: account.id).filter { !app.preferences.commercials.libraryIDs.contains($0.id) }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private var saveTitle: String {
        app.isManagingStartup ? String(localized: "Save Libraries") : String(localized: "Save and Rebuild Channels")
    }

    private func filterDestination(_ library: MediaLibrary) -> LibraryFilterSettingsView {
        LibraryFilterSettingsView(account: account, library: library, saveTitle: saveTitle, rule: Binding(
            get: { filterEdits[library.id] ?? app.libraryChannelFilter(libraryID: library.id, account: account) },
            set: { filterEdits[library.id] = $0 }
        ))
    }
}

struct LibraryFilterSettingsView: View {
    let account: ServerAccount
    let library: MediaLibrary
    let saveTitle: String
    @Binding var rule: ChannelRule

    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    @State private var facets: LibraryFacets?
    @State private var errorMessage: String?

    var body: some View {
        SettingsPage(title: String(localized: "Filter What’s On")) {
            SettingsSection(library.title) {
                Text("Choose what’s eligible for automatic channels from this library. Go back to the library list, then choose \(saveTitle).")
                    .font(Typography.body)
                    .foregroundStyle(theme.textSecondary)
            }
            if let facets {
                WhatsOnFilters(rule: $rule, facets: facets)
            } else if let errorMessage {
                Text(errorMessage)
                    .font(Typography.body)
                    .foregroundStyle(theme.textSecondary)
            } else {
                ProgressView()
            }
        }
        .task(id: library.id) {
            do {
                facets = try await app.libraryFilterFacets(for: library, account: account)
            } catch {
                guard !Task.isCancelled else { return }
                errorMessage = error.localizedDescription
            }
        }
    }
}
