import Testing
@testable import RetroGuideKit

struct PlaybackVisibilityTests {
    private let away = PlaybackVisibility(isInBackground: true, isPictureInPictureActive: false)
    private let window = PlaybackVisibility(isInBackground: true, isPictureInPictureActive: true)
    private let open = PlaybackVisibility(isInBackground: false, isPictureInPictureActive: false)

    @Test func nothingPlaysOutOfSight() {
        #expect(!away.allowsPlayback)
        #expect(window.allowsPlayback)
        #expect(open.allowsPlayback)
    }

    @Test func onlyAPlayingProgramIsHeld() {
        #expect(away.departure(isLive: true) == .holds)
        #expect(away.departure(isLive: false) == .releases)
    }

    @Test func pictureInPictureKeepsTheChannelOn() {
        #expect(window.departure(isLive: true) == .continues)
        #expect(window.departure(isLive: false) == .continues)
    }
}
