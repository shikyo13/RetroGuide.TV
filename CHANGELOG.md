# Changelog

All notable changes to this project are documented here. The format is based on
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses
[Semantic Versioning](https://semver.org/).

## [Unreleased]

### Changed

- On iPhone and iPad, Connect Plex opens Plex’s sign-in page right away.
- The Jellyfin address page can search the network for servers.
- On iPhone and iPad, connecting to a server can be canceled.
- On Apple TV, Back from the Jellyfin search, the address page or connecting returns
  to the page before it.

### Fixed

- Connecting to a Plex server that’s slow to answer no longer gives up too early.
- Plex sign-in shows a new code when the old one expires, and keeps trying if
  the connection drops or Plex has trouble while the code is approved.
- Adding a server from Settings scrolls on an iPhone held sideways.
- Save and Rebuild Channels loads the libraries again when the selection hasn’t
  changed.
- Removing a title from a channel right after putting it back is no longer ignored.
- The upgrade page opened by removing a title describes removing titles.
- When library filters leave nothing to watch, the screen says to check the
  filters and not that the server isn’t connected. The picture comes back when
  the filters are cleared.
- Playback stays off after the sleep timer when a library, server or setting changes.
- Server connections are checked again after switching networks, even after
  network monitoring restarts.
- On Apple TV, use the arrows to move a custom channel one slot at a time.
  The selected channel stays in view as it moves. Moving to another row closes
  the arrows so Back leaves the editor or asks to discard changes. Thanks to
  [Jeff Andersen](https://github.com/jeffandersen) for
  [improving channel reordering](https://github.com/shikyo13/RetroGuide.TV/pull/5).
- In landscape on iPhone and iPad, the channel number appears in the corner.
  The controls and program info stay in place during repeated channel changes.
- Headphone and lock screen controls no longer start a channel in the background
  unless Picture in Picture is active.
- The price on the upgrade button matches the rest of the button, and is checked
  again each time the upgrade page opens.
- Plex libraries load sooner when a backup connection is slow to respond.
- Apple Player can start longer movies when the server sends a large playlist.
- On tvOS 27 and later, the built-in player keeps audio playing when AirPlay
  reports a configuration change but the active speakers and format stay the same.

### Added

- The setup screen shows a sample guide.
- Try Demo, on the setup screens, opens three channels of open movies by the
  Blender Foundation, with the guide, channel changes and program info. Connect
  Plex and Connect Jellyfin stay within reach.
- When a Plex account has no library, the screen lists what to do without a
  server, with an invitation, or with a library on another account or server. It
  links to the server setup guide.
- Without RetroGuide Pro, the guide shows a notice with its main features and
  price the first time it opens, then weekly at most, and monthly after it was
  closed four times.
- Filter each library in Settings → Servers → Libraries. Custom channels keep
  access to the full library. Thanks to [Jeff Andersen](https://github.com/jeffandersen)
  for [contributing library filters](https://github.com/shikyo13/RetroGuide.TV/pull/4).
- Search a channel’s shows and movies in Settings → Channels. With Pro, remove
  titles from that channel or put them back. Hold Select or touch and hold a
  program in the guide to open the same list.
- Reorder custom channels in Settings → Channels → My Channels on iPhone,
  iPad and Apple TV. Thanks to [Jeff Andersen](https://github.com/jeffandersen)
  for [contributing this feature](https://github.com/shikyo13/RetroGuide.TV/pull/3).
- iPhone and iPad app with touch controls: swipe to change channels, tap for
  the info banner and on-screen controls, a scrollable touch guide with time
  paging, and layouts for portrait and landscape
- "Open plex.tv/link" button when linking Plex on iPhone and iPad
- HDR output on HDR iPhones and iPads, and a Match TV mode setting on Apple TV
  that switches the TV to HDR and, optionally, each program's frame rate
- RetroGuide Pro, a one-time purchase for iPhone, iPad and Apple TV: multiple
  servers, unlimited custom channels, every theme, schedule order and program
  start times, and no ads
- Non-personalized ads in the free version on iPhone and iPad
- Six new themes: Local Forecast, Saturday Morning, Pay-Per-View, Wood
  Paneling, VHS and Teletext
- A compact guide on iPhone that leaves more room for the channel grid

## [0.1.0] - Unreleased

First public beta.

### Added

- Plex sign-in with a link code and QR code, server and library selection
- Automatic channels: curated genre, decade and format channels, plus library,
  network, collection and 24/7 marathon channels, scaled to the library
- Genre taxonomy that works across Plex agents and languages; anime detection
- Custom channels with a live preview; channel groups can be turned off
- Deterministic scheduling with Shuffle, Block Shuffle, Show Rotation and
  Marathon ordering, and optional start-time alignment
- Program guide with live preview, search with live results, and channel
  surfing with static, channel number overlay and info banner
- Direct play of nearly any file with libmpv; Apple player fallback
- Audio and subtitle selection that follows Plex account preferences
- Multiple servers with cross-server duplicate removal, reachability checks,
  and per-server video quality and buffering settings
- Picture-in-picture live TV over Settings and Search
- Six themes and optional CRT scanlines on menus
