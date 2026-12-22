import Foundation
import Testing
@testable import RetroGuideKit

/// Waiting for the viewer to approve a Plex link code, as plex.tv really answers.
@Suite("Plex sign-in waits through lost connections and notices expired codes", .serialized)
struct PlexLinkApprovalTests {
    private static let identity = PlexClientIdentity(clientIdentifier: "fixture", product: "RetroGuide.TV", version: "1",
                                                     platform: "Test", platformVersion: "1", device: "Test", deviceName: "Test")
    private static let pollInterval: Duration = .milliseconds(1)

    /// Requests a code, then waits for its approval while plex.tv gives `answers` in turn.
    private func approval(
        after answers: [PinProtocol.Answer],
        expiresIn: Int = 900,
        onReachable: @Sendable (Bool) async -> Void = { _ in }
    ) async throws -> String? {
        PinProtocol.script.reset(expiresIn: expiresIn, answers: answers)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PinProtocol.self]
        let service = PlexAccountService(identity: Self.identity, http: HTTPClient(session: URLSession(configuration: configuration)))
        return try await service.waitForApproval(of: service.createLinkCode(), pollInterval: Self.pollInterval, onReachable: onReachable)
    }

    @Test("Approval is noticed after connections were lost in the background")
    func survivesLostConnections() async throws {
        #expect(try await approval(after: [.lost(.networkConnectionLost), .waiting, .lost(.timedOut), .approved]) == "account-token")
    }

    @Test("Trouble at plex.tv, or a page from a Wi-Fi sign-in, doesn't end the wait")
    func survivesBadReplies() async throws {
        #expect(try await approval(after: [.trouble(502), .page, .trouble(503), .approved]) == "account-token")
    }

    @Test("A connection that stays lost is reported, and so is its return")
    func reportsReachability() async throws {
        let reports = Reports()
        let token = try await approval(
            after: [.lost(.timedOut), .waiting, .lost(.notConnectedToInternet), .page, .trouble(502), .trouble(502), .waiting, .approved]
        ) { await reports.add($0) }
        #expect(token == "account-token")
        #expect(await reports.all == [false, true])
    }

    private actor Reports {
        private(set) var all: [Bool] = []
        func add(_ isReachable: Bool) { all.append(isReachable) }
    }

    @Test("A code plex.tv no longer knows asks for a new one instead of failing")
    func expired() async throws {
        #expect(try await approval(after: [.waiting, .gone]) == nil)
    }

    @Test("A code past its lifetime is checked once more, then renewed")
    func renewedAtEndOfLifetime() async throws {
        #expect(try await approval(after: [.approved], expiresIn: 1) == "account-token")
        #expect(try await approval(after: [.waiting, .approved], expiresIn: 1) == nil)
    }

    @Test("An answer that isn't about the code is still reported")
    func otherFailures() async {
        await #expect(throws: HTTPError.unauthorized) { try await approval(after: [.refused]) }
    }
}

private final class PinProtocol: URLProtocol, @unchecked Sendable {
    enum Answer {
        case waiting, approved, gone, refused
        /// A web page where the answer should be.
        case page
        case trouble(Int)
        case lost(URLError.Code)
    }

    final class Script: @unchecked Sendable {
        private let lock = NSLock()
        private var answers: [Answer] = []
        private var lifetime = 0
        var expiresIn: Int { lock.withLock { lifetime } }
        func reset(expiresIn: Int, answers: [Answer]) {
            lock.withLock { (lifetime, self.answers) = (expiresIn, answers) }
        }
        /// The next answer; the last one repeats.
        func next() -> Answer { lock.withLock { answers.count > 1 ? answers.removeFirst() : answers[0] } }
    }

    static let script = Script()
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard request.httpMethod != "POST" else { return answer(status: 201, token: nil) }
        switch Self.script.next() {
        case .waiting: answer(status: 200, token: nil)
        case .approved: answer(status: 200, token: "account-token")
        case .gone: answer(status: 404, token: nil)
        case .refused: answer(status: 401, token: nil)
        case .page: send(status: 200, body: "<html></html>")
        case let .trouble(status): send(status: status, body: "")
        case let .lost(code): client?.urlProtocol(self, didFailWithError: URLError(code))
        }
    }

    private func answer(status: Int, token: String?) {
        let authToken = token.map { "\"\($0)\"" } ?? "null"
        let body = #"{"id":7,"code":"ABCD","authToken":\#(authToken),"expiresIn":\#(Self.script.expiresIn)}"#
        send(status: status, body: body)
    }

    private func send(status: Int, body: String) {
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
