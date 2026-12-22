import Foundation
import RetroGuideKit

/// User-facing settings. Small and Codable so it fits comfortably in UserDefaults
/// (tvOS offers no guaranteed persistent file storage beyond that).
struct UserPreferences: Codable, Equatable, Sendable {
    var themeID: ThemeID = .classicCable
    var scheduleGrid: ScheduleGrid = .continuous
    var commercials = CommercialBreakSettings()
    var showsScanlines = true
    var playerEngine: PlaybackEngineKind = .universal
    var displayMatching: DisplayMatching = .dynamicRange
    /// Where earlier versions kept the last channel; read once to carry it over
    /// (see ``PreferencesStore/lastChannelID``).
    var lastChannelID: String?

    init() {}

    /// Tolerant decoding: settings added in later versions fall back to defaults
    /// instead of discarding everything the user already chose.
    init(from decoder: Decoder) throws {
        let defaults = UserPreferences()
        let container = try decoder.container(keyedBy: CodingKeys.self)
        themeID = (try? container.decode(ThemeID.self, forKey: .themeID)) ?? defaults.themeID
        commercials = (try? container.decode(CommercialBreakSettings.self, forKey: .commercials)) ?? defaults.commercials
        scheduleGrid = (try? container.decode(ScheduleGrid.self, forKey: .scheduleGrid)) ?? defaults.scheduleGrid
        showsScanlines = (try? container.decode(Bool.self, forKey: .showsScanlines)) ?? defaults.showsScanlines
        playerEngine = (try? container.decode(PlaybackEngineKind.self, forKey: .playerEngine)) ?? defaults.playerEngine
        displayMatching = (try? container.decode(DisplayMatching.self, forKey: .displayMatching)) ?? defaults.displayMatching
        lastChannelID = try? container.decode(String.self, forKey: .lastChannelID)
    }
}

/// Typed, Codable access to `UserDefaults` for everything except secrets.
@MainActor
struct PreferencesStore {
    private enum Key {
        static let startupIncomplete = "startupIncomplete.v1"
        static let startupRetried = "startupRetried.v1"
        static let preferences = "preferences.v1"
        static let accounts = "accounts.v1"
        static let customization = "lineupCustomization.v1"
        static let languagePreferences = "languagePreferences.v1"
        static let trackRules = "trackRules.v1"
        static let plexClientIdentifier = "plexClientIdentifier"
        static let lastChannelID = "lastChannelID.v1"
        static let viewing = "viewing.v1"
        static let showSubtitleOffsets = "showSubtitleOffsets.v1"
        static let sharedLibraries = "sharedLibrarySelections.v1"
        static let libraryChannelFilters = "libraryChannelFilters.v1"
        static let sharedReminders = "sharedProgramReminders.v1"
        static let holidayPriceAnnounced = "holidayPriceAnnounced.2026"
        static let knownHolidayPrice = "knownHolidayPrice.2026"
    }

    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Set while channels load; still set at launch means the last load was cut short.
    var startupIncomplete: Bool {
        get { defaults.bool(forKey: Key.startupIncomplete) }
        nonmutating set {
            defaults.set(newValue, forKey: Key.startupIncomplete)
            // A load that finished (or was given up) forgets the retry.
            if !newValue { defaults.removeObject(forKey: Key.startupRetried) }
        }
    }

    /// The launch after a cut-short load already tried once more by itself.
    var startupRetried: Bool {
        get { defaults.bool(forKey: Key.startupRetried) }
        nonmutating set { defaults.set(newValue, forKey: Key.startupRetried) }
    }

    var preferences: UserPreferences {
        get { decode(UserPreferences.self, forKey: Key.preferences) ?? UserPreferences() }
        nonmutating set { encode(newValue, forKey: Key.preferences) }
    }

    /// The channel to come back to. Saved on its own, apart from
    /// ``preferences``, because it changes on every channel change.
    var lastChannelID: String? {
        get { defaults.string(forKey: Key.lastChannelID) ?? preferences.lastChannelID }
        nonmutating set { defaults.set(newValue, forKey: Key.lastChannelID) }
    }

    /// The guide has mentioned the holiday price on this device. Signing out keeps it: once is once.
    var holidayPriceAnnounced: Bool {
        get { defaults.bool(forKey: Key.holidayPriceAnnounced) }
        nonmutating set { defaults.set(newValue, forKey: Key.holidayPriceAnnounced) }
    }

    /// What Pro cost on this device before any App Store ended the holiday price.
    var knownHolidayPrice: String? {
        get { defaults.string(forKey: Key.knownHolidayPrice) }
        nonmutating set { defaults.set(newValue, forKey: Key.knownHolidayPrice) }
    }

