import Foundation
import Testing
@testable import RetroGuideKit

@Suite("LineupBuilder")
struct LineupBuilderTests {
    private let comedy = ChannelDefinition(id: "c.comedy", number: 2, name: "Comedy", rule: ChannelRule(genres: ["Comedy"]), source: .curated)
    private let everything = ChannelDefinition(id: "c.all", number: 3, name: "Everything", callSign: "ALL", rule: ChannelRule(), source: .curated)
    private let horror = ChannelDefinition(id: "c.horror", number: 4, name: "Horror", rule: ChannelRule(genres: ["Horror"]), source: .curated)

    private let options = LineupOptions(minimumChannelRuntime: 3_600, minimumChannelItems: 2, marathonMinimumSeasons: 1_000)
    /// A comedy and a drama: Comedy airs half of what Everything airs.
    private let index = LibraryIndex(items: TestFactory.show("Sitcom", episodes: 20, genres: ["Comedy"]) + TestFactory.show("Saga", episodes: 20, genres: ["Drama"]))

    private func build(_ customization: LineupCustomization = LineupCustomization()) -> [Channel] {
        LineupBuilder(curated: [comedy, everything, horror], options: options).build(index: index, customization: customization)
    }

    @Test("Channels without enough content are dropped")
    func dropsThinChannels() {
        #expect(!build().map(\.id).contains(horror.id))
    }

    @Test("A channel airing the same titles as a catch-all channel is dropped; the catch-all stays")
    func deduplicates() {
        let comedyOnly = LibraryIndex(items: TestFactory.show("Sitcom", episodes: 20, genres: ["Comedy"]))
        let ids = LineupBuilder(curated: [comedy, everything, horror], options: options)
            .build(index: comedyOnly, customization: LineupCustomization()).map(\.id)
        #expect(ids == [everything.id])
    }

    @Test("Catch-all channels come first, and visible channels are numbered without gaps")
    func orderAndNumbers() {
        let lineup = build(LineupCustomization(hiddenChannelIDs: [everything.id]))
        #expect(lineup.map(\.id) == [comedy.id, everything.id])
        #expect(lineup.map(\.number) == [1, 2])
    }

    @Test("Hidden channels are kept but flagged")
    func hiddenFlag() throws {
        let channel = try #require(build(LineupCustomization(hiddenChannelIDs: [comedy.id])).first { $0.id == comedy.id })
        #expect(channel.isHidden)
    }

    @Test("A default order applies to every automatic channel; a channel's own choice wins")
    func defaultOrdering() throws {
        let everywhere = build(LineupCustomization(defaultOrdering: .marathon))
        #expect(try #require(everywhere.first { $0.id == comedy.id }).definition.ordering == .marathon)
        let overridden = build(LineupCustomization(orderingOverrides: [comedy.id: .syndication], defaultOrdering: .marathon))
        #expect(try #require(overridden.first { $0.id == comedy.id }).definition.ordering == .syndication)
    }

    @Test("Setting the order for all channels clears per-channel choices and updates custom channels")
    func orderingForAllChannels() {
        let custom = ChannelDefinition(id: "custom.1", number: 500, name: "Mine", rule: ChannelRule(), ordering: .shuffle, source: .custom)
        var customization = LineupCustomization(orderingOverrides: [comedy.id: .syndication], customChannels: [custom])
        customization.setOrderingForAllChannels(.blockShuffle)
        #expect(customization.orderingOverrides.isEmpty)
        #expect(customization.defaultOrdering == .blockShuffle)
        #expect(customization.customChannels.first?.ordering == .blockShuffle)
        customization.setOrderingForAllChannels(nil)
        #expect(customization.defaultOrdering == nil)
        #expect(customization.customChannels.first?.ordering == .blockShuffle)
    }

    @Test("Custom channels are included even when small")
    func customChannels() {
        let custom = ChannelDefinition(
            id: "custom.1",
            number: 500,
            name: "Mine",
            rule: ChannelRule(seriesIDs: ["server/sitcom"]),
            source: .custom
        )
        #expect(build(LineupCustomization(customChannels: [custom])).contains { $0.id == custom.id })
    }

