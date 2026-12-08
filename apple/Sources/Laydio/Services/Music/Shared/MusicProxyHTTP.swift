import Foundation

enum MusicProxyHTTP {
    /// Parses the request head (everything before the blank line). Returns nil for anything that is not a plain HTTP/1.x request line.
    static func parse(_ head: String) -> MusicProxyRequest? {
        let lines = head.components(separatedBy: "\r\n")
        guard let first = lines.first else { return nil }
        let parts = first.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count == 3, parts[2].hasPrefix("HTTP/1.") else { return nil }
        var range: MusicByteRange?
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            if line[..<colon].lowercased() == "range" {
                range = parseRange(String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces))
            }
        }
        return MusicProxyRequest(method: String(parts[0]).uppercased(), path: String(parts[1]), range: range)
    }

    /// "bytes=0-99", "bytes=100-", "bytes=0-" and the suffix form "bytes=-500" are understood. With several ranges only the first is used.
    /// Anything unusable returns nil and the whole file is served, which every client accepts.
    static func parseRange(_ value: String) -> MusicByteRange? {
        guard value.lowercased().hasPrefix("bytes=") else { return nil }
        var spec = value.dropFirst(6)
        if let comma = spec.firstIndex(of: ",") { spec = spec[..<comma] }
        spec = spec.drop(while: { $0 == " " })
        guard let dash = spec.firstIndex(of: "-") else { return nil }
        if dash == spec.startIndex {
            guard let n = Int64(spec[spec.index(after: dash)...]), n > 0 else { return nil }
            return MusicByteRange(start: 0, end: nil, suffix: n)
        }
        guard let start = Int64(spec[..<dash]), start >= 0 else { return nil }
        let tail = spec[spec.index(after: dash)...]
        if tail.isEmpty { return MusicByteRange(start: start, end: nil) }
        guard let end = Int64(tail), end >= start else { return nil }
        return MusicByteRange(start: start, end: end)
    }

    /// The absolute first and last byte to send for a request against a file of `total` bytes, or nil when the range starts past the end.
    static func resolve(_ range: MusicByteRange?, total: Int64) -> (start: Int64, end: Int64)? {
        guard total > 0 else { return nil }
        guard let r = range else { return (0, total - 1) }
        if let n = r.suffix { return (max(0, total - n), total - 1) }
        guard r.start < total else { return nil }
        return (r.start, min(r.end ?? (total - 1), total - 1))
    }

    /// "/<token>/<id>.<ext>?x" gives "<id>", but only when the token matches exactly.
    static func registrationID(path: String, token: String) -> String? {
        let clean = path.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? path
        let prefix = "/" + token + "/"
        guard clean.hasPrefix(prefix) else { return nil }
        let rest = String(clean.dropFirst(prefix.count))
        let id = (rest as NSString).deletingPathExtension
        guard !id.isEmpty, !id.contains("/") else { return nil }
        return id
    }

    /// Upstream "Content-Range: bytes 100-199/1000" gives (100, 199, 1000); total is nil for "*".
    static func parseContentRange(_ value: String) -> (start: Int64, end: Int64, total: Int64?)? {
        let v = value.trimmingCharacters(in: .whitespaces)
        guard v.lowercased().hasPrefix("bytes ") else { return nil }
        let spec = v.dropFirst(6)
        let halves = spec.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
        guard halves.count == 2 else { return nil }
        let ends = halves[0].split(separator: "-")
        guard ends.count == 2, let s = Int64(ends[0]), let e = Int64(ends[1]) else { return nil }
        return (s, e, Int64(halves[1]))
    }

    static func head(status: Int, reason: String, contentType: String? = nil, length: Int64? = nil, contentRange: String? = nil) -> Data {
        var s = "HTTP/1.1 \(status) \(reason)\r\nAccept-Ranges: bytes\r\nConnection: close\r\nCache-Control: no-store\r\n"
        if let contentType { s += "Content-Type: \(contentType)\r\n" }
        if let length { s += "Content-Length: \(length)\r\n" }
        if let contentRange { s += "Content-Range: \(contentRange)\r\n" }
        return Data((s + "\r\n").utf8)
    }

    static func mime(forExtension ext: String) -> String {
        switch ext.lowercased() {
        case "mp3": "audio/mpeg"
        case "m4a", "mp4", "aac": "audio/mp4"
        case "flac": "audio/flac"
        case "ogg", "opus": "audio/ogg"
        case "wav": "audio/wav"
        case "webm": "audio/webm"
        default: "application/octet-stream"
        }
    }
}
