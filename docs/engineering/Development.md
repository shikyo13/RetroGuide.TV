# RetroGuide.TV 1.12.0 development and release

[Changes in 1.12.1](Release-history.md#playback-and-navigation-revisions) cover playback visibility, network restarts, audio selection and channel navigation. This guide describes the 1.12.0 baseline.

## Build configuration

A macOS checkout requires Xcode 26 or later. Swift 6 strict concurrency applies throughout the app. RetroGuideKit targets macOS 14, tvOS 17 and iOS 17. The app and its extensions require supported Apple destinations. XcodeGen regenerates the checked-in project from `project.yml`. The source specification defines destinations and dependencies at 5-68, capabilities and Info.plist fields at 69-118, build variants at 119-150 and extension and test targets at 151-252.

| Input | Purpose |
|---|---|
| Config/Base.xcconfig | Common Debug and Release settings, ad include, measurement endpoint and optional local overrides. A default HTTPS endpoint exists. |
| Config/Local.xcconfig.example | Template for ignored Config/Local.xcconfig. Device signing requires an appropriate development team. |
| Config/Ads.xcconfig | Separate demo and release ad unit settings. Debug uses demo ads. |
| RETROGUIDE_ICLOUD_ENVIRONMENT | Development for Debug and Production for Release. Entitlements include CloudKit, push, legacy key-value migration and an app group shared with the platform extension. |
| ATTRIBUTION_ENDPOINT | Resolved as RetroGuideAttributionURL. A blank or invalid endpoint disables collection. Debug ad configuration alone does not disable first-party measurement. |

The checked-in RetroGuide scheme builds the app, Top Shelf on tvOS and Widgets on iOS. The RetroGuideUITests scheme is a separate iOS UI test bundle. The simulator build commands follow `.github/workflows/ci.yml` 12-39.

```sh
swift test --package-path Packages/RetroGuideKit
xcodebuild -project RetroGuide.xcodeproj -scheme RetroGuide -destination 'generic/platform=tvOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project RetroGuide.xcodeproj -scheme RetroGuide -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

Changes to the specification require `xcodegen generate` with the regenerated project included in the same change. Changes to a package requirement also need resolved-version review. The local RetroGuideKit manifest enables debug optimization for schedule simulation. The app explicitly links AVKit for the display-mode category. Dependencies and license references appear in [NOTICE.md](NOTICE.md).

## Resource formats and maintenance

Curated channels live in `Packages/RetroGuideKit/Sources/RetroGuideKit/Resources/curated-channels.json`. The c3d136ae526b catalog has 58 entries. A new channel needs a unique stable ID, an unused positive curated number below 90, a localized name in Channels.xcstrings and a rule using canonical categories. Missing rule dimensions permit all values. Match behavior depends on category quotas and the selected library. ChannelCatalog.swift 3-29, ChannelRule.swift 58-171 and LineupOptions.swift 85-109 define the contract. Genre synonyms live in genre-taxonomy.json.

The title classifier uses the package in `Tools/TitleClassifier`. Its commands require that directory as the working directory.

```sh
swift run -c release title-classifier fetch
swift run -c release title-classifier build
```

Fetch writes data/titles.tsv and data/labels.tsv. Titles have a header and seven tab-separated columns in order of item, IMDb, TMDB movie, TMDB show, TVDB, types and genres. Lists contain space-separated IDs. Malformed rows are dropped. Override entries apply while processing existing labels. Missing labels and unrecognized labels need distinct counts. See TitleRow.swift 12-29, ClassificationBuilder.swift 21-70 and Paths.swift 7-12 in `Tools/TitleClassifier/Sources/TitleClassifier/`.

The binary resource begins with RGTC, UInt16 version 1, a UInt16 section count and UInt32 entry counts. Each sorted section stores UInt32 ID and category mask pairs in little-endian order. Sections follow IMDb, TMDB movie, TMDB show and TVDB. Existing category bit positions must remain stable. The reader memory-maps the file and falls back to an empty classification if its bundled load fails. See core Library/TitleClassification.swift 15-45, 55-121 and 128-167.

`Tools/BrandAssets/generate-brand-assets.swift` 150-334 generates image stacks, palettes and icons. `Tools/CABundle/update-ca-bundle.sh` 2-28 refreshes the player CA bundle and applies exclusions after checksum validation. This bundle serves a different client from the Apple root directory of the attribution service.

## Extension points

A new media provider needs a server kind and persisted account migration, identity and address handling, sign-in and library choices, a ServerRegistry factory, MediaServerClient implementation, explicit track and reporting capabilities, transport policy and artwork resolution. The bounded-load default can load the full catalog before truncation. Provider and usage vocabularies also appear in AppModel+Usage.swift, core Attribution/UsageEvent.swift and the Python service. Contract tests need paging, duplicate public IDs, source-specific tracks, offset ownership and teardown.

## Verification matrix

The app baseline is 1.12.0 build 20261222.1. The [test inventory](Change-guide.md) distinguishes 383 declarations and 526 inputs in this revision from the additional local dashboard test. The 1.12.1 app also has NetworkChangeMonitorTests and PlaybackVisibilityTests.

| Change | Existing evidence and outstanding acceptance |
|---|---|
| Channel catalog or scheduler | RetroGuideKitTests contains ChannelRuleTests, LineupBuilderTests, ReleaseOrderTests, SimulcastCoordinatorTests and SchedulingRegressionTests. Include a small unavoidable overlap, empty catalog and content additions. |
| Server behavior | PlexMappingTests, JellyfinMappingTests, PlaybackDecisionTests, PreparedPlaybackVersionTests and PlexJellyfinMergeTests cover fixtures. Real servers remain necessary for version and transport differences. |
| Settings and policy | SettingsSyncTests, ReleaseOrderSyncTests, ParentalMultiServerTests and ViewingFeaturesTests cover isolated decisions. Device checks include offline changes, account switch, locked storage and restored widget selection. |
| Playback UI | Physical checks cover tune cancellation, switch, sleep, background, HDR, subtitle timing, audio route changes and advancing Picture in Picture frames. UITests/PictureInPictureUITests.swift 15-99 and StepDriverUITests.swift 3-93 retain attachments. Window presence does not establish playback progress. |
| Attribution | [Service tests](Services/Attribution/README.md) use fixtures and local storage. Store verification and server notification acceptance require the matching Apple environment. |

## Archive and release

1. Check marketing and build versions, signing for app and destination extension, resolved packages, production entitlements, measurement endpoint, release ad configuration and privacy disclosures.
2. The RetroGuide archive scheme uses Release. Its post-actions run `Scripts/prepare-tvos-icons.swift` and `Scripts/remove-codeless-framework-stubs.sh`. The first normalizes alternate icon metadata. The latter inspects app links and exported symbols. A failed inspection can be treated as an empty stub. Archive dependency and signing validation must include indirect frameworks.
3. Verify launch and extension availability on each targeted platform, restore using the intended store environment and compare a current and upgraded settings profile. Release notes need observed distribution evidence separate from project version settings.
4. The repository CI covers core tests and simulator builds. It does not define store submission, phased rollout or a tested rollback path. Recovery planning requires compatible settings records, library caches and service schemas before a build replacement.

[Version history](Release-history.md) · [Contribution guide](CONTRIBUTING.md)
