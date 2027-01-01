import Foundation
import Testing
@testable import RetroGuideKit

@Suite("Demo lineup")
struct DemoLineupTests {
    private static let start = Date(timeIntervalSince1970: 1_800_000_000)
    private static let day = DateInterval(start: start, duration: 24 * ScheduleConstants.secondsPerHour)

    @Test func everyChannelPlaysItsFilmsWithoutGaps() {
        let channels = DemoLineup.channels()
        #expect(channels.map(\.number) == [1, 2, 3])
        #expect(channels.contains { $0.id == DemoLineup.openingChannelID })
        for channel in channels {
            let programs = channel.timeline.programs(overlapping: Self.day)
            #expect(Set(programs.map(\.item.itemKey)) == Set(channel.items.map(\.itemKey)))
            for (program, next) in zip(programs, programs.dropFirst()) {
                #expect(next.start == program.contentEnd)
                #expect(next.item.itemKey != program.item.itemKey)
            }
        }
    }

    @Test func channelsAreJoinedMidProgram() async throws {
        let now = Self.start.addingTimeInterval(100)
        for channel in DemoLineup.channels() {
            let program = try #require(channel.timeline.program(at: now))
            let request = try await DemoMediaClient().streamRequest(for: program.item, startingAt: program.elapsed(at: now), capabilities: .appleNative)
            #expect(request.startPosition == now.timeIntervalSince(program.start))
            #expect(request.url.absoluteString == "https://demo.retroguide.tv/v1/\(program.item.itemKey).mp4")
            #expect(SecureTransport.permits(request.url))
            #expect(!request.needsTeardown)
        }
    }

    @Test func everyFilmAirsAndIsCredited() {
        let aired = Set(DemoLineup.channels().flatMap(\.items).map(\.itemKey))
        #expect(aired == Set(DemoFilm.allCases.map(\.rawValue)))
        #expect(DemoFilm.allCases.allSatisfy { $0.license.hasPrefix("CC BY ") && $0.source.hasSuffix("blender.org") })
    }
}
