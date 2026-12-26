import Foundation
import Testing
@testable import RetroGuideKit

private final class FakePathMonitor: NetworkPathMonitoring, @unchecked Sendable {
    private let lock = NSLock()
    private var _started = false
    private var _cancelled = false
    private var handler: (@Sendable (String) -> Void)?

    var started: Bool { lock.withLock { _started } }
    var cancelled: Bool { lock.withLock { _cancelled } }

    func start(queue: DispatchQueue, onUpdate: @escaping @Sendable (String) -> Void) {
        lock.withLock {
            // Matches NWPathMonitor: a cancelled monitor cannot start again.
            guard !_cancelled else { return }
            _started = true
            handler = onUpdate
        }
    }

    func cancel() {
        lock.withLock {
            _cancelled = true
        }
    }

    func emit(_ signature: String) {
        let current = lock.withLock { handler }
        current?(signature)
    }
}

@MainActor
struct NetworkChangeMonitorTests {
    @Test("Restarting after stop creates a new monitor and notices network changes")
    func restartsWithFreshMonitorAfterStop() async {
        var created: [FakePathMonitor] = []
        let monitor = NetworkChangeMonitor(queueLabel: "test.network") {
            let fake = FakePathMonitor()
            created.append(fake)
            return fake
        }

        var changes = 0
        monitor.start { changes += 1 }
        #expect(created.count == 1)
        let first = created[0]
        #expect(first.started)

        // First report sets the baseline without firing onChange.
        first.emit("satisfied|wifi-en0")
        await Task.yield()
        #expect(changes == 0)

        // Switching networks fires onChange.
        first.emit("satisfied|cellular-pdp_ip0")
        await Task.yield()
        #expect(changes == 1)

        // Sign out or cancel startup stops the monitor.
        monitor.stop()
        #expect(first.cancelled)

        // A late callback from the cancelled monitor must be ignored.
        first.emit("satisfied|wifi-en0")
        await Task.yield()
        #expect(changes == 1)

        // Signing back in starts monitoring again with a fresh monitor.
        monitor.start { changes += 1 }
        #expect(created.count == 2)
        guard created.count == 2 else { return }
        let second = created[1]
        #expect(second.started)
        #expect(!second.cancelled)

        // Late callback from the first monitor after restart must still be ignored.
        first.emit("unsatisfied|")
        await Task.yield()
        #expect(changes == 1)

        // New monitor sets a fresh baseline, then reports subsequent changes.
        second.emit("satisfied|wifi-en0")
        await Task.yield()
        #expect(changes == 1)

        second.emit("satisfied|cellular-pdp_ip0")
        await Task.yield()
        #expect(changes == 2)
    }

    @Test("A restart inside a callback establishes its own baseline")
    func restartsInsideCallback() async throws {
        let first = FakePathMonitor()
        let second = FakePathMonitor()
        var paths = [first, second]
        let monitor = NetworkChangeMonitor { paths.removeFirst() }
        var changes = 0
        monitor.start {
            monitor.stop()
            monitor.start { changes += 1 }
        }
        first.emit("wifi")
        await Task.yield()
        first.emit("cellular")
        await Task.yield()
        try #require(second.started)
        second.emit("wifi")
        await Task.yield()
        #expect(changes == 0)
        second.emit("offline")
        await Task.yield()
        #expect(changes == 1)
        monitor.stop()
    }

    @Test("Repeated start while active reuses the monitor and repeated stop is safe")
    func idempotentStartAndStop() {
        var created: [FakePathMonitor] = []
        let monitor = NetworkChangeMonitor(queueLabel: "test.network") {
            let fake = FakePathMonitor()
            created.append(fake)
            return fake
        }

        monitor.stop()
        #expect(created.isEmpty)

        monitor.start {}
        monitor.start {}
        #expect(created.count == 1)

        monitor.stop()
        monitor.stop()
        #expect(created[0].cancelled)
    }
}
