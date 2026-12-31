# RetroGuide.TV 1.12.0 data and recovery

[Changes in 1.12.1](Release-history.md#playback-and-navigation-revisions) cover playback visibility, network restarts, audio selection and channel navigation. This guide describes the 1.12.0 baseline.

Core paths are relative to `Packages/RetroGuideKit/Sources/RetroGuideKit/`. App service paths are relative to `App/Services/`.

## Storage and ownership

| Data | Location and format | Lifecycle |
|---|---|---|
| Account and preferences | UserDefaults with independently decoded fields. Persistence/PreferencesStore.swift 7-68, 85-168, 194-202 | Per-account server selections, last channel, reminders and interrupted-start flags. Reset retains installation identity. |
| Protected values | Keychain. Persistence/KeychainStore.swift 12-64, ParentalControls/ParentalControls.swift 9-48, Purchases/PurchaseAttribution.swift 28-50 | Credentials, local restriction record and separate measurement identity. An unavailable entry differs from a missing entry. |
| Library | Purgeable per-server binary property list. Persistence/LibrarySnapshotStore.swift 12-46, Models/LibrarySnapshot.swift 5-43 | Format 11. A missing or incompatible snapshot requires indexing. Atomic replacement covers a single save. |
| Artwork | ImageIO thumbnails and decoded memory cache. Images/ImagePipeline.swift 15-142 | 96 MiB cost limit. Matching URL and size requests share work until the last waiter cancels. |
| Cloud state | Sync/CloudSettingsStorage.swift 3-41, CloudSettingsState.swift 9-96 | Local journal up to 64 MiB in Caches on tvOS and Application Support elsewhere. One unreadable journal can be preserved. |
| Measurement | Application Support, Attribution/purchases.json and Attribution/usage.json. Purchases/AttributionDelivery.swift 24-37 | Bounded queues independent of StoreKit ownership. See [service](Services/Attribution/README.md). |
| Home Screen | App-group JSON and artwork. Shared/WhatsOnSnapshot.swift 7-130, Shared/WidgetPalette.swift 5-30 | Snapshot replacement and artwork retention are independent of full catalog storage. |

## Settings replication

`Sync/SharedSettings.swift` in the core package encodes appearance, grid, commercials, lineup changes, favorites, selection by account, filters, track preferences, subtitle offsets and reminders. Dynamic keys use a group prefix and Base64-encoded ID. Removals include a channel/title pair. Ordering retains legacy and extended fields for compatibility. A parental policy is offered for local review with its enabled flag cleared. The PIN, server addresses, tokens, media, active sessions and entitlements are excluded.

`Sync/SettingsReplica.swift` 3-109 stores schema 1 records with key, counter, device identity and optional value. Higher counters win; equal counters break ties by higher (lexicographically greater) `device` UUID string (`lhs.device < rhs.device` at `:28-30`). A deletion leaves a tombstone. Identical replay at the same revision is accepted (`local.revision != incoming.revision || local == incoming` at `:81`), while a conflicting payload at the same revision throws `Failure.invalidRecord`. `acknowledge(_ sent)` clears `pending` **only** when `records[sent.key] == sent` (`:91-93`), so a delayed upload acknowledgement cannot clear a newer pending edit. Capacity limits include 12,000 records, 4 KiB per key, 192 KiB per value and 8 MiB across keys and values. Tombstones count toward the record limit. The tvOS import requires strictly less than 512 KiB in `Persistence/PreferencesStore.swift` 171-191.

`App/Services/Sync/CloudSettingsSync.swift` 10-180 and 190-264 checks account identity against `cloudSettings.account.v1` persisted in `UserDefaults` (surviving tvOS cache purges so a different iCloud account cannot cross-publish settings), fetches and merges before choosing the source, and applies a 3-case initial-join policy: empty iCloud chooses local settings, no saved local server accounts (`AppModel+SettingsSync.swift:10-12`) chooses iCloud settings, and both populated sets `needsInitialChoice = true` to prompt the user. Application via `applyLatest()` can defer until authorization, startup, refresh, or phase allows it (`:215-255`). `App/Services/Ads/AdsController.swift:8-10, 76-95` advances iOS interstitial pacing using active watching duration (`recordWatching(_:)`, not elapsed wall-clock time) toward 90 minutes, and resets the counter only inside `onImpression` (`pacing.interstitialShown()`) when an ad actually records an impression.

## Restrictions and reminders

The local parental record in Keychain (`kSecAttrAccessibleAfterFirstUnlock` at `KeychainStore.swift:49`) contains policy, a per-record UUID salt with salted SHA-256 PIN verifier (`ParentalControls.swift:120`), attempt count, and retry deadline (`:57-68`). Five unsuccessful entries trigger a one-minute delay. Settings tests `needsAuthorization = (policy.isEnabled && !isAuthorized) || isUnavailable` (`:33-47`); a `UserDefaults` marker (`parentalControlsConfigured.v1`) acts as the initialization fallback when Keychain cannot decode the record, keeping `isUnavailable = true` (settings locked, restrictions on, no marker-removal bypass). With the marker set and the record unreadable, initialization enables the policy and sets `allLibraries = false`. Authorization returns false until the protected record can be read again (`ParentalControls.swift:43–55`). `SettingsView.swift:23` inserts the gate. `ParentalPINView.swift:46` checks whether authorization is required. `ParentalControls/ParentalControls.swift` 9-122 and core `ParentalControls/ParentalPIN.swift` 3-11 define these transitions.

The effective catalog is filtered before merging. `ParentalControls/ParentalTitleIdentity.swift` 11-62 distinguishes ambiguous approvals from blocks. `ParentalControls/ParentalPolicy.swift` 79-137 can expand a collection into show identities during batch filtering. A single-item explanation can differ from sibling episode eligibility. Commercial selections also pass through parental policy.

`Models/ProgramReminder.swift` 11-23 identifies an airing by channel and whole-second start. `Playback/ProgramReminders.swift` 35-73 and 100-176 rechecks authorization, expiry, changed airings and availability. A mirrored reminder can exist without local notification permission.

## Widget and Top Shelf

`Widgets/WhatsOnWidgetWriter.swift` 14-72 and 76-170 takes `channels.prefix(8)` **first** (`:48`) and then filters out channels with empty 12-hour schedules (`:50`, no backfill from channels beyond the first 8), publishing up to 64 programs per channel. The timeline JSON appears before artwork (`artwork: [:]`), followed by current-program artwork and then upcoming artwork. Clearing on sign-out advances `generation`; `Widgets/SnapshotFileWriter.swift` 12-35 rejects writes with `generation < latestGeneration` (equal generation still permitted) so cancelled downloads cannot restore cleared snapshots. Normal publication retains `previous.union(current)` artwork and prunes files outside that union (`WhatsOnSnapshot.swift:85-86`).

`Shared/WidgetTimeline.swift` 5-45 combines program transitions with a three-minute rotation (`turn = snapshot.pinned == true ? 0 : ...` at `:14`, so pinning stops rotation and locks `turn = 0`). `AppIconWidget` is small-only with a single entry and `.never` policy (`AppIconWidget.swift:16,24`). `HomeScreenTheme.swift:18-19` saves the iOS palette and reloads timelines directly. `Shared/WhatsOnSnapshot.swift` 132-143 encodes the channel ID as a query value in `retroguide://channel?id=…`; `AppModel.open` (`AppModel.swift:466-470`) tunes the channel directly, bypassing `GuideModel`.

**Widget eligibility.** `WhatsOnWidgetWriter.swift:44–54` takes only the first eight channels before dropping empty schedules. A ninth channel never fills a vacancy. A channel with a future program in the window can survive this step even when it has nothing airing now. Current-program selection is a later operation. If all eight schedules are empty, the writer clears the snapshot.

## Recovery

| Condition | Recovery evidence |
|---|---|
| Interrupted onboarding | Earlier successful accounts can persist after a later save failure. The server list establishes which selections remain before retry. App/Composition/AppModel.swift 557-575. |
| Indexing without progress | Device unlock, credential availability, reachability and a usable snapshot are separate checks. A missing client with no cache can leave the first load waiting. ServerRegistry.swift 24-43 and ServerLibrary.swift 289-370 in App/Composition. |
| Connection change after sign-out | A manual refresh or relaunch distinguishes a stale monitor from a failed endpoint. Network/NetworkChangeMonitor.swift 9-39 keeps a cancelled monitor after stopping. |
| Jellyfin behind a path prefix | The full stored path matters. The home and local away edit fields may prefill only host and port. Compare the entire URL before saving a change. App/Features/Settings/Servers/JellyfinConnectionView.swift 79-82 and 176-179. |
| Protected storage unavailable | Reopening after device unlock preserves the existing policy. No recovery by removal of the protection marker is defined. |
| Missing favorite or widget choice | Check entitlement, available servers, former channel IDs and selection count. Missing IDs can occupy the selection limit. App/Features/Settings/WidgetSettingsView.swift 33-63. |
| Cloud import stalled | Distinguish account change, record validation, capacity and deferred local application. The retained local backup and unreadable journal should remain available until effective selections are confirmed. |
| Pro missing | StoreKit purchase restore and verified current entitlement determine access. The measurement database has no restore operation. Purchases/ProStore.swift 118-182. |
