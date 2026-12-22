import Foundation
import Testing
@testable import RetroGuideKit

/// Connecting to a server while someone waits: patient with slow addresses,
/// without making the viewer wait longer than needed.
@Suite("Connecting waits for a slow server and no longer than that", .serialized)
struct PlexPatientProbeTests {
    private static let home = PlexConnectionCandidate(url: URL(string: "https://home.example")!, isLocal: true, isRelay: false)
    private static let remote = PlexConnectionCandidate(url: URL(string: "https://remote.example")!, isLocal: false, isRelay: false)
    /// Far longer than any test takes: reaching it means the wait wasn't cut short.
    private static let long: TimeInterval = 60
    private static let short: TimeInterval = 0.01

    private enum Reply {
        /// Answers after so many seconds.
        case after(TimeInterval)
        /// Refuses at once, this many times, then answers.
        case refuses(times: Int)
        case never
    }

    private actor Refusals {
        private var count: [URL: Int] = [:]
        func next(for url: URL) -> Int { count[url, default: 0] += 1; return count[url] ?? 0 }
    }

    private func connect(
        _ groups: [[PlexConnectionCandidate]],
        _ replies: [URL: Reply],
        limits: PlexPatientProbe.Limits
    ) async -> (best: PlexConnectionCandidate?, seconds: Double) {
        let refusals = Refusals()
        let probe = PlexPatientProbe(limits: limits) { connection, timeout in
            switch replies[connection.url] ?? .never {
            case let .after(delay):
                try? await Task.sleep(for: .seconds(min(delay, timeout)))
                return delay <= timeout && !Task.isCancelled
            case let .refuses(times):
                return await refusals.next(for: connection.url) > times
            case .never:
                try? await Task.sleep(for: .seconds(timeout))
                return false
            }
        }
        let start = ContinuousClock.now
        let best = await probe.bestConnection(in: groups)
        return (best, (ContinuousClock.now - start) / .seconds(1))
    }

    @Test("A working home address connects at once")
    func homeAtOnce() async {
        let limits = PlexPatientProbe.Limits(total: Self.long, settling: Self.long, grace: Self.long, secondTryDelay: Self.short)
        let result = await connect([[Self.home, Self.remote]], [Self.home.url: .after(Self.short), Self.remote.url: .never], limits: limits)
        #expect(result.best == Self.home)
        #expect(result.seconds < Self.long)
    }

    @Test("An internet address waits a moment for home, not until the time is up")
    func remoteWaitsBriefly() async {
        let limits = PlexPatientProbe.Limits(total: Self.long, settling: Self.short, grace: Self.short, secondTryDelay: Self.short)
        let result = await connect([[Self.home, Self.remote]], [Self.home.url: .never, Self.remote.url: .after(Self.short)], limits: limits)
        #expect(result.best == Self.remote)
        #expect(result.seconds < Self.long)
    }

    @Test("Home still wins when both answer late")
    func lateHomeWins() async {
        let limits = PlexPatientProbe.Limits(total: Self.long, settling: .zero, grace: Self.long, secondTryDelay: Self.short)
        let result = await connect([[Self.home, Self.remote]], [Self.home.url: .after(1), Self.remote.url: .after(0.5)], limits: limits)
        #expect(result.best == Self.home)
    }

    @Test("Away from home, the internet address doesn't wait for home ones")
    func awayUsesRemoteAtOnce() async {
        let limits = PlexPatientProbe.Limits(total: Self.long, settling: Self.long, grace: Self.long, secondTryDelay: Self.short)
        let result = await connect([[Self.remote], [Self.home]], [Self.home.url: .never, Self.remote.url: .after(Self.short)], limits: limits)
        #expect(result.best == Self.remote)
        #expect(result.seconds < Self.long)
    }

    @Test("An address that refuses at first is asked again")
    func refusalGetsASecondTry() async {
        let limits = PlexPatientProbe.Limits(total: Self.long, settling: Self.long, grace: Self.long, secondTryDelay: Self.short)
        #expect(await connect([[Self.home]], [Self.home.url: .refuses(times: 1)], limits: limits).best == Self.home)
    }

    @Test("A server that refuses everywhere is reported without waiting out the time")
    func refusedEverywhere() async {
        let limits = PlexPatientProbe.Limits(total: Self.long, settling: Self.long, grace: Self.long, secondTryDelay: Self.short)
        let result = await connect([[Self.home, Self.remote]], [Self.home.url: .refuses(times: 9), Self.remote.url: .refuses(times: 9)], limits: limits)
        #expect(result.best == nil)
        #expect(result.seconds < Self.long)
    }

    @Test("A server that never answers is given up on when the time is up")
    func neverAnswers() async {
        let limits = PlexPatientProbe.Limits(total: 0.2, settling: Self.short, grace: Self.short, secondTryDelay: Self.short)
        #expect(await connect([[Self.home], [Self.remote]], [:], limits: limits).best == nil)
    }
}