    @Test("Library filters remove automatic 24/7 candidates but keep custom channels")
    func automaticLibraryFilter() {
        let library = MediaLibrary(serverID: TestFactory.serverID, key: "1", title: "TV Shows", kind: .shows)
        let snapshot = LibrarySnapshot(serverID: library.serverID, serverName: "Home", libraries: [library], items: index.items)
        let rule = ChannelRule(seriesIDs: ["server/saga"])
        let filtered = snapshot.applyingAutomaticChannelFilters([library.id: rule])
        let custom = ChannelDefinition(id: "custom.sitcom", number: 500, name: "Sitcom",
                                       rule: ChannelRule(seriesIDs: ["server/sitcom"]), source: .custom)
        var options = options
        options.marathonMinimumSeasons = 1
        let builder = LineupBuilder(curated: [everything], options: options)
        let customization = LineupCustomization(customChannels: [custom])
        let lineup = builder.build(index: LibraryIndex(snapshots: [snapshot]), customization: customization,
                                   automaticIndex: LibraryIndex(snapshots: [filtered]))
        #expect(Set(filtered.items.map(\.seriesID)) == ["server/saga"])
        #expect(lineup.filter { $0.definition.source == .series }.map(\.definition.name) == ["Saga 24/7"])
        #expect(lineup.contains { $0.id == custom.id && $0.number == 500 })

        let noMatches = snapshot.applyingAutomaticChannelFilters([library.id: ChannelRule(kinds: [.movie])])
        #expect(builder.build(index: index, customization: customization,
                              automaticIndex: LibraryIndex(snapshots: [noMatches])).map(\.id) == [custom.id])
    }

    @Test("An excluded source copy cannot displace an eligible copy before automatic generation")
    func filtersBeforeMergingCopies() {
        func snapshot(server: String) -> LibrarySnapshot {
            let library = MediaLibrary(serverID: server, key: "1", title: "Movies", kind: .movies)
            let item = MediaItem(serverID: server, itemKey: "film", libraryID: library.id, kind: .movie,
                                 title: "Same movie", year: 1988, duration: 5400, publicIDs: TitleIDs(imdb: 10))
            return LibrarySnapshot(serverID: server, serverName: server, libraries: [library], items: [item])
        }
        let preferred = snapshot(server: "home")
        let eligible = snapshot(server: "friend")
        let rule = ChannelRule(decades: [1990])
        let full = LibraryIndex(snapshots: [preferred, eligible])
        let filtered = preferred.applyingAutomaticChannelFilters(["home/1": rule])
        let automatic = LibraryIndex(snapshots: [filtered, eligible])
        #expect(full.items.map(\.serverID) == ["home"])
        #expect(automatic.items.map(\.serverID) == ["friend"])
    }

    @Test("Custom order reserves numbers for hidden and locally unavailable channels")
    func customChannelOrder() {
        let first = ChannelDefinition(id: "custom.first", number: 503, name: "First", rule: ChannelRule(), source: .custom)
        let missing = ChannelDefinition(id: "custom.missing", number: 506, name: "Missing",
                                        rule: ChannelRule(seriesIDs: ["missing"]), source: .custom)
        let last = ChannelDefinition(id: "custom.last", number: 510, name: "Last", rule: ChannelRule(), source: .custom)
        var customization = LineupCustomization(hiddenChannelIDs: [last.id], customChannels: [first, missing, last])
        let legacy = build(customization).filter { $0.definition.source == .custom }
        #expect(legacy.map(\.number) == [503, 510])

        customization.customChannelOrder = [last.id, missing.id, last.id, "custom.deleted"]
        let reordered = build(customization).filter { $0.definition.source == .custom }
        #expect(reordered.map(\.id) == [last.id, first.id])
        #expect(reordered.map(\.number) == [500, 502])
        #expect(reordered.map(\.isHidden) == [true, false])
        #expect(customization.customChannels.map(\.number) == [503, 506, 510])
    }

    @Test("Preview and Save agree, and moving back restores legacy gaps without a write")
    func previewCustomOrder() {
        let a = ChannelDefinition(id: "a", number: 503, name: "Drama", rule: ChannelRule(), source: .custom)
        let b = ChannelDefinition(id: "b", number: 510, name: "Comedy", rule: ChannelRule(), source: .custom)
        let lineup = LineupCustomization(customChannels: [b, a])
        var draft = CustomChannelOrderDraft()
        #expect(draft.change(in: lineup) == nil)
        #expect(draft.preview(in: lineup) == [a, b])
        let invalidMove = draft.move(from: a.id, to: "deleted", in: lineup)
        #expect(!invalidMove)
        let moved = draft.move(from: a.id, to: b.id, in: lineup)
        #expect(moved)
        let preview = draft.preview(in: lineup)
        #expect(preview.map(\.name) == ["Comedy", "Drama"])
        #expect(preview.map(\.number) == [500, 501])
        var saved = lineup
        saved.customChannelOrder = draft.change(in: lineup)
        let guide = build(saved).filter { $0.definition.source == .custom }
        #expect(guide.map(\.id) == preview.map(\.id))
        #expect(guide.map(\.number) == preview.map(\.number))
        let previousSigns = Dictionary(uniqueKeysWithValues: build(lineup).map { ($0.id, $0.definition.callSign) })
        #expect(guide.allSatisfy { previousSigns[$0.id] == $0.definition.callSign })
        #expect(draft.change(in: saved) == nil)
        let movedBack = draft.move(from: a.id, to: b.id, in: lineup)
        #expect(movedBack)
        #expect(draft.change(in: lineup) == nil)
        #expect(draft.preview(in: lineup) == [a, b])
    }

    @Test("An untouched draft follows incoming order and a deleted move cannot renumber the survivors")
    func draftTracksLineup() {
        let a = ChannelDefinition(id: "a", number: 504, name: "Drama", rule: ChannelRule(), source: .custom)
        let b = ChannelDefinition(id: "b", number: 512, name: "Comedy", rule: ChannelRule(), source: .custom)
        let c = ChannelDefinition(id: "c", number: 525, name: "News", rule: ChannelRule(), source: .custom)
        var lineup = LineupCustomization(customChannels: [a, b])
        var draft = CustomChannelOrderDraft()
        lineup.customChannelOrder = [b.id, a.id]
        #expect(draft.preview(in: lineup).map(\.id) == [b.id, a.id])
        #expect(draft.change(in: lineup) == nil)
        draft.move(from: b.id, to: a.id, in: lineup)
        lineup.customChannels.append(c)
        lineup.customChannels[0].name = "Western"
        #expect(draft.preview(in: lineup).map(\.name) == ["Western", "Comedy", "News"])
        lineup.customChannels.removeAll { $0.id == b.id }
        #expect(draft.change(in: lineup) == nil)
        #expect(draft.preview(in: lineup).map(\.id) == [a.id, c.id])
    }

    @Test("Call signs are made unique")
    func uniqueCallSigns() {
        var used: Set<String> = []
        #expect(CallSign.unique("ANIM", avoiding: &used) == "ANIM")
        #expect(CallSign.unique("ANIM", avoiding: &used) == "ANI2")
        #expect(CallSign.unique("ANIM", avoiding: &used) == "ANI3")
    }

    @Test("Call signs are derived from names")
    func callSignGeneration() {
        #expect(CallSign.make(from: "HBO") == "HBO")
        #expect(CallSign.make(from: "Comedy Central") == "CC")
        #expect(CallSign.make(from: "Showtime") == "SHOW")
    }
}

