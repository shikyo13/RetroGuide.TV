# RetroGuide.TV 1.12.1 version history

| Version or revision | Recorded change | Evidence |
|---|---|---|
| 0.1.0 beta | Historical beta section marked unreleased | CHANGELOG.md 66-86 |
| Before 1.11.7 | Client activity marked by UTC day | Services/Attribution/attribution/usage.py 3-7 |
| 1.11.7 onward | US Central activity dates. Earlier dates remain unchanged | Services/Attribution/attribution/dashboard_data.py 3-11, core Attribution/UsageEvent.swift 346-375 |
| 1.12.0 build 20261222.1 | Marketing and build settings at source revision 4af8ae90e2bb and in project.yml | project.yml 13-15 |

## Playback and navigation revisions

The app configuration on revision `3fe8a7ca` selects 1.12.0 build 20261222.1. The architecture pages describe that app. Version 1.12.1 build 20261229.1 (`68c26f0`) differs in the following areas.

| Component | Behavior in 1.12.1 | Source |
|---|---|---|
| Network monitoring | Monitoring can restart. The stopped-monitor limitation on tab 02 applies to 1.12.0. | `9a0cc9c`, NetworkChangeMonitor.swift |
| Playback visibility | Playback starts in the background are restricted to Picture in Picture. | `c065527`, PlaybackVisibility.swift and Tuner.swift |
| Track selection | A Picture in Picture pause during loading preserves the new channel’s audio selection. | `1ff55b9`, playback services |
| Channel management | Selection follows reordering. Leaving the move controls closes them so Back exits editing. | `4a8a0af`, `2e4c3c7`, ChannelManagerView.swift |
| Landscape controls | Player controls remain visible through a channel change. | `b08e829`, PlayerChromeView.swift |

### Network changes and reconnection

[NetworkChangeMonitor](../../Packages/RetroGuideKit/Sources/RetroGuideKit/Networking/NetworkChangeMonitor.swift) owns one monitor per active period. Start creates a monitor only when none exists. Its first signature establishes the baseline. A changed status or interface signature triggers the callback on the main actor. Stop cancels the monitor and clears the signature. A delayed update from a replaced monitor fails the identity check. A callback can stop and restart monitoring because the signature is recorded before the callback runs.

### Player lifecycle

[PlaybackVisibility](../../Packages/RetroGuideKit/Sources/RetroGuideKit/Support/PlaybackVisibility.swift) determines whether the app is in the background without an active Picture in Picture window. [Tuner](../../App/Services/Playback/Tuner.swift) checks visibility during tuning and after preparation.

| Event | Decision and resulting state |
|---|---|
| Background with active Picture in Picture | Playback can continue. |
| Background without Picture in Picture during live noncommercial playback | The stream pauses. [AppModel](../../App/Composition/AppModel.swift) schedules release after 20 seconds unless cancelled or Picture in Picture becomes active. |
| Background without Picture in Picture while loading or during a commercial | The tuner suspends immediately. A later resume can rejoin the channel. |
| Play or channel change from an external control | [NowPlayingPublisher](../../App/Services/Playback/NowPlayingPublisher.swift) requires playback visibility. Pause remains available. |
| Settings change after playback stops | An inactive signal prevents automatic retuning. Expired sleep suppresses automatic tuning when the current channel is absent. |
| Pause during a file change | [MPVCore](../../App/Services/Playback/Engine/MPVCore.swift) skips saving the prior audio track while the next file is loading. A held selection on a loaded file is restored before unpausing. |

### Interaction and regression coverage

In [ChannelManagerView](../../App/Features/Settings/Channels/ChannelManagerView.swift), reordering follows the selected channel. A nonempty focus destination outside the active move controls clears move mode. The transient loss of focus while replacing a handle with controls is ignored. [PlayerChromeView](../../App/Features/Watch/Player/PlayerChromeView.swift) uses corner placement on short or landscape touch layouts. The channel number appears for 1.4 seconds while the round icons fade.

[NetworkChangeMonitorTests](../../Packages/RetroGuideKit/Tests/RetroGuideKitTests/NetworkChangeMonitorTests.swift) and [PlaybackVisibilityTests](../../Packages/RetroGuideKit/Tests/RetroGuideKitTests/PlaybackVisibilityTests.swift) cover monitoring and visibility decisions. Playback transitions, audio output, tvOS focus and landscape gestures also require client verification.

## Attribution service variants

At `3fe8a7ca`, the dashboard is loopback-only and incident summaries report device counts. The optional local dashboard adds caller network and host settings, distinct linked accounts and unlinked registrations per build and incident category, and one additional test. Tabs 08 and 09 identify the differences. A build number alone cannot establish which service is installed or whether an app version is available in the store.
