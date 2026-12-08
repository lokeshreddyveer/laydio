import Foundation

struct SpotifyLink: Equatable, Sendable {
    enum Kind: String, Sendable { case playlist, album, track, artist }
    var kind: Kind
    var id: String

    /// Accepts open.spotify.com links (with `?si=`, a locale prefix, `/embed/`, the old `/user/<name>/playlist/<id>`, no scheme), play.spotify.com and `spotify:<kind>:<id>`.
    /// The kind is the first known word and the id the next segment. Show and episode links, other hosts and empty ids are not Spotify links.
    static func parse(_ raw: String) -> SpotifyLink? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if let whole = parseToken(text) { return whole }
        // Share text ("Listen to X on Spotify https://open.spotify.com/track/...") and angle brackets or trailing punctuation around a link.
        let junk = CharacterSet(charactersIn: "<>()[]\"'.,;!?")
        for word in text.components(separatedBy: .whitespacesAndNewlines) {
            let w = word.trimmingCharacters(in: junk)
            let lower = w.lowercased()
            guard lower.hasPrefix("spotify:") || lower.contains("spotify.com/") else { continue }
            if let l = parseToken(w) { return l }
        }
        return nil
    }

    private static func parseToken(_ text: String) -> SpotifyLink? {
        func valid(_ id: String) -> Bool { (1...64).contains(id.count) && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } }
        if text.lowercased().hasPrefix("spotify:") {
            let parts = text.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
            // "spotify:user:<name>:playlist:<id>" is the older playlist form: the kind is the first known word.
            guard let i = parts.indices.dropFirst().first(where: { Kind(rawValue: parts[$0].lowercased()) != nil }), i + 1 < parts.count,
                  let k = Kind(rawValue: parts[i].lowercased()), valid(parts[i + 1]) else { return nil }
            return SpotifyLink(kind: k, id: parts[i + 1])
        }
        let withScheme = text.contains("://") ? text : "https://" + text
        guard let comps = URLComponents(string: withScheme), let host = comps.host?.lowercased(),
              host == "open.spotify.com" || host == "play.spotify.com" || host == "embed.spotify.com" else { return nil }
        let segs = comps.path.split(separator: "/").map(String.init)
        for (i, s) in segs.enumerated() {
            if let k = Kind(rawValue: s.lowercased()) {
                guard i + 1 < segs.count, valid(segs[i + 1]) else { return nil }
                return SpotifyLink(kind: k, id: segs[i + 1])
            }
        }
        return nil
    }

    var canonicalURL: String { "https://open.spotify.com/\(kind.rawValue)/\(id)" }
}
