# RetroGuide.TV 1.12.1 documentation

Build 20261229.1 at `68c26f0` uses Swift 6 on tvOS and iOS 17 with a separate Python attribution service. [Playback, network monitoring and navigation in 1.12.1](Release-history.md#playback-and-navigation-revisions) describes the changes from the diagram baseline.

The editable diagrams and supporting guides use 1.12.0 build 20261222.1 (`3fe8a7ca`) as the reference revision. For tabs 02, 04, 05, 07 and 09, the 1.12.1 behavior and test coverage below take precedence.

## 1. [Architecture diagrams](Architecture.drawio)

10 tailored tabs in a dark-mode CRT Broadcast Midnight palette (`#0B0E17`, `adaptiveColors="none"`) with named toggleable layers, native `data:page/id,*` navigation, and exact `path:line` tooltips:

| Tab | Diagram Kind | Engineering Question Answered |
|---|---|---|
| `00 Start Here` | Overview & Navigation Map | How does RetroGuide turn Plex/Jellyfin libraries into live TV in 6 steps, and where do I jump next? |
| `01 System & Package Architecture` | Multi-Tier Architecture & Store Map | How do the SwiftUI App, Services/Extensions, `RetroGuideKit` SPM, Attribution FastAPI service, and 4 stores connect? |
| `02 Plex & Jellyfin Sequence` | Chronological Sequence Diagram | How do pairing, local discovery, tokenless identity probes, HTTPS/plain-HTTP rules, and DNS pinning execute in order? |
| `03 Lineup & Scheduling Trees` | Multi-Branch Decision Trees | How do `ParentalPolicy`, `CrossServerMerge`, `RGTC` classification, `LineupBuilder`, `NominalOrder`, and 28-day `SimulcastCoordinator` branch and rejoin? |
| `04 Playback, Relay & PiP` | Guarded State Machine & Media Pipeline | How does `Tuner` transition across all 5 `Signal` states, dispatch between `libmpv` and `AVPlayer` + `LoopbackPlaybackRelay`, and handle tracks, HDR, and PiP? |
| `05 Guide, Remote & Parental` | Swimlane Flow & Safety Gate | How do the single 16:9 `LiveVideoStack`, tvOS vs iOS Program Guide, 12 themes, Odia fix, and Keychain Parental PIN gate operate? |
| `06 iCloud Sync, Pro & ER` | Storage ER Schema & CRDT/Monetization Flow | How do on-device/cloud stores, the 3-case `CloudSettingsSync` join, `SettingsReplica` LWW CRDT, StoreKit 2 `ProStore`, and iOS UMP ads interact? |
| `07 UI Nav & App Extensions` | Screen Navigation Graph & Publication Pipeline | How do the 5 `AppModel` phases route across tvOS/iOS screens and publish generation-fenced App Group snapshots to Widgets and Top Shelf? |
| `08 Attribution & Trust` | Ingestion Pipeline, 6-Table WAL ER & Dashboard | How do the hardened FastAPI container, Apple JWS/AdServices checks, 6-table WAL SQLite DB, Ads CLI, CSP dashboard, and Git `3fe8a7ca` packaging inputs fit together? |
| `09 Build, Tools, CI & Tests` | Build dependencies, tools and test coverage | How do `project.yml`, LGPL `MPVKit`, archive stub stripping, `TitleClassifier`, `update-ca-bundle.sh`, CI, and the test suites fit together? |


## 2. Core & Specialist Markdown Guides

| Document | Focus |
|---|---|
| [README.md](Project-overview.md) | User overview, setup, Siri Remote / Touch controls, privacy, and licensing |
| [Docs/Getting-started.md](Getting-started.md) | 5-minute engineering tour, Swift/Xcode/pytest commands, and on-disk/cloud stores |
| [Docs/Change-guide.md](Change-guide.md) | Where to change what, architectural rationales (WHY), known implementation constraints with exact `path:line` citations, and test coverage by target |
| [Docs/ARCHITECTURE.md](ARCHITECTURE.md) | Deep-dive architecture across app, `RetroGuideKit`, extensions, and Attribution service |
| [Docs/Playback.md](Playback.md) | Provider selection, original-item offsets, engine handoff, subtitles, PiP, and fault isolation |
| [Docs/Settings.md](Settings.md) | Cache formats, settings conflict resolution, parental review, reminders, widget publication, and recovery limits |
| [Docs/Development.md](Development.md) | Signing, configuration, resources, CI, verification matrix, and archive checks |
| [Docs/Release-history.md](Release-history.md) | Historical changelog supplements and same-version configuration differences |
| [Services/Attribution/README.md](Services/Attribution/README.md) | Usage calendars, signed ingestion, private reporting, delivery failures, and dashboard restoration |
| [SECURITY.md](SECURITY.md) | Security boundaries across Plex, Jellyfin, iCloud, ads, measurement, and on-device storage |
| [NOTICE.md](NOTICE.md) | MIT license, LGPL `MPVKit`/`libmpv`/FFmpeg terms, Wikidata, and third-party SDK notices |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Multi-platform issue reports, service evidence, and review guidance |

## Service operations and change review

[Attribution service operations](../../Services/Attribution/README.md) · [Pull request checklist](Pull-request-checklist.md)
