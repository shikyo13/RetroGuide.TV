import Foundation
import Testing
@testable import RetroGuideKit

/// A saved address can come to belong to something else: another server, or any
/// web page. The reachability check must notice, and must not hand it the token.
@Suite("Server checks confirm who answers before sending credentials", .serialized)
struct ServerIdentityProbeTests {
    private static let identity = PlexClientIdentity(clientIdentifier: "fixture", product: "RetroGuide.TV", version: "1",
                                                     platform: "Test", platformVersion: "1", device: "Test", deviceName: "Test")

    private func plex(at host: String) -> PlexServerClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [IdentityProtocol.self]
        return PlexServerClient(serverID: "server-1", baseURL: URL(string: "https://\(host):32400")!, token: "secret-token",
                                identity: Self.identity, http: HTTPClient(session: URLSession(configuration: configuration)))
    }

    @Test func plexAnswersOnlyForItself() async {
        IdentityProtocol.log.reset()
        #expect(await plex(at: "right.example").isReachable())
        #expect(await !plex(at: "other.example").isReachable())
        #expect(await !plex(at: "html.example").isReachable())
        #expect(IdentityProtocol.log.sawToken == false)
    }

    /// Resolves a Plex server whose only address is `host`.
    private func resolve(_ host: String, patiently: Bool) async throws -> URL {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [IdentityProtocol.self]
        let resolver = PlexConnectionResolver(identity: Self.identity, session: URLSession(configuration: configuration))
        let address = PlexConnectionCandidate(url: URL(string: "https://\(host):32400")!, isLocal: false, isRelay: false)
        let server = PlexServerCandidate(id: "server-1", name: "Server", isOwned: true, accessToken: "secret-token", connections: [address])
        return try await resolver.resolveConnection(server, patiently: patiently).url
    }

    @Test("A server too slow for the quick check still connects for someone who waits")
    func slowServerConnectsPatiently() async throws {
        IdentityProtocol.log.reset()
        #expect(try await resolve("slow.example", patiently: true).host() == "slow.example")
        await #expect(throws: PlexConnectionError.self) { try await resolve("slow.example", patiently: false) }
        #expect(IdentityProtocol.log.sawToken == false)
    }

    @Test("Waiting longer still refuses a different server")
    func patienceChecksIdentity() async {
        IdentityProtocol.log.reset()
        await #expect(throws: PlexConnectionError.self) { try await resolve("other.example", patiently: true) }
        #expect(IdentityProtocol.log.sawToken == false)
    }
}

private final class IdentityProtocol: URLProtocol, @unchecked Sendable {
    final class Log: @unchecked Sendable {
        private let lock = NSLock()
        private var token = false
        var sawToken: Bool { lock.withLock { token } }
        func reset() { lock.withLock { token = false } }
        func record(_ request: URLRequest) {
            let sent = request.value(forHTTPHeaderField: "X-Plex-Token") != nil || (request.url?.query ?? "").contains("secret-token")
            lock.withLock { token = token || sent }
        }
    }
    static let log = Log()
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.log.record(request)
        let host = request.url?.host ?? ""
        // Answers too late for the first, quick check.
        if host == "slow.example", request.timeoutInterval <= PlexAPI.Defaults.probeTimeout {
            client?.urlProtocol(self, didFailWithError: URLError(.timedOut))
            return
        }
        let (type, body): (String, String) = switch host {
        case "right.example", "slow.example": ("application/json", #"{"MediaContainer":{"machineIdentifier":"server-1"}}"#)
        case "other.example": ("application/json", #"{"MediaContainer":{"machineIdentifier":"server-2"}}"#)
        default: ("text/html", "<html><body>Welcome</body></html>")
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": type])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
