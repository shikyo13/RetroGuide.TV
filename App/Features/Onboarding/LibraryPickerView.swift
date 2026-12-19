import RetroGuideKit
import SwiftUI

/// Multi-select list of libraries. Used in onboarding and in Settings.
struct LibraryPickerView: View {
    private enum Layout {
        static let listWidth = PlatformMetric.value(tv: CGFloat(1_000), touch: 600)
    }

    let libraries: [MediaLibrary]
    let confirmTitle: String
    let filterDestination: ((MediaLibrary) -> LibraryFilterSettingsView)?
    let filteredIDs: Set<String>
    let onConfirm: (Set<String>) -> Void

    @State private var selection: Set<String>
    @Environment(\.theme) private var theme

    init(libraries: [MediaLibrary], initiallySelected: Set<String>? = nil, confirmTitle: String,
         filterDestination: ((MediaLibrary) -> LibraryFilterSettingsView)? = nil,
         filteredIDs: Set<String> = [], onConfirm: @escaping (Set<String>) -> Void) {
        self.libraries = libraries
        self.confirmTitle = confirmTitle
        self.filterDestination = filterDestination
        self.filteredIDs = filteredIDs
        self.onConfirm = onConfirm
        let defaultSelection = initiallySelected.flatMap { $0.isEmpty ? nil : $0 } ?? Set(libraries.map(\.id))
        _selection = State(initialValue: defaultSelection)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
            Text("Which libraries should be on TV?")
                .font(Typography.title)
                .foregroundStyle(theme.textPrimary)
            VStack(spacing: DesignTokens.Spacing.sm) {
                ForEach(libraries) { library in
                    HStack(spacing: DesignTokens.Spacing.sm) {
                        Button {
                            toggle(library.id)
                        } label: {
                            HStack(spacing: DesignTokens.Spacing.md) {
                                Image(systemName: selection.contains(library.id) ? "checkmark.circle.fill" : "circle")
                                Image(systemName: library.kind == .movies ? "film" : "tv")
                                Text(library.title)
                                Spacer()
                                Text(library.kind == .movies ? "Movies" : "TV Shows")
                                    .secondaryText()
                            }
                        }
                        .buttonStyle(.retroRow)
                        if selection.contains(library.id), let filterDestination {
                            NavigationLink {
                                filterDestination(library)
                            } label: {
                                Image(systemName: filteredIDs.contains(library.id) ? "line.3.horizontal.decrease.circle.fill" : "slider.horizontal.3")
                                    .accessibilityLabel("Filter What’s On for \(library.title)")
                                    .accessibilityValue(filteredIDs.contains(library.id) ? Text("Filtered") : Text("Any"))
                            }
                            .buttonStyle(.retro)
                        }
                    }
                }
            }
            Button {
                onConfirm(selection)
            } label: {
                Text(confirmTitle)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.retroPrimary)
            .disabled(selection.isEmpty)
        }
        .columnWidth(Layout.listWidth)
    }

    private func toggle(_ id: String) {
        if selection.contains(id) {
            selection.remove(id)
        } else {
            selection.insert(id)
        }
    }
}
