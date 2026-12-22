import Foundation
import RetroGuideKit

extension AppModel {
    static func libraryFilterKey(_ libraryID: String, account: ServerAccount) -> String {
        SettingsValues.key(sharedServerKey(account), libraryID)
    }

    func libraryChannelFilter(libraryID: String, account: ServerAccount) -> ChannelRule {
        libraryChannelFilters[Self.libraryFilterKey(libraryID, account: account)] ?? ChannelRule()
    }

    func libraryFilterFacets(for library: MediaLibrary, account: ServerAccount) async throws -> LibraryFacets {
        guard !parentalControls.needsAuthorization else { throw CancellationError() }
        let snapshot = try await servers.snapshot(for: library, account: account)
        try Task.checkCancellation()
        let scoped = parentalControls.policy.filtering([snapshot])
        let task = Task.detached(priority: .userInitiated) {
            LibraryIndex(items: scoped.flatMap(\.items), libraries: scoped.flatMap(\.libraries)).facets
        }
        return await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
    }

    /// Commit only the library being edited. The selection in an open picker
    /// may already have changed on another device.
    func setLibraryChannelFilter(_ rule: ChannelRule, libraryID: String, account: ServerAccount) {
        guard !parentalControls.needsAuthorization, currentAccount(account) != nil else { return }
        let key = Self.libraryFilterKey(libraryID, account: account)
        let stored = rule.isUnconstrained ? nil : rule
        guard libraryChannelFilters[key] != stored else { return }
        libraryChannelFilters[key] = stored
        store.libraryChannelFilters = libraryChannelFilters
        recordSettingsChange()
        guard !isManagingStartup else { return }
        filterRebuild?.cancel()
        filterRebuild = Task { [weak self] in
            do { try await Task.sleep(for: FilterTiming.editDelay) } catch { return }
            await self?.rebuildIndexAndLineup()
        }
    }

    private enum FilterTiming {
        static let editDelay: Duration = .milliseconds(300)
    }

    func currentAccount(_ account: ServerAccount) -> ServerAccount? {
        servers.accounts.first { Self.sharedServerKey($0) == Self.sharedServerKey(account) }
    }

    func updateLibrarySelection(account: ServerAccount, selected: Set<String>, available: Set<String>,
                                opened: Set<String>) -> LibrarySelectionUpdate {
        guard !parentalControls.needsAuthorization, let current = currentAccount(account),
              !selected.isEmpty else { return .unchanged }
        let update = LibrarySelectionUpdate.resolve(opened: opened, selected: selected, available: available,
                                                    current: current.selectedLibraryIDs)
        if case let .save(ids) = update {
            servers.setSelectedLibraries(ids, serverID: current.id)
            store.sharedLibraries[Self.sharedServerKey(current)] = ids
            recordSettingsChange()
        }
        // Saving the same libraries still loads them again, for what's new on the server.
        if update != .conflict, !isManagingStartup {
            Task { [weak self] in await self?.refreshLibrary() }
        }
        return update
    }
}
