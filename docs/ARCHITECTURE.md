# Architecture

[Engineering guides](engineering/Contents.md) | [1.12.0 architecture diagrams](engineering/Architecture.drawio) | [Playback](engineering/Playback.md) | [1.12.1 release differences](engineering/Release-history.md)

RetroGuide.TV has two parts:

- **`Packages/RetroGuideKit`**: a platform-independent Swift package with all of
  the logic that doesn't need UIKit. It builds and tests on macOS with
  `swift test`.
- **`App/`**: the app for Apple TV, iPhone and iPad (one multiplatform target):
  SwiftUI views, the playback engines and app state.

## RetroGuideKit

| Area | What it does |
| --- | --- |
| `Models/` | `MediaItem`, `MediaVersion`, `MediaLibrary`, `ServerAccount`, playback settings and track selection. |
| `Library/` | `LibraryIndex` merges server snapshots (removing cross-server duplicates) and precomputes normalized attributes; `GenreTaxonomy` maps raw genres to `GenreCategory`. |
| `Channels/` | `ChannelRule` (declarative filters), the curated catalog (`Resources/curated-channels.json`), dynamic channels, and `LineupBuilder`, which resolves everything into a lineup. |
| `Scheduling/` | `ChannelTimeline` computes what's on at any time from a fixed epoch; `PlaylistArranger` implements the orderings. |
| `Search/` | `ProgramSearchIndex` finds titles and their next airing. |
| `MediaServers/` | The `MediaServerClient` protocol and its Plex and Jellyfin implementations (sign-in, discovery, indexing, streams, track selection). |

### Scheduling

A channel's content is sorted into a stable order. Time since the epoch is
divided into cycles, each exactly as long as the channel's total runtime. Each
cycle is a permutation of the channel's items produced by a seeded generator
(seed = channel id + cycle number), so every cycle has the same length and
locating the program at any instant needs only a division and a binary search.
Nothing is stored, and every device shows the same schedule.

### Server setup

First launch and Settings share `ServerSetupStepsView`. Plex sign-in opens
on iPhone and iPad. Apple TV uses a link code. Switching accounts keeps the
saved account until the new one is approved. An empty list, missing access
and missing connection addresses are separate results. The optional Plex
display name stays on the device.

While a link code waits for approval, a request that gets no answer is ignored,
since the system drops connections while the app is in the background. A code
plex.tv no longer knows is replaced with a new one.

The Plex resolver checks the server identity before using an address. Within
a group of addresses, it waits only for replies that could beat the best
verified connection. Local network permission is checked on iPhone and iPad.
On Apple TV, the address checks can start immediately.
During setup, a slow server gets longer to answer, and a failed address is asked
once more. A good address is used as soon as nothing better is likely. Background
checks are shorter, since they run again on their own.

Jellyfin setup searches the local network first and takes a server address at any
point. The app checks standard ports and, where broadcast is supported, the addresses
announced by Jellyfin. Each reply must match the sending host. A discovery
reply never grants permission to send credentials over HTTP.

### Demo

`App/Features/Demo` plays open movies from `demo.retroguide.tv` before a server is
connected. `DemoLineup` in RetroGuideKit builds its three channels with the same
schedule as any other, and `DemoMediaClient` streams the files. A `DemoSession` has
its own tuner and is discarded when the demo closes, so the saved lineup, watch
history, widgets and viewing measurements never see it. Only setup steps are
recorded: the demo was opened, a picture came on, and a server was chosen from it.
The films are credited in the demo and under Settings → Acknowledgements.

### Adding a media server backend

Implement `MediaServerClient` (libraries, items, streams, track selection,
artwork URLs, reachability), add a case to `ServerKind`, create the client in
`ServerRegistry`, and add a sign-in step to onboarding. Features only talk to
the protocol.

### Adding a built-in channel

Add an entry to `Resources/curated-channels.json` with a unique `id` and a
`number` below 90. Rules use canonical `categories`; see `GenreCategory`.

### Automatic channel generation

`LineupEngine` applies per-library `ChannelRule` values to source snapshots
before `LibraryIndex` merges copies across servers. `LineupBuilder` uses
this filtered index for automatic channels and the full index of selected
libraries for custom channels.

`PreferencesStore` keys rules by server account and library ID. The app
syncs rules through `SharedSettings`, independently of library selection.

## App

| Area | What it does |
| --- | --- |
| `Composition/` | `AppModel` (phases, lineup, preferences, tuner), `ServerLibrary` (accounts, snapshots, parallel indexing, reachability), `ServerRegistry` (clients). |
| `Services/Playback/` | `Tuner` (channel logic, schedule boundaries, retries) and the `PlaybackEngine`s: `MPVPlaybackEngine` (libmpv) and `AVPlaybackEngine`. |
| `Features/Watch/` | The live picture, player chrome and the guide. The live picture is one full-screen surface that is scaled into the guide preview or picture-in-picture, so the video engine never resizes. |
| `DesignSystem/` | `DesignTokens`, `Typography`, `Theme`/`ThemeCatalog` and shared components. Views use these rather than literal values. |

### Apple Player

The playback relay checks server URLs and replaces them with short, local
references. A server playlist can repeat a long signed URL for each segment.
The relay accepts up to 16 MiB of source data, reads it one line at a time
and limits the rewritten playlist to 1 MiB.

### Apple TV and touch

Most views are shared. What differs by platform is isolated:

- **Sizes**: every token and layout constant has a TV value and a touch value
  (`PlatformMetric.value(tv:touch:)`). Size classes add two layout checks,
  `isNarrowLayout` (iPhone in portrait) and `isShortLayout` (iPhone in
  landscape); both are always false on Apple TV.
- **Input**: the player turns input into `PlayerCommand`s, from the Siri Remote
  (`PlayerRemoteInput`) or from gestures and on-screen controls
  (`PlayerTouchInput`). The guide has a remote view that treats the grid as one
  focusable element (`GuideRemoteView`) and a touch view with a scrolling,
  tappable grid (`GuideTouchView`); both share the header, preview panel and rows.
- **Navigation**: Apple TV uses the Menu button; iPhone and iPad use the
  navigation bar and Done/Close buttons.

### Conventions

- Swift 6 with strict concurrency.
- No magic numbers: constants live in named namespaces next to the code that
  uses them.
- Views are small and composed; styling comes from the design system.
- Memory: artwork is downsampled and cached with bounded caches, and the player
  uses bounded network buffers.
