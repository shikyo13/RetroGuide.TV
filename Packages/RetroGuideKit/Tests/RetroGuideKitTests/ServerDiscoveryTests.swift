import Foundation
import Testing
@testable import RetroGuideKit

@Suite("Server discovery")
struct ServerDiscoveryTests {
    @Test("Owned and shared servers survive filtering, rejected entries explain why")
    func plexResources() throws {
        let response = #"""
        [
          {"name":"TV","clientIdentifier":"client","provides":"player"},
          {"name":"Home","clientIdentifier":"home","provides":"server","owned":true,"accessToken":"sample","connections":[{"uri":"https://home.invalid","local":true,"relay":false}]},
          {"name":"Movies","clientIdentifier":"other","provides":"player, server","owned":false,"accessToken":"sample","connections":[{"uri":"https://shared.invalid","local":false,"relay":false}]},
          {"name":"Offline","clientIdentifier":"offline","provides":"server","accessToken":"sample","connections":[{"uri":"invalid","local":false,"relay":false}]},
          {"name":"Pending","clientIdentifier":"pending","provides":"server","accessToken":" ","connections":[{"uri":"https://pending.invalid","local":false,"relay":false}]}
        ]
        """#
        let resources = try JSONDecoder().decode([PlexResource].self, from: Data(response.utf8))
        let result = PlexAccountService.listing(from: resources)
        #expect(result.servers.map(\.id) == ["home", "other"])
        #expect(result.issues == [.missingAddress, .missingAccess])
        #expect(PlexAccountService.listing(from: [resources[0]]).issues == [.accountEmpty])
        #expect(PlexAccountService.listing(from: [resources[3]]).issues == [.missingAddress])
        #expect(PlexAccountService.listing(from: [resources[4]]).issues == [.missingAccess])
    }

    @Test("Local discovery preserves a nonstandard port and base path but never redirects to a different host")
    func jellyfinAdvertisement() throws {
        let reply = Data(#"{"Address":"http://192.168.1.3:8123/media","Id":"server"}"#.utf8)
        let url = try #require(JellyfinBroadcast.candidate(reply, sender: "192.168.1.3"))
        #expect(url.absoluteString == "https://192.168.1.3:8123/media")
        #expect(JellyfinAddress.plainHTTP(from: JellyfinDiscovery.address(for: url))?.absoluteString == "http://192.168.1.3:8123/media")
        #expect(JellyfinBroadcast.candidate(reply, sender: "192.168.1.5") == nil)
        #expect(JellyfinBroadcast.candidate(Data("{}".utf8), sender: "192.168.1.3") == nil)
    }

    @Test("A missing local network, a failed search, and certificate warnings are distinct")
    func localNetwork() {
        var scan = JellyfinScan()
        #expect(scan.problem == .jellyfinFoundNone)
        scan.hasLocalNetwork = false
        #expect(scan.problem == .jellyfinNoLocalNetwork)
        #expect(JellyfinScan(untrusted: ["home"]).problem == .jellyfinFoundUntrusted)
        #expect(JellyfinScan(notSecure: ["home"]).problem == .jellyfinFoundNotSecure)
    }
}
