import Darwin
import Foundation

/// A discovery reply is only a hint. Verify the sender locally, then let
/// the normal HTTPS and local HTTP consent flow verify the server.
enum JellyfinBroadcast {
    private enum ProtocolSettings {
        static let port = UInt16(7359)
        static let question = Array("Who is JellyfinServer?".utf8)
        // A local reply is a small JSON object. Ignore incomplete replies.
        static let responseBytes = 8_192
        static let collectionTime: Duration = .seconds(1)
        static let readInterval: Duration = .milliseconds(40)
    }

    private struct Reply: Decodable {
        let address: String
        let id: String

        enum CodingKeys: String, CodingKey {
            case address = "Address"
            case id = "Id"
        }
    }

    static func candidate(_ data: Data, sender: String) -> URL? {
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data), !reply.id.isEmpty,
              var url = URLComponents(string: reply.address),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              url.user == nil, url.password == nil, url.host == sender,
              url.query == nil, url.fragment == nil,
              let port = url.port, UInt16(exactly: port) != nil, port > 0,
              !url.path.contains("..") else { return nil }
        url.scheme = JellyfinAPI.secureScheme
        return url.url
    }

    static func destinations() async -> Set<URL> {
        // Physical iOS devices require the multicast capability. The normal
        // HTTPS search also works with the standard iOS provisioning profile.
        #if os(iOS) && !targetEnvironment(simulator) && !targetEnvironment(macCatalyst)
        return []
        #else
        let socket = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard socket >= 0 else { return [] }
        defer { Darwin.close(socket) }
        var enabled: Int32 = 1
        guard setsockopt(socket, SOL_SOCKET, SO_BROADCAST, &enabled, socklen_t(MemoryLayout.size(ofValue: enabled))) == 0,
              fcntl(socket, F_SETFL, O_NONBLOCK) == 0 else { return [] }
        var target = sockaddr_in()
        target.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        target.sin_family = sa_family_t(AF_INET)
        target.sin_port = ProtocolSettings.port.bigEndian
        target.sin_addr.s_addr = INADDR_BROADCAST
        let sent = withUnsafePointer(to: &target) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { destination in
                ProtocolSettings.question.withUnsafeBytes { buffer in
                    sendto(socket, buffer.baseAddress, buffer.count, 0, destination, socklen_t(destination.pointee.sa_len))
                }
            }
        }
        guard sent == ProtocolSettings.question.count else { return [] }
        return await collect(from: socket)
        #endif
    }

    private static func collect(from socket: Int32) async -> Set<URL> {
        var urls = Set<URL>()
        var bytes = [UInt8](repeating: 0, count: ProtocolSettings.responseBytes)
        let end = ContinuousClock.now + ProtocolSettings.collectionTime
        while !Task.isCancelled, ContinuousClock.now < end {
            var from = sockaddr_in()
            var size = socklen_t(MemoryLayout<sockaddr_in>.size)
            let count = withUnsafeMutablePointer(to: &from) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sender in
                    bytes.withUnsafeMutableBytes { recvfrom(socket, $0.baseAddress, $0.count, 0, sender, &size) }
                }
            }
            if count < 0 {
                guard errno == EAGAIN || errno == EWOULDBLOCK else { break }
                try? await Task.sleep(for: ProtocolSettings.readInterval)
                continue
            }
            let address = UInt32(bigEndian: from.sin_addr.s_addr)
            guard NetworkLocation.isPrivateIPv4(address),
                  let url = candidate(Data(bytes.prefix(count)), sender: LocalInterfaces.dotted(address)) else { continue }
            urls.insert(url)
        }
        return urls
    }
}
