# RetroGuide.TV 1.12.0 -- Change Guide, Rationales, Verified Hazards & Test Inventory

[Changes in 1.12.1](Release-history.md#playback-and-navigation-revisions) cover playback visibility, network restarts, audio selection and channel navigation. This guide describes the 1.12.0 baseline.

Baseline: commit `3fe8a7ca` (`MARKETING_VERSION = 1.12.0`, `CURRENT_PROJECT_VERSION = 20261222.1`).

## 1. Where to Change What

| Goal | Primary Files | Watch Out For |
|---|---|---|
| Change Plex/Jellyfin auth, discovery, or plain-HTTP rules | `Packages/RetroGuideKit/Sources/RetroGuideKit/MediaServers/{Plex,Jellyfin}/*`, `Networking/{SecureTransport,NetworkLocation,HTTPClient}.swift` | Verify server machine ID tokenlessly first; keep `PlainHTTPOrigins` restricted to local/VPN; fix `NetworkLocation.swift:28` IPv6 prefix check and `NetworkChangeMonitor.swift:9` restart bug. |
| Change channel rules, merging, or genre classification | `Packages/RetroGuideKit/Sources/RetroGuideKit/Library/*`, `Channels/*`, `Tools/TitleClassifier/` | `ParentalPolicy` MUST run before `CrossServerMerge`; keep `formerIDs` compatible for decade merges; check the ordering of reads and length validation in `TitleClassification.swift:66–80`. |
| Change scheduling, grid alignment, or simulcast coordination | `Packages/RetroGuideKit/Sources/RetroGuideKit/Scheduling/*`, `Commercials/*` | Epoch `2024-01-01T00:00Z` & `09:00 UTC` `ContentVersions` limit retrospective changes after additions; keep `LineupBuilder` and `ScheduleDiagnostics` aligned on `.releaseOrder`. |
| Change live playback, subtitles, HDR display match, or PiP | `App/Services/Playback/{Tuner,CommercialPlayback,SleepTimer}.swift`, `Engine/*`, `Relay/*`, `PictureInPicture/*`, `Display/DisplayModeController.swift` | Keep single reparented 16:9 `LiveVideoStack`; keep `MPVMetalLayer` 1x1 ignore; note `LoopbackPlaybackRelay` honors `PlainHTTPOrigins` via `SecureTransport.requireHTTPS` -> `permits(url)`; check `SampleBufferFrameCopier` renderer access and bounded frame copies. |
| Change Guide UI, Siri Remote / Touch input, themes, or Parental PIN | `App/Features/Watch/*`, `App/Features/Settings/*`, `App/Services/ParentalControls/*`, `App/DesignSystem/Theme/*` | Always wrap presented sheets/fullScreenCovers with `AppEnvironment` (Mac/iPad crash); keep Odia (`"or"`) numeral remap; clear parental auth on `.onDisappear` and `.background`. |
| Change iCloud sync, StoreKit Pro, or iOS AdMob/UMP | `Packages/RetroGuideKit/Sources/RetroGuideKit/Sync/*`, `Monetization/*`, `App/Services/{Sync,Purchases,Ads}/*` | Never sync tokens, server addresses, PINs, or `parentalPolicy.isEnabled`; keep `ProStore.hasLoaded` gate before `AdsController.start()`; preserve `512 KiB` tvOS `UserDefaults` guard. |
| Change iOS Widgets or tvOS Top Shelf | `Shared/*`, `Widgets/*`, `TopShelf/*`, `App/Services/Widgets/*` | tvOS forbids files at App Group root (`Library/Caches/WhatsOn`); keep `SnapshotFileWriter` generation fence; `WhatsOnSnapshot.swift:38` uses the earliest covered end time across the included schedules. |
| Change Attribution ingestion API, Ads sync, or Dashboard | `Services/Attribution/attribution/{api,apple,database,usage,reporting,ads_reports,dashboard,dashboard_data,cli}.py`, `dashboard/*` | Keep Swift/Python `UsageEvent` enum parity (`test_usage_reasons_match_the_app`); keep strict CSP (no `innerHTML`, `cssText` only); request host parsing is at `dashboard.py:29` for the baseline and `:41` for the optional dashboard. |
| Change Xcode targets, MPVKit version, or archive scripts | `project.yml`, `Packages/RetroGuideKit/Package.swift`, `Scripts/*`, `.github/workflows/ci.yml` | Keep LGPL `MPVKit` product (NOT `-GPL`) and `AVKit.framework` explicit link; keep `remove-codeless-framework-stubs.sh` archive post-action for App Store `ITMS-90208`. |

## 2. Architectural Rationales (WHY)

- **Why `RetroGuideKit` forces `-O` in Debug (`Packages/RetroGuideKit/Package.swift:19-22`)**: Deterministic scheduling simulation from the `2024-01-01T00:00Z` epoch is ~25x slower unoptimized. Trade-off: `.unsafeFlags(["-O"])` restricts `RetroGuideKit` to local path consumption.
- **Why `LiveVideoStack` uses a fixed 16:9 GPU-transformed surface (`App/Features/Watch/WatchLayout.swift:18-43`)**: Prevents `libmpv`/MoltenVK from tearing down and reconfiguring the swapchain on iOS rotation or PiP transitions, and expands 4:3 content past narrow screen bounds to eliminate double letterboxing.
- **Why `MPVCore` bundles `cacert.pem` with emSign roots stripped (`Tools/CABundle/update-ca-bundle.sh:6-8`, `MPVCore.swift:59-80`)**: GnuTLS inside `mpv`/FFmpeg cannot read Apple's system trust store or perform revocation checks, and 8 emSign intermediates were compromised in Oct 2026.
- **Audio route changes**. `MPVAudioRouteTiming.swift:3–34` defines wireless route timing. When the system handles timing, `MPVCore.swift:180–182` disables gapless output so the next file gets a new output. Unless a debug delay overrides the default, lines 239–240 apply the timing policy to playback. The debug log option is configured at lines 197–199.
- **Why `project.yml` links `AVKit.framework` explicitly and strips codeless stubs post-archive (`project.yml:50-55`, `Scripts/remove-codeless-framework-stubs.sh:13-14`)**: `UIWindow.avDisplayManager` is an Objective-C category with no symbol references (stripped if not explicitly linked), and Xcode embeds empty MPVKit static-library `.framework` stubs with `MinimumOSVersion = 100.0` after build phases (`ITMS-90208`).
- **Why `RetroGuideApp` remaps Odia (`"or"`) typesetting to `"en"` (`App/RetroGuideApp.swift:13-24`)**: Prevents Latin currency digits like `"$9.99"` from rendering with Odia-shaped numerals resembling `"$2.22"`.
- **Why `WhatsOnStore` uses `Library/Caches/WhatsOn` on tvOS, 2-snapshot artwork pruning, and `retroguide://channel?id=...` (`Shared/WhatsOnSnapshot.swift:59, 81, 127-128`)**: tvOS forbids shared files at App Group root; retaining `previous.union(current)` avoids racing active extension reads while bounding disk; channel IDs can contain `/`, so IDs belong in query items.
- **Why `TopShelfArtwork` renders into an explicit `CGContext` (`TopShelf/TopShelfArtwork.swift:61-62`)**: The tvOS Top Shelf extension can run while inactive without display render state, where `ImageRenderer.uiImage` fails.
- **Why `Attribution` attributes purchases via Apple's signed `appAccountToken` / `appTransactionId` (`Services/Attribution/attribution/api.py:93-94`)**: Never trusts the URL `{identifier}`, preventing device restores from reassigning sales across installations.

## 3. Source Observations, Concurrency & Security Notes

### A. Core Library (`Packages/RetroGuideKit/`)
1. **RGTC header reads**. `Library/TitleClassification.swift` reads the section count at line 70 and the UInt32 counts at line 74 before the final offset and length check at line 80. A thrown read error falls back to an empty table.
2. **IPv6 prefix & IPv4 octet classification (`Networking/NetworkLocation.swift:12, 28-30, 72-86`)**: Checks `fc`/`fd`/`fe8`..`feb` prefixes without a 4-hex-digit first-hextet check; `ipv4Octets` parses integer octets without a `0...255` range check.
3. **Plain-HTTP pending approval (`MediaServers/Jellyfin/JellyfinAccountService.swift:160, 179`)**: Calls `PlainHTTPOrigins.allowPending(plain)` during probe at `:179` (`:160` returns lookup answers; onboarding has a separate consent/cleanup path).
4. **Metadata & track mapping details**: `LibraryIndex.swift:168` passes categories and countries to `AnimeDetector` on both paths; `JellyfinTrackMapper.swift:32-44` replaces subtitles only when preferences exist (`:59-64` formats empty codec); `PlexTrackSelectionMapper.swift:11-16` retains an explicitly selected stream and consults preferences when no subtitle stream is selected.
5. **Scheduling, search & discovery notes**: `ReleaseSequence.swift:32` uses `localizedLowercase`; `ProgramSearchIndex.swift:41-54` groups visible lineup items by normalized title; `CompositeOrder.start` guards empty `times` at `:49` while `program(at:)` at `:55` does not; `ScheduleDiagnostics.swift:83` includes `.releaseOrder` in the shared set with `inReleaseOrder`; `PlexCustomAddress.swift:17-34` handles schemeless addresses; `JellyfinDiscovery.swift:129` intentionally excludes the host's own IP and lines 86–90 append additional discovery replies to the pending stack; `SimulcastCoordinator`, `NominalTimeline`, and `CompositeOrder` each hold separate `NSLock` instances; `CommercialBreakPlan.Limits.maximumClips = 32` is unused; `ParentalPolicy.swift:93-109` maps unrecognized rating strings to `.unrated`.
6. **Tokens in URL query items (`PlexServerClient.swift:87, 121, 197, 222`, `JellyfinServerClient.swift:106, 137, 167`)**: Clients attach server tokens as query items on media and artwork requests.

### B. App Target (`App/`)
1. **`NetworkChangeMonitor` stop lifecycle (`App/Services/Network/NetworkChangeMonitor.swift:9-33`, `AppModel.swift:655`)**: `monitor` is a `let` `NWPathMonitor()` and `stop()` leaves the cancelled monitor without resetting `isStarted`.
2. **`PlexClientIdentity` platform metadata (`App/Composition/AppIdentity.swift:34-44`)**: Reports Apple TV / tvOS metadata across destinations.
3. **Cover presentation (`App/Features/Watch/Guide/GuideChannelActions.swift:106`)**: Presents `fullScreenCover` for `ChannelTitlesView` without an explicit `AppEnvironment` wrapper.
4. **Picture in Picture and playback lifetime**. `SampleBufferFrameCopier.swift` reads `displayLayer.sampleBufferRenderer` at lines 100 and 168 and checks `isCopying` at line 106. `MPVCore.swift:220–232` clears the wakeup callback during deinitialization.
5. **UI, cache & parental details**: iOS `GuideRowView.swift:32-34` "Watch from Beginning" omits the remote's explicit guide close; `KeepsScreenAwake.swift:10` and `Tuner.swift:754` both write `isIdleTimerDisabled`; `SubtitleFileCache.swift:33` prunes on lazy singleton init in `MPVCore`; `ImagePipeline.swift:26-34` configures a 300 MiB disk `URLCache`; `ParentalControls.swift:57-68` checks the wall-clock retry deadline during authorization and `:120` defines the single-round salted SHA-256 verifier (`KeychainStore.swift:49` uses `kSecAttrAccessibleAfterFirstUnlock`).

### C. Extensions (`Widgets/`, `TopShelf/`, `Shared/`), Tools & Attribution (`Services/Attribution/`)
1. **Widget & Top Shelf behavior**: `WhatsOnWidgetWriter.swift:48` limits to `channels.prefix(8)` before filtering empty schedules; `WhatsOnSnapshot.swift:38-40` computes `coveredUntil` via `.min()` and `WhatsOnWidget.swift:59` requests a 1-hour retry when expired; `AppIconWidget.swift:16, 24` is small-only with `.never` policy; `WidgetTimeline.swift:14` locks `turn = 0` when `pinned == true`; `WidgetArtworkCache.swift:24` caches pixel-limited files.
2. **Attribution implementation notes**:
   - Revision `3fe8a7ca` checks for local requests in `dashboard.py:24–30`. The optional dashboard splits `DASHBOARD_LAN_HOSTS` at line 33 and parses the request host at line 41.
   - `api.py:95` handles verification failure while DB writes occur at `api.py:98, 125` (`database.py:97-105`); `apple.py:29-43` uses per-request timeouts and up to 2 retry sleeps on 404 for optional AdServices lookups.
   - `database.py:45` calls `os.chmod(0o600)` on the DB file (not `-wal`/`-shm`); no explicit `CREATE INDEX` beyond primary/unique constraints.
   - In the optional dashboard, `dashboard_data.py:56` opens the SQLite file read-only. Line 404 checks the current time and line 544 formats dates. `dashboard.js:125–130` calculates calendar day offsets. Packaging uses `Services/Attribution/requirements.txt`, `requirements-dev.txt` and the test fixture `tests/certificates/AppleRootCA-G3.cer`.
3. **Tools & CI notes**: `ClassificationBuilder.swift:24-41, 58` reads overrides via a throwing call and stores override or taxonomy results (empty sets count as mapped; overrides for absent labels are skipped); `WikidataFetcher.swift:52` interpolates SPARQL `VALUES`; `update-ca-bundle.sh:25-26` writes `cacert.pem` via output redirection and computes the removed emSign root count dynamically; `.github/workflows/ci.yml` runs Swift builds/tests without Attribution pytest or `TitleClassifier`.

## 4. Static Test Inventory (64 Test Files + 2 Helpers)

At `3fe8a7ca`, 64 test files excluding two helpers contain 383 declarations and 526 static inputs. The optional dashboard adds one test in `tests/test_dashboard_data.py` for 384 declarations and 527 inputs. Environment checks can reduce execution. For example, `RealLibraryScheduleTests.swift:13` returns early without `RETROGUIDE_SNAPSHOT`.

| Suite / Directory | Test Files | Declarations | Static Inputs | Framework & Notes |
|---|---:|---:|---:|---|
| `Packages/RetroGuideKit/Tests/RetroGuideKitTests/` | 58 (+2 helpers) | **352** | **491** | **345** Swift Testing `@Test` (315 plain + 30 parameterized covering **169** argument combinations, e.g., `SchedulingRegressionTests.swift:135` `0..<30`, `NominalOrderTests.swift:33` 4x2; `RealLibraryScheduleTests` gated on `RETROGUIDE_SNAPSHOT`) + **7** XCTest (`CommercialBreakTests`: 5, `ParentalPINTests`: 2) |
| `UITests/` | 2 | **4** | **4** | XCTest: `PictureInPictureUITests.swift` (3), `StepDriverUITests.swift` (1) |
| `Services/Attribution/tests/` | 4 | **27** | **31** | `test_ingestion.py` 17 declarations and 19 inputs, `test_dashboard_data.py` 4, `test_apple_verification.py` 3 declarations and 5 inputs, `test_ads_reports.py` 3. |
| `App/` (230), `Widgets/` (5), `TopShelf/` (2), `Shared/` (3), `Tools/` (8), `Scripts/` (2) | 0 | **0** | **0** | No unit tests |
| **Total at 3fe8a7ca** | **64** | **383** | **526** | Static inventory before runtime conditions |
