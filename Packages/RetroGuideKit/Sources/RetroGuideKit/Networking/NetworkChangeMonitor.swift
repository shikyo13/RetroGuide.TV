import Foundation
import Network

/// Minimal seam over `NWPathMonitor` so restart behavior can be unit-tested
/// without toggling real system network interfaces.
protocol NetworkPathMonitoring: AnyObject, Sendable {
    func start(queue: DispatchQueue, onUpdate: @escaping @Sendable (String) -> Void)
    func cancel()
}

private final class SystemPathMonitor: NetworkPathMonitoring, @unchecked Sendable {
    private let monitor = NWPathMonitor()

    func start(queue: DispatchQueue, onUpdate: @escaping @Sendable (String) -> Void) {
        monitor.pathUpdateHandler = { path in
            onUpdate(Self.signature(of: path))
        }
        monitor.start(queue: queue)
    }

    func cancel() {
        monitor.pathUpdateHandler = nil
        monitor.cancel()
    }

    /// What identifies "a network" here: whether it's usable and which interfaces carry it.
    private static func signature(of path: NWPath) -> String {
        let interfaces = path.availableInterfaces.map { "\($0.type)-\($0.name)" }.joined(separator: ",")
        return "\(path.status)|\(interfaces)"
    }
}

/// Reports when the device joins a different network (leaving home Wi-Fi,
/// switching to cellular, coming back), so server addresses can be re-checked
/// before playback has a chance to fail.
@MainActor
public final class NetworkChangeMonitor {
    private let queue: DispatchQueue
    private let makeMonitor: () -> any NetworkPathMonitoring
    private var monitor: (any NetworkPathMonitoring)?
    private var lastSignature: String?

    public convenience init(queueLabel: String) {
        self.init(queueLabel: queueLabel, makeMonitor: { SystemPathMonitor() })
    }

    init(queueLabel: String = "network", makeMonitor: @escaping () -> any NetworkPathMonitoring) {
        self.queue = DispatchQueue(label: queueLabel)
        self.makeMonitor = makeMonitor
    }

    /// Calls `onChange` on the main actor whenever the network changes (not for
    /// the first report at start-up).
    public func start(onChange: @escaping @MainActor () -> Void) {
        guard monitor == nil else { return }
        let current = makeMonitor()
        monitor = current
        lastSignature = nil
        current.start(queue: queue) { [weak self, weak current] signature in
            Task { @MainActor in
                guard let self, let current, self.monitor === current else { return }
                let previous = self.lastSignature
                // The callback may synchronously stop and restart monitoring.
                self.lastSignature = signature
                guard let previous, previous != signature else { return }
                onChange()
            }
        }
    }

    public func stop() {
        monitor?.cancel()
        monitor = nil
        lastSignature = nil
    }
}
