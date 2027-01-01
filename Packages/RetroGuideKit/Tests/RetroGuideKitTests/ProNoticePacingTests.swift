import Foundation
import Testing
@testable import RetroGuideKit

struct ProNoticePacingTests {
    private static let start = Date(timeIntervalSinceReferenceDate: 820_000_000)

    @Test("The first guide shows it")
    func firstGuide() {
        #expect(ProNoticePacing().isDue(now: Self.start))
    }

    @Test("The next one comes a week later")
    func weekly() {
        var pacing = ProNoticePacing()
        pacing.shown(now: Self.start)
        pacing.recordWatching()

        #expect(!pacing.isDue(now: day(6)))
        #expect(pacing.isDue(now: day(7)))
    }

    @Test("Not without watching anything since the last one")
    func needsWatching() {
        var pacing = ProNoticePacing()
        pacing.recordWatching()
        pacing.shown(now: Self.start)

        #expect(!pacing.isDue(now: day(60)))
    }

    @Test("Monthly after four were closed")
    func slowsDown() {
        var pacing = ProNoticePacing()
        for week in 0..<4 {
            #expect(pacing.isDue(now: day(week * 7)))
            pacing.shown(now: day(week * 7))
            pacing.dismissed()
            pacing.recordWatching()
        }

        #expect(!pacing.isDue(now: day(21 + 29)))
        #expect(pacing.isDue(now: day(21 + 30)))
    }

    @Test("Opening the Pro page doesn't slow it down")
    func openingProKeepsItWeekly() {
        var pacing = ProNoticePacing()
        for week in 0..<5 {
            pacing.shown(now: day(week * 7))
            pacing.recordWatching()
        }

        #expect(pacing.isDue(now: day(35)))
    }

    private func day(_ count: Int) -> Date {
        Self.start.addingTimeInterval(TimeInterval(count) * 24 * ScheduleConstants.secondsPerHour)
    }
}
