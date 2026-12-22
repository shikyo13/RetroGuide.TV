import Foundation
import RetroGuideKit

@MainActor
enum LoopbackPlaybackRelayManifest {
    /// Rewrites playlists, keys, maps, alternate tracks and segment URIs through the relay.
    ///
    /// Relative references replace long signed URLs with short names in the
    /// same directory, keeping the playlist sent to the player small.
    ///
    /// `register` is told whether the address must stay addressable for the whole stream:
    /// everything but a media playlist's segments (variant playlists, keys, maps).
    static func rewrite(_ data: Data, base: URL, register: (URL, Bool) throws -> URL) throws -> Data {
        guard let text = String(data: data, encoding: .utf8), text.hasPrefix("#EXTM3U") else {
            throw HTTPError.invalidResponse
        }
        let references = try NSRegularExpression(pattern: #"(?:[A-Z-]*URI|URL)\s*="#)
        let attributes = try NSRegularExpression(pattern: #"(?:[A-Z-]*URI|URL)="([^\"]*)""#)
        let isMaster = text.contains("#EXT-X-STREAM-INF")
        func local(_ value: String, pinned: Bool = true) throws -> String {
            guard !value.contains("{$"), let url = URL(string: value, relativeTo: base)?.absoluteURL,
                  SecureTransport.permits(url) else { throw HTTPError.secureConnectionRequired }
            return try register(url, pinned).lastPathComponent
        }
        func rewriteLine(_ raw: String) throws -> String {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { return line }
            if !line.hasPrefix("#") { return try local(line, pinned: isMaster) }
            // Dynamic steering and variable expansion can introduce unregistered destinations.
            guard !line.hasPrefix("#EXT-X-CONTENT-STEERING"), !line.hasPrefix("#EXT-X-DEFINE") else {
                throw HTTPError.invalidResponse
            }
            let wholeLine = NSRange(line.startIndex..., in: line)
            guard references.numberOfMatches(in: line, range: wholeLine) == attributes.numberOfMatches(in: line, range: wholeLine) else {
                throw HTTPError.invalidResponse
            }
            // Partial segments and preload hints come and go like segments; the rest is reused.
            let pinned = !line.hasPrefix("#EXT-X-PART") && !line.hasPrefix("#EXT-X-PRELOAD-HINT")
            var result = line
            for match in attributes.matches(in: line, range: NSRange(line.startIndex..., in: line)).reversed() {
                guard let range = Range(match.range(at: 1), in: result) else { throw HTTPError.invalidResponse }
                result.replaceSubrange(range, with: try local(String(result[range]), pinned: pinned))
            }
            return result
        }
        var output = Data()
        // Avoid allocating an array of every line in a large server playlist.
        var remaining = text[...]
        while !remaining.isEmpty {
            let end = remaining.firstIndex(where: \.isNewline) ?? remaining.endIndex
            let line = String(remaining[..<end])
            remaining = remaining[end...].dropFirst()
            let rewritten = Data((try rewriteLine(line) + "\n").utf8)
            guard output.count + rewritten.count <= LoopbackPlaybackRelay.Limits.manifestBytes else {
                throw HTTPError.invalidResponse
            }
            output.append(rewritten)
        }
        return output
    }
}
