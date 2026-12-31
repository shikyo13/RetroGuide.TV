# RetroGuide.TV security policy

## Private reporting

The repository Security tab provides **Report a vulnerability** for private reports. A report includes the affected revision, platform, reproducible behavior and potential impact. Acknowledgement and prioritization follow the existing severity policy. Public issues and attachments must exclude account details, signed transactions, access data, server addresses, private library metadata and unredacted logs.

## Data boundaries

| Component | Data and permission | Source |
|---|---|---|
| Plex and Jellyfin | Library metadata and media traffic. Plex sign-in and account discovery, Jellyfin local discovery, optional track saves or playback reports. | Core MediaServers/Plex/PlexAccountService.swift 90-227, Jellyfin/JellyfinPlaybackReporting.swift 8-56 |
| Device | Keychain credentials and local parental record. Purgeable library metadata, artwork and preferences remain on device. | App/Services/Persistence/KeychainStore.swift 12-64, LibrarySnapshotStore.swift 12-46 |
| CloudKit | Private database for selected settings and reminder data. Parental restrictions require local review. No PIN or media payload in the shared settings model. | Core Sync/SharedSettings.swift 3-54, App/Services/Sync/CloudSettingsSync.swift 190-270 |
| Home Screen | Shared schedule, titles, artwork and channel links through the app group | Shared/WhatsOnSnapshot.swift 7-143 and project.yml 69-80 |
| Notifications | Local program reminders and cloud settings updates | App/Services/Playback/ProgramReminders.swift 35-73, 140-176 and project.yml 94-100 |
| StoreKit and measurement | Verified entitlement, optional installation identity, signed transactions, storefront, purchase, diagnostic and coarse usage facts | App/Services/Purchases/ProStore.swift 118-182 and AttributionDelivery.swift 97-209 |
| Mobile ads | Google consent status, non-personalized ad requests, measurement and related processing in the free mobile app | App/Services/Ads/AdConsent.swift 13-35, AdRequestFactory.swift 7-17 and AdsController.swift 31-119 |

## Transport and logs

Plex uses trusted HTTPS. Jellyfin can use an explicitly approved local or VPN HTTP origin. Discovery alone does not authorize that connection. The transport checks and system policy are separate in core Networking/SecureTransport.swift 11-98 and project.yml 96-112. Apple Player uses a device-local HTTP relay whose references expire with the active stream. Upstream media and artwork URLs may contain access information and must stay out of shared diagnostics.

The measurement URL requires HTTPS and excludes embedded credentials, query and fragment. `Config/Base.xcconfig` supplies a default. Missing or invalid configuration disables measurement. The app's Keychain identity is separate from media credentials. The private dashboard reads a reporting copy. It has no application login. Network-enabled variants expose reports to devices admitted by address and host checks. [Service operations](Services/Attribution/README.md) specifies environment separation, storage and backup handling.

## Release verification

The privacy manifest in App/Resources/PrivacyInfo.xcprivacy declares no tracking and identifies purchase history, product interaction, user ID, advertising data, coarse location and diagnostics with required-reason API entries. This declaration describes the manifest. Actual processing, SDK versions, App Store disclosures and the published privacy policy require reconciliation for each release. Debug launch overrides, screenshots, MetricKit summaries, signed purchase data and XCTest attachments require controlled test data and private storage.
