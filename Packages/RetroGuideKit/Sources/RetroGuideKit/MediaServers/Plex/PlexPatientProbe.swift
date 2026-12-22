import Foundation

/// Finds a server's address for someone who is waiting to connect.
///
/// Every address is asked at once and keeps its chance until the time is up, so
/// one slow lookup doesn't end setup. An address that fails early is asked once
/// more. The best answer so far is used as soon as nothing better is likely.
struct PlexPatientProbe: Sendable {
    struct Limits: Sendable {
        /// The longest anyone waits.
        var total = PlexAPI.Defaults.patientProbeTimeout
        /// How long a good answer waits for a better address, from the start.
        var settling = PlexAPI.Defaults.probeTimeout
        /// The same for an answer that comes after that: the others are often right behind it.
        var grace = PlexAPI.Defaults.lateAnswerGrace
        /// Pause before asking a failed address again.
        var secondTryDelay = PlexAPI.Defaults.secondTryDelay
    }

    private enum Event {
        case answer(PlexConnectionCandidate, verified: Bool)
        case settled
        case graceEnded
    }

    var limits = Limits()
    /// Whether the server answers at an address within so many seconds.
    let isServer: @Sendable (PlexConnectionCandidate, TimeInterval) async -> Bool

    /// The best address in `groups`, which are in order of preference.
    func bestConnection(in groups: [[PlexConnectionCandidate]]) async -> PlexConnectionCandidate? {
        await withTaskGroup(of: Event.self) { group in
            defer { group.cancelAll() }
            var round = PlexConnectionResolver.ProbeRound(groups: groups)
            for connection in groups.flatMap(\.self) {
                group.addTask { .answer(connection, verified: await answers(connection)) }
            }
            group.addTask { await pause(limits.settling); return .settled }
            var isSettled = false
            for await event in group {
                switch event {
                case let .answer(connection, verified):
                    if let best = round.record(connection, verified: verified) { return best }
                    if round.isFinished { return nil }
                    if verified, isSettled {
                        group.addTask { await pause(limits.grace); return .graceEnded }
                    }
                case .settled:
                    isSettled = true
                    if let best = round.best { return best }
                case .graceEnded:
                    return round.best
                }
            }
            return nil
        }
    }

    private func answers(_ connection: PlexConnectionCandidate) async -> Bool {
        let start = ContinuousClock.now
        if await isServer(connection, limits.total) { return true }
        let left = limits.total - limits.secondTryDelay - (ContinuousClock.now - start) / .seconds(1)
        guard left > .zero else { return false }
        await pause(limits.secondTryDelay)
        guard !Task.isCancelled else { return false }
        return await isServer(connection, left)
    }

    private func pause(_ seconds: TimeInterval) async {
        try? await Task.sleep(for: .seconds(seconds))
    }
}
