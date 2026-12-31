# RetroGuide.TV 1.12.0 -- Getting Started

[Changes in 1.12.1](Release-history.md#playback-and-navigation-revisions) cover playback visibility, network restarts, audio selection and channel navigation. This guide describes the 1.12.0 baseline.

Baseline: commit `3fe8a7ca` (`PRODUCT_BUNDLE_IDENTIFIER = com.adamhunt.retroguide` in `project.yml:121`, `MARKETING_VERSION = 1.12.0`, `CURRENT_PROJECT_VERSION = 20261222.1`, Swift 6.0 targeting `tvOS 17.0` and `iOS 17.0`, plus Python 3.13 `Services/Attribution/`).

## App Transport Security (`project.yml:102–109`)

- `NSAllowsArbitraryLoads` and `NSAllowsArbitraryLoadsForMedia` are false. The local and domain-specific exceptions below still apply.
- `NSAllowsLocalNetworking: true` (allows LAN discovery and local/home media servers).
- `NSExceptionDomains` -> `ts.net` with `NSIncludesSubdomains: true` and `NSExceptionAllowsInsecureHTTPLoads: true` (allows plain-HTTP Jellyfin over Tailscale `ts.net subdomains` after explicit user opt-in).

## 5-Minute Tour

1. **Start with the visual guide**: Open [Docs/Architecture.drawio](Architecture.drawio) on tab `00 Start Here` for a 6-step overview and clickable 9-tab directory (`01 System & Package Architecture` through `09 Build, Tools, CI & Tests`) in the dark-mode CRT Broadcast Midnight theme.
2. **Understand the four runtime units (`01 System Architecture`)**:
   - **`App/` (230 Swift files)**: Universal tvOS + iOS SwiftUI app (`@main RetroGuideApp` + `@MainActor AppModel`), dual playback engines (`MPVPlaybackEngine` + `AVPlaybackEngine`/`LoopbackPlaybackRelay`), single 16:9 `LiveVideoStack`, tvOS Siri Remote & iOS Touch Program Guide, 12 themes, StoreKit 2 `ProStore`, iOS-only UMP/AdMob, Keychain parental PIN, and CloudKit sync.
   - **`Packages/RetroGuideKit/` (139 source + 60 test/helper Swift files)**: Pure-Apple Swift 6 SPM library (zero external dependencies) owning Plex/Jellyfin clients, `SecureTransport` / `PlainHTTPOrigins`, `ParentalPolicy`, `CrossServerMerge`, `LibraryIndex` + `RGTC` `TitleClassification`, `LineupBuilder`, `NominalTimeline`, `CompositeOrder`, `SimulcastCoordinator`, `CommercialBreakPlan`, and `SettingsReplica` LWW CRDT.
   - **`Widgets/` (5) + `TopShelf/` (2) + `Shared/` (3)**: App Group (`group.com.adamhunt.retroguide`) extensions rendering iOS `WhatsOnWidget` (`Small`/`Medium`/`Large`, 3-minute rotation, `FlipChannelIntent`), `AppIconWidget`, and tvOS Top Shelf (up to 8 `.hdtv` cards rendered via explicit `CGContext`).
   - **`Services/Attribution/` (24 files)**: Hardened Python 3.13 FastAPI + 6-table WAL SQLite service for Apple JWS signed transaction/app-transaction verification, Apple AdServices attribution, App Store Server Notifications V2, Apple Ads API sync, milliunit `Decimal` revenue CLI, and a private read-only CSP analytics dashboard.
3. **Trace tuning a channel (`02` -> `03` -> `04`)**:
   - Servers pair via Plex PIN/QR (`PlexAccountService.swift`) or Jellyfin UDP `7359` / `/24` HTTPS scan (`JellyfinDiscovery.swift`), verifying server machine ID tokenlessly (`/identity` or `/System/Info/Public`) before trusting any address.
   - Raw `LibrarySnapshot`s pass through `ParentalPolicy` **before** `CrossServerMerge`, index into `LibraryIndex` + `TitleClassification`, select up to `120` ordinary auto channels (`LineupSelection`) plus up to `40` separately limited marathons (numbered from `1`), then append custom channels (`500..999`), and schedule via `NominalTimeline` + 28-day `SimulcastCoordinator`.
   - `Tuner` debounces rapid channel flips (`450ms`), requests a fresh server-positioned stream if pre-play lag is `>= 1s` before `engine.play` (`Tuner.swift:710-753`), plays via `libmpv` (`MPVKit`) or `AVPlayer` + `LoopbackPlaybackRelay`, and isolates faults with `30s` tuning watchdog, `20s` live stall timeout, quick retries `[1s, 2s, 4s]` while tuning, `15s` retry after `noSignal`, and up to `3` cut-off rejoins.

## Build, Generate & Test Commands

```bash
# Run core Swift 6 library tests (352 test functions: 345 @Test + 7 XCTest)
swift test --package-path Packages/RetroGuideKit

# Build tvOS and iOS Simulator targets (as in .github/workflows/ci.yml)
xcodebuild -scheme RetroGuide -destination 'generic/platform=tvOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -scheme RetroGuide -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build

# Offline / network tools (macOS 14; fetch & CA update require network; build runs offline)
(cd Tools/TitleClassifier && swift run -c release title-classifier fetch)
(cd Tools/TitleClassifier && swift run -c release title-classifier build)
./Tools/CABundle/update-ca-bundle.sh

# Attribution service tests at 3fe8a7ca, 27 declarations and 31 pytest inputs
(cd Services/Attribution && python -m pip install -r requirements-dev.txt && python -m pytest tests)
```

## Key On-Disk & Cloud Stores

| Store | Owner | Purpose |
|---|---|---|
| Keychain (`com.adamhunt.retroguide.tokens`, `.attribution`) | `App/Services/Persistence/KeychainStore.swift:5-66` | Server tokens, Plex account token, 4-digit parental PIN record, 256-bit attribution secret |
| `UserDefaults.standard` | `App/Services/Persistence/PreferencesStore.swift:36-203` | Local preferences, accounts, track rules, subtitle offsets (`512 KiB` tvOS sync import guard) |
| `Library/Caches/RetroGuide/library-*.plist` | `App/Services/Persistence/LibrarySnapshotStore.swift:9-48` | Binary plist server library caches (`formatVersion = 11`) |
| iCloud Private DB `ViewerSettings` + `SettingsSync/journal.json` | `App/Services/Sync/CloudSettingsSync.swift`, `SettingsReplica.swift` | `CKRecord.encryptedValues` LWW CRDT (`192 KiB`/record, `8 MiB` total, `64 MiB` journal; never syncs tokens/PINs/lock) |
| App Group `group.com.adamhunt.retroguide` (`Library/Caches/WhatsOn` on tvOS) | `Shared/WhatsOnSnapshot.swift:45-145` | `whats-on.json`, `whats-on-artwork/`, `top-shelf-artwork/` (2-snapshot prune), `whatsOnOffset`, `whatsOnPalette` |
| Attribution SQLite WAL (`6` tables) | `Services/Attribution/attribution/database.py:10-42` | `installations`, `purchases`, `notifications`, `reports`, `usage_events`, `installation_context` (`0o600` on DB) |

## Where to Read Next

- [../index.md](Contents.md): Full document map, diagram-kind rationale, and links to all guides.
- [Change-guide.md](Change-guide.md): "Where to change what", architectural rationales, known implementation constraints with exact `path:line` citations, and test coverage by target.
- [ARCHITECTURE.md](ARCHITECTURE.md), [Playback.md](Playback.md), [Settings.md](Settings.md), [Development.md](Development.md), [Release-history.md](Release-history.md), [../Services/Attribution/README.md](Services/Attribution/README.md): Deep-dive subsystem references.
