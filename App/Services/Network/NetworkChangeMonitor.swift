import RetroGuideKit

extension NetworkChangeMonitor {
    convenience init() {
        self.init(queueLabel: "\(AppIdentity.bundleIdentifier).network")
    }
}