@Suite("ChannelCatalog")
struct ChannelCatalogTests {
    @Test("The bundled catalog loads with unique ids and numbers in the curated range")
    func catalogIsValid() throws {
        let catalog = try ChannelCatalog.curated()
        #expect(!catalog.isEmpty)
        #expect(Set(catalog.map(\.id)).count == catalog.count)
        #expect(Set(catalog.map(\.number)).count == catalog.count)
        #expect(catalog.allSatisfy { $0.number < ChannelNumbering.libraries.lowerBound })
        #expect(catalog.allSatisfy { [.curated, .decade].contains($0.source) })
    }

    /// The names table is edited by hand next to the JSON. A channel added or
    /// renamed in one but not the other would show a stale or missing name.
    @Test("Every curated channel's name is in the Channels string table, in English as in the catalog")
    func namesTableMatchesCatalog() throws {
        let resources = URL(filePath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Sources/RetroGuideKit/Resources")
        struct Entry: Decodable { let id: String; let name: String }
        let catalog = try JSONDecoder().decode([Entry].self, from: Data(contentsOf: resources.appending(path: "curated-channels.json")))
        let table = try JSONSerialization.jsonObject(with: Data(contentsOf: resources.appending(path: "\(ChannelCatalog.namesTable).xcstrings"))) as? [String: Any]
        let strings = table?["strings"] as? [String: [String: Any]] ?? [:]
        let english = strings.compactMapValues { entry in
            ((entry["localizations"] as? [String: Any])?["en"] as? [String: Any])
                .flatMap { $0["stringUnit"] as? [String: Any] }?["value"] as? String
        }
        let expected = Dictionary(uniqueKeysWithValues: catalog.map { ($0.id, $0.name) })
        let mismatches = Set(english.keys).union(expected.keys).sorted()
            .filter { english[$0] != expected[$0] }
            .map { "\($0): table \(english[$0] ?? "missing"), catalog \(expected[$0] ?? "missing")" }
        #expect(mismatches.isEmpty, "\(mismatches.joined(separator: "; "))")
    }
}
