# RetroGuide.TV contribution guide

## Reports

A bug report includes app version, build, device and OS or service revision, expected outcome, actual outcome and a minimal reproduction. Playback reports benefit from server type and version, local or remote route, engine, container, codecs, chosen version and subtitle type. Dashboard discrepancies need the selected period, data cutoff, date zone and metric definition. The private path in [SECURITY.md](SECURITY.md) applies to security reports. Public attachments exclude account data, library contents, server addresses, purchase records and credentials.

Feature proposals describe the problem, affected platform and expected outcome. Built-in channels also need eligibility examples, localized names, stable IDs and examples that should stay outside the rule.

## Change review

- A focused branch from `main` covers one change. Commit messages follow [Conventional Commits](https://www.conventionalcommits.org/).
- Pure policies and their tests belong in RetroGuideKit. SwiftUI uses the design system. Swift 6 strict concurrency diagnostics remain visible. Provider-specific requests belong in provider adapters. Platform capabilities and the attribution service need separate evidence.
- [Development and release](Development.md) defines simulator builds, test commands and generated-project updates. A change to project.yml requires regenerated project files. UI changes include a description or redacted screenshot from affected destinations. Device-only behavior needs device evidence.
- Storage or protocol changes need an older-format fixture and recovery behavior. Changes affecting both ends of a service need compatibility evidence for the prior client and server.

The repository Code of Conduct applies to issues and pull requests. [Architecture](ARCHITECTURE.md) and [playback](Playback.md) describe the runtime interfaces.
