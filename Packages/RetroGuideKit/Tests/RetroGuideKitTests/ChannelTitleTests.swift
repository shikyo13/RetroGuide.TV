import Foundation
import Testing
@testable import RetroGuideKit

@Suite("Channel titles")
struct ChannelTitleTests {
    private let library = MediaLibrary(serverID: "server", key: "1", title: "TV", kind: .shows)
    private let first = "server/orbit patrol"
    private let second = "server/orbit rescue"

    @Test func searchAndRestore() {
        let a = TestFactory.show("Orbit Patrol", episodes: 4)
        let b = TestFactory.show("Orbit Rescue", episodes: 3)
        let film = TestFactory.movie("film", year: 1987)
        let catalog = LibraryIndex(items: a + b + [film])
        let rows = ChannelTitle.rows(items: a + [film], removed: [second, "offline"], catalog: catalog)
        #expect(rows.count == 4)
        #expect(rows.filter { $0.matches("ORBIT") }.map(\.id) == [first, second])
        #expect(rows.first { $0.id == "offline" }?.name == nil)
        #expect(rows.first { $0.id == film.id }?.year == 1987)
    }

    @Test func filterDoesNotSaveAnOldSelection() {
        let both: Set<String> = ["movies", "shows"]
        #expect(LibrarySelectionUpdate.resolve(opened: [], selected: both, available: both, current: []) == .unchanged)
        #expect(LibrarySelectionUpdate.resolve(opened: both, selected: both, available: both, current: ["shows"]) == .unchanged)
        #expect(LibrarySelectionUpdate.resolve(opened: both, selected: ["movies"], available: both, current: ["shows"]) == .conflict)
        #expect(LibrarySelectionUpdate.resolve(opened: [], selected: ["movies"], available: both, current: []) == .save(["movies"]))
    }

    @Test func decadeOptionsReflectTheSeries() {
        let episodes = [1998, 1999, 2001].enumerated().map {
            TestFactory.episode("ep\($0.offset)", show: "Orbit Patrol", number: $0.offset + 1, year: $0.element)
        }
        let snapshot = LibrarySnapshot(serverID: "server", serverName: "Test", libraries: [library], items: episodes)
        let options = LibraryIndex(items: episodes, libraries: [library]).facets.decades
        #expect(options.map(\.id) == ["1990"])
        #expect(options.first?.itemCount == episodes.count)
        #expect(snapshot.applyingAutomaticChannelFilters([library.id: ChannelRule(decades: [1990])]).items.count == episodes.count)
    }

    @Test func joinedAndSplitDecades() {
        func definition(_ id: String) -> ChannelDefinition {
            ChannelDefinition(id: id, number: 1, name: id, callSign: "TV", rule: ChannelRule(), source: .decade)
        }
        let joined = definition("tv.80+tv.90")
        let split = definition("tv.90")
        var changes = LineupCustomization(removedTitles: [joined.id: [first], split.id: [second], "sci-fi": [first]])
        #expect(changes.removals(for: split) == [first, second])
        #expect(changes.removals(for: joined) == [first, second])
        #expect(changes.removals(for: definition("tv.00")).isEmpty)
        changes.restore(first, on: split)
        changes.restore(second, on: joined)
        #expect(changes.removedTitles == ["sci-fi": [first]])
    }

    @Test func independentEditsAndClearsSurviveStaleDelivery() throws {
        let shows = SettingsValues.key("plex:server:", library.id)
        let movies = SettingsValues.key("plex:server:", "server/2")
        var setup = SharedSettings()
        setup.libraryChannelFilters[shows] = ChannelRule(seriesIDs: [first])
        setup.lineup.removedTitles["sci-fi"] = ["restored"]
        var seed = SettingsReplica(), phone = SettingsReplica(), tv = SettingsReplica()
        let initial = try setup.encoded()
        try seed.capture(initial, comparedTo: SettingsValues())
        for record in seed.records.values {
            try phone.merge(record)
            try tv.merge(record)
        }
        var a = setup, b = setup
        a.libraryChannelFilters[shows] = nil
        a.lineup.removedTitles["sci-fi"] = [first]
        b.libraryChannelFilters[movies] = ChannelRule(decades: [1980])
        b.lineup.removedTitles["sci-fi", default: []].insert(second)
        try phone.capture(a.encoded(), comparedTo: initial)
        try tv.capture(b.encoded(), comparedTo: initial)
        let records = Array(phone.records.values) + Array(tv.records.values)
        for delivery in [records, Array(records.reversed())] {
            var device = SettingsReplica()
            for record in delivery + delivery + Array(seed.records.values) { try device.merge(record) }
            let saved = try JSONEncoder().encode(device)
            let reopened = try JSONDecoder().decode(SettingsReplica.self, from: saved)
            let merged = try SharedSettings(values: reopened.values)
            #expect(merged.libraryChannelFilters == [movies: ChannelRule(decades: [1980])])
            #expect(merged.lineup.removedTitles == ["sci-fi": [first, second]])
        }
    }
}
