import RetroGuideKit
import SwiftUI

/// Builds or edits a custom channel from any combination of filters, with a live preview.
struct ChannelEditorView: View {
    private enum Layout {
        static let sampleShowCount = 6
    }

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    @State private var draft: ChannelDefinition
    @State private var previewItems: [MediaItem] = []
    private let isNew: Bool
    private let editingIndex: LibraryIndex?
    private let suggestedNumber: Int?
    private let onDelete: (() -> Void)?
    @State private var confirmsDeletion = false
    private let onSave: ((ChannelDefinition) -> Void)?

    init(existing: ChannelDefinition?, index: LibraryIndex? = nil, nextNumber: Int? = nil,
         onSave: ((ChannelDefinition) -> Void)? = nil, onDelete: (() -> Void)? = nil) {
        editingIndex = index
        suggestedNumber = nextNumber
        self.onSave = onSave
        self.onDelete = onDelete
        isNew = existing == nil
        _draft = State(initialValue: existing ?? ChannelDefinition(
            id: LineupCustomization.customChannelID(),
            number: ChannelNumbering.custom.lowerBound,
            name: "",
            rule: ChannelRule(),
            ordering: .blockShuffle,
            source: .custom
        ))
    }

    var body: some View {
        SettingsPage(title: isNew ? String(localized: "New Channel") : String(localized: "Edit Channel")) {
            SettingsSection(String(localized: "Name")) {
                TextField("Channel name", text: $draft.name)
            }
            WhatsOnFilters(rule: $draft.rule, facets: (editingIndex ?? app.libraryIndex).facets)
            ScheduleOrderSection(selection: draft.ordering) { draft.ordering = $0 }
            previewSummary
            Button(isNew ? "Create Channel" : "Save Changes", action: save)
                .buttonStyle(.retroPrimary)
                .disabled(!canSave)
            if onDelete != nil {
                Button("Delete Channel", role: .destructive) { confirmsDeletion = true }.buttonStyle(.retro)
            }
        }
        .confirmationDialog("Delete this channel?", isPresented: $confirmsDeletion) {
            Button("Delete Channel", role: .destructive) { onDelete?(); dismiss() }
        }
        .task(id: draft.rule) {
            previewItems = editingIndex.map { LineupBuilder(curated: []).preview(rule: draft.rule, in: $0) } ?? app.previewItems(for: draft.rule)
        }
    }

    private var previewSummary: some View {
        let runtime = previewItems.reduce(.zero) { $0 + $1.duration }
        let shows = Array(Set(previewItems.map(\.headline))).sorted().prefix(Layout.sampleShowCount)
        return VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
            Text(previewItems.isEmpty ? "Nothing matches yet" : "\(previewItems.count) programs · \(ScheduleFormatting.hours(runtime))")
                .font(Typography.headline)
                .foregroundStyle(previewItems.isEmpty ? theme.textSecondary : theme.accent)
            if !shows.isEmpty {
                Text(shows.joined(separator: " · "))
                    .font(Typography.caption)
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(2)
            }
        }
    }

    private var canSave: Bool {
        !draft.name.trimmingCharacters(in: .whitespaces).isEmpty && (!previewItems.isEmpty || (!isNew && onSave != nil))
    }

    private func save() {
        var definition = draft
        definition.name = draft.name.trimmingCharacters(in: .whitespaces)
        definition.callSign = CallSign.make(from: definition.name)
        if isNew {
            definition.number = suggestedNumber ?? app.customization.nextCustomChannelNumber
        }
        if let onSave { onSave(definition) } else { app.saveCustomChannel(definition) }
        dismiss()
    }
}

/// The same filter controls for custom channels and automatic-channel library rules.
struct WhatsOnFilters: View {
    @Binding var rule: ChannelRule
    let facets: LibraryFacets
    var libraryKind: MediaLibrary.Kind?

    var body: some View {
        SettingsSection(String(localized: "What's on")) {
            if libraryKind == nil {
                ForEach(MediaKind.allCases, id: \.self) { kind in
                    CheckmarkRow(title: kind.displayName, isSelected: rule.kinds.contains(kind)) {
                        rule.kinds.formSymmetricDifference([kind])
                    }
                }
            }
            filterLink(String(localized: "Genres"), systemImage: "theatermasks", options: facets.categories.map(FacetOption.init), selection: categorySelection)
            if libraryKind != .movies {
                filterLink(String(localized: "Shows"), systemImage: "tv", options: facets.series.map(FacetOption.init), selection: $rule.seriesIDs)
            }
            if libraryKind == nil || !facets.networks.isEmpty {
                filterLink(String(localized: "Networks"), systemImage: "antenna.radiowaves.left.and.right", options: facets.networks.map(FacetOption.init), selection: $rule.networks)
            }
            if libraryKind == nil || !facets.collections.isEmpty {
                filterLink(String(localized: "Collections"), systemImage: "square.stack", options: facets.collections.map(FacetOption.init), selection: $rule.collections)
            }
            filterLink(String(localized: "Decades"), systemImage: "calendar", options: facets.decades.map(FacetOption.init), selection: decadeSelection)
            filterLink(String(localized: "Audience"), systemImage: "person.2", options: audienceOptions, selection: audienceSelection)
            if libraryKind == nil {
                filterLink(String(localized: "Libraries"), systemImage: "books.vertical", options: facets.libraries.map(FacetOption.init), selection: $rule.libraryIDs)
            }
        }
    }

    private func filterLink(
        _ title: String,
        systemImage: String,
        options: [FacetOption],
        selection: Binding<Set<String>>
    ) -> some View {
        NavigationLink {
            FacetPickerView(title: title, options: options, selection: selection)
        } label: {
            SettingsRowLabel(title: title, systemImage: systemImage, value: summary(of: selection.wrappedValue, in: options))
        }
    }

    // MARK: - Selection adapters

    private func summary(of selection: Set<String>, in options: [FacetOption]) -> String {
        guard !selection.isEmpty else { return FacetPickerView.anyTitle }
        let names = options.filter { selection.contains($0.id) }.map(\.title)
        return names.count == 1 && selection.count == 1 ? names[0] : String(localized: "\(selection.count) selected")
    }

    private var audienceOptions: [FacetOption] {
        Audience.allCases.map { FacetOption(id: $0.rawValue, title: $0.displayName, detail: nil) }
    }

    private var audienceSelection: Binding<Set<String>> {
        Binding(
            get: { Set(rule.audiences.map(\.rawValue)) },
            set: { rule.audiences = Set($0.compactMap(Audience.init(rawValue:))) }
        )
    }

    /// Genres are chosen from canonical categories so every server's spellings match.
    private var categorySelection: Binding<Set<String>> {
        Binding(
            get: { Set(rule.categories.map(\.rawValue)) },
            set: { rule.categories = Set($0.compactMap(GenreCategory.init(rawValue:))) }
        )
    }

    private var decadeSelection: Binding<Set<String>> {
        Binding(
            get: { Set(rule.decades.map(String.init)) },
            set: { rule.decades = Set($0.compactMap(Int.init)) }
        )
    }
}
