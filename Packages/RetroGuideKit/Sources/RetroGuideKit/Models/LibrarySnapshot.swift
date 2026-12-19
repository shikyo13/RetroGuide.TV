import Foundation

/// Everything RetroGuide knows about one server's selected libraries at a point in time.
/// Snapshots are cached to disk so the guide appears instantly on launch.
public struct LibrarySnapshot: Codable, Sendable {
    /// Bump when the cached format changes so stale caches are discarded.
    public static let formatVersion = 11

    public let formatVersion: Int
    public let serverID: String
    /// Display name of the server, used to tell same-named libraries apart.
    public let serverName: String
    public let libraries: [MediaLibrary]
    public let items: [MediaItem]
    public let refreshedAt: Date

    public init(serverID: String, serverName: String, libraries: [MediaLibrary], items: [MediaItem], refreshedAt: Date = .now) {
        self.formatVersion = Self.formatVersion
        self.serverID = serverID
        self.serverName = serverName
        self.libraries = libraries
        self.items = items
        self.refreshedAt = refreshedAt
    }

    /// Match rules within their source library before copies are merged across servers.
    public func applyingAutomaticChannelFilters(_ rules: [String: ChannelRule]) -> Self {
        let filteredLibraries = libraries.filter { rules[$0.id]?.isUnconstrained == false }
        guard !filteredLibraries.isEmpty else { return self }
        let libraryIDs = Set(filteredLibraries.map(\.id))
        let itemsByLibrary = Dictionary(grouping: items.filter { libraryIDs.contains($0.libraryID) }, by: \.libraryID)
        var eligible = items.filter { !libraryIDs.contains($0.libraryID) }
        for library in filteredLibraries {
            guard let rule = rules[library.id], let items = itemsByLibrary[library.id] else { continue }
            let index = LibraryIndex(items: items, libraries: [library])
            eligible += rule.matchingItems(in: index, includingSmallCollections: true)
        }
        return Self(serverID: serverID, serverName: serverName, libraries: libraries, items: eligible, refreshedAt: refreshedAt)
    }

    public var isCurrentFormat: Bool {
        formatVersion == Self.formatVersion
    }
}
