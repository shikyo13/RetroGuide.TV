# RetroGuide.TV 1.12.0

[Changes in 1.12.1](Release-history.md#playback-and-navigation-revisions) cover playback visibility, network restarts, audio selection and channel navigation. This guide describes the 1.12.0 baseline.

RetroGuide.TV builds a live program guide from movie and TV libraries on Plex and Jellyfin. Apple TV, iPhone and iPad join the current program at its scheduled position. No media catalog is included.

[App Store](https://apps.apple.com/app/id6816213425) · [Setup and support](https://www.retroguide.tv/support/) · [Privacy](https://www.retroguide.tv/privacy/) · [Technical documentation](Contents.md)

## Connection

A device running tvOS 17, iOS 17 or iPadOS 17 or later needs access to at least one supported library.

1. **Connect Plex** opens sign-in on a phone or tablet. On Apple TV, the QR code or [link page](https://plex.tv/link) pairs the account. A shared library requires an accepted invitation on that account. **Search Again** refreshes the server list. **Use Another Plex Account** switches sign-in.
2. **Connect Jellyfin** accepts the full server address, including any application path. **Find Servers on My Network** lists reachable local candidates. Quick Connect or a Jellyfin account completes sign-in.
3. After either sign-in, the library selection and **Build My Channels** start indexing. The first available library can supply channels while other servers load. **Settings → Servers** shows refresh and connection controls.

Plex requires trusted HTTPS. Jellyfin supports trusted HTTPS and an explicit exception for eligible HTTP addresses at home or over a VPN. HTTP carries unencrypted application traffic. An internet-facing server needs HTTPS. Local network permission may be required for discovery and playback.

## Guide and player

| Action | Siri Remote | Touch |
|---|---|---|
| Change channel | Swipe up or down | Vertical swipe or channel buttons |
| Current or next program | Swipe horizontally | Horizontal swipe |
| Open guide | Click while watching | Tap for controls, then Guide |
| Previous channel | Play/Pause while watching | Last channel control |
| Tune from guide | Select highlighted channel | Channel number, Watch or repeat tap on program |
| Browse later programs | Directional navigation | Sideways scroll or time controls |

Channel options explain title placement. Channels may combine genres, time periods, networks, collections, shows and libraries. Small categories can merge or disappear. Dedicated commercial libraries supply optional clips between programs. Those clips are part of the schedule and independent of mobile advertising.

Shuffle, Block Shuffle, Show Rotation and Marathon support global ordering. Release Order applies per channel. Start times can run continuously or align to 5, 15 or 30 minutes. The scheduler tries to avoid simultaneous repeats. A limited catalog can force an overlap. Different metadata, permissions, locale or available servers can change the schedule.

The RetroGuide player uses libmpv. Apple Player uses AVPlayer. Playback depends on file, available versions, device, player and server policy. Apple TV display matching depends on system Match Content settings. iPhone and iPad support Picture in Picture and the What's On widget. The sleep timer can stop live viewing at the end of the current program.

## Access and privacy

The free tier includes one server and one custom channel. The free mobile app uses non-personalized Google ads with consent and privacy controls where applicable. Apple TV has no app ads. The one-time Pro entitlement removes mobile ads and unlocks multiple servers, additional custom channels, themes, schedule controls, favorites, reminders, widget selection, library track rules and title exclusion. Device storage and numbering limits still apply.

Credentials remain in Keychain. The app caches library metadata and artwork, can sync selected settings through iCloud and sends playback information to Jellyfin. Plex can save selected tracks. StoreKit determines ownership. The optional measurement service processes installation, acquisition, purchase, usage and diagnostic data. [Data and recovery](Settings.md), [security](SECURITY.md) and [measurement](Services/Attribution/README.md) describe the boundaries.

## Source

The app requires macOS and Xcode 26 or later. The RetroGuide scheme builds the app and the matching platform extension. The core package test command is `swift test --package-path Packages/RetroGuideKit`. [Development and release](Development.md) covers local configuration, build variants, tests and archive checks. [Contributing](CONTRIBUTING.md) covers issue reports and change review.

The project uses the MIT license in `LICENSE`. The player includes the LGPL MPVKit product, libmpv and FFmpeg. Third-party terms and attribution appear in [NOTICE.md](NOTICE.md). RetroGuide.TV is independent of Plex and Jellyfin. The demonstration media credits remain in `docs/images/CREDITS.md`.
