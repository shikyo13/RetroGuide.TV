# RetroGuide.TV third-party notices

The project license is MIT. The full text and copyright attribution remain in `LICENSE`.

## MPVKit

The app links the LGPL product of [the RetroGuide fork](https://github.com/shikyo13/MPVKit) of [MPVKit](https://github.com/mpvkit/MPVKit). The exact version in project.yml 25-30 is 1.0.0-retroguide.7. The fork includes [libmpv](https://mpv.io), [FFmpeg](https://ffmpeg.org) and bundled dependencies. Patches 0004 through 0007 under Sources/BuildScripts/patch/libmpv handle AudioUnit route changes, AVFoundation timing and queued audio recovery on tvOS. FFmpeg also supports external VobSub pairs.

The repository includes the GNU Lesser General Public License version 3 in `LICENSES/LGPL-3.0.txt` and `App/Resources/Licenses/LGPL-3.0.txt`. Rebuilding against modified libraries uses the replacement version or package path in project.yml, followed by `xcodegen generate` and the [app build](Development.md).

## Mobile advertising

The iOS target links [Google Mobile Ads](https://github.com/googleads/swift-package-manager-google-mobile-ads) and [User Messaging Platform](https://github.com/googleads/swift-package-manager-google-user-messaging-platform). The resolved versions at c3d136ae526b are 13.10.0 and 3.1.0. These SDKs have separate terms. The Swift package version references do not constitute a complete inventory of third-party binary licenses.

## Title classification and media

[Wikidata](https://www.wikidata.org) provides CC0 1.0 data. Tools/TitleClassifier maps types and genres into `Packages/RetroGuideKit/Sources/RetroGuideKit/Resources/title-classification.bin`. The original screenshot source links and design credit remain in `docs/images/CREDITS.md`. Demo titles illustrate the interface. Actual channels derive from selected Plex or Jellyfin libraries.

## Additional components

Tools/CABundle/update-ca-bundle.sh records the player trust bundle source and update process. Apple verification roots belong to the separately deployed attribution service. The service dependency list is in Services/Attribution/requirements.txt. Distribution review includes the actual package artifacts, trust data and corresponding upstream notices. No complete license determination is recorded for these additional components.