    var viewing: ViewingPreferences {
        get { decode(ViewingPreferences.self, forKey: Key.viewing) ?? ViewingPreferences() }
        nonmutating set { encode(newValue, forKey: Key.viewing) }
    }

    /// Subtitle timing remembered per show.
    var showSubtitleOffsets: ShowSubtitleOffsets {
        get { decode(ShowSubtitleOffsets.self, forKey: Key.showSubtitleOffsets) ?? ShowSubtitleOffsets() }
        nonmutating set { encode(newValue, forKey: Key.showSubtitleOffsets) }
    }

    var accounts: [ServerAccount] {
        get { decode([ServerAccount].self, forKey: Key.accounts) ?? [] }
        nonmutating set { encode(newValue, forKey: Key.accounts) }
    }

    var sharedLibraries: [String: Set<String>] {
        get { decode([String: Set<String>].self, forKey: Key.sharedLibraries) ?? [:] }
        nonmutating set { encode(newValue, forKey: Key.sharedLibraries) }
    }

    var libraryChannelFilters: [String: ChannelRule] {
        get { decode([String: ChannelRule].self, forKey: Key.libraryChannelFilters) ?? [:] }
        nonmutating set { encode(newValue, forKey: Key.libraryChannelFilters) }
    }

    var sharedReminders: [ProgramReminder]? {
        get { decode([ProgramReminder].self, forKey: Key.sharedReminders) }
        nonmutating set { encode(newValue, forKey: Key.sharedReminders) }
    }

    /// The account's language settings as last fetched, so tracks are right
    /// from the first channel after launch.
    var languagePreferences: LanguagePreferences? {
        get { decode(LanguagePreferences.self, forKey: Key.languagePreferences) }
        nonmutating set {
            if let newValue {
                encode(newValue, forKey: Key.languagePreferences)
            } else {
                defaults.removeObject(forKey: Key.languagePreferences)
            }
        }
    }

    /// The viewer's audio and subtitle choices, included when iCloud Sync is on.
    var trackRules: TrackRules {
        get { decode(TrackRules.self, forKey: Key.trackRules) ?? TrackRules() }
        nonmutating set { encode(newValue, forKey: Key.trackRules) }
    }

    var customization: LineupCustomization {
        get { decode(LineupCustomization.self, forKey: Key.customization) ?? LineupCustomization() }
        nonmutating set { encode(newValue, forKey: Key.customization) }
    }

    /// A stable per-install identifier so Plex lists this Apple TV as one device.
    var plexClientIdentifier: String {
        if let existing = defaults.string(forKey: Key.plexClientIdentifier) {
            return existing
        }
        let created = UUID().uuidString.lowercased()
        defaults.set(created, forKey: Key.plexClientIdentifier)
        return created
    }

    func resetAll() {
        [Key.startupIncomplete, Key.startupRetried, Key.preferences, Key.accounts, Key.customization, Key.languagePreferences, Key.trackRules, Key.viewing, Key.lastChannelID, Key.showSubtitleOffsets, Key.sharedLibraries, Key.libraryChannelFilters, Key.sharedReminders].forEach(defaults.removeObject(forKey:))
    }

    /// Refuse a cloud import before writing any field if it would exceed the
    /// tvOS defaults warning threshold. Existing device settings stay intact.
    func validateSyncImport(preferences: UserPreferences, viewing: ViewingPreferences,
                            customization: LineupCustomization, rules: TrackRules,
                            offsets: ShowSubtitleOffsets, libraries: [String: Set<String>],
                            libraryChannelFilters: [String: ChannelRule], reminders: [ProgramReminder]) throws {
        #if os(tvOS)
        enum Limit { static let defaultsBytes = 512 * 1_024 }
        let encoder = JSONEncoder()
        var proposed = defaults.dictionaryRepresentation()
        proposed[Key.preferences] = try encoder.encode(preferences)
        proposed[Key.viewing] = try encoder.encode(viewing)
        proposed[Key.customization] = try encoder.encode(customization)
        proposed[Key.trackRules] = try encoder.encode(rules)
        proposed[Key.showSubtitleOffsets] = try encoder.encode(offsets)
        proposed[Key.sharedLibraries] = try encoder.encode(libraries)
        proposed[Key.libraryChannelFilters] = try encoder.encode(libraryChannelFilters)
        proposed[Key.sharedReminders] = try encoder.encode(reminders)
        let data = try PropertyListSerialization.data(fromPropertyList: proposed, format: .binary, options: 0)
        guard data.count < Limit.defaultsBytes else { throw SettingsReplica.Failure.deviceStorageLimit }
        #endif
    }

    private func decode<T: Decodable>(_ type: T.Type, forKey key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private func encode<T: Encodable>(_ value: T, forKey key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: key)
    }
}
