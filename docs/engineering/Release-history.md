# RetroGuide.TV 1.12.0 version history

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

## Attribution service variants

At `3fe8a7ca`, the dashboard is loopback-only and incident summaries report device counts. The optional local dashboard adds caller network and host settings, distinct linked accounts and unlinked registrations per build and incident category, and one additional test. Tabs 08 and 09 identify the differences. A build number alone cannot establish which service is installed or whether an app version is available in the store.
