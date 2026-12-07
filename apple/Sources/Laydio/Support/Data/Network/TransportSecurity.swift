import Foundation

/// Laydio keeps App Transport Security on: plain `http://` is allowed only for media played by AVFoundation (radio and podcast streams) and for
/// local servers (an IP address, a `.local` name or a bare host name, which the system never holds to HTTPS). Every other request goes out
/// over HTTPS: a plain address for a public host (an old podcast feed, a station logo, a redirect) is asked for at its `https://` address,
/// which almost every server also answers, instead of being refused by the system.
enum TransportSecurity {
    /// A host the system lets through on plain HTTP: an IP address, `localhost`, a `.local` name, or a name without a dot.
    static func isLocal(host rawHost: String) -> Bool {
        var h = rawHost.lowercased()
        if h.hasPrefix("[") && h.hasSuffix("]") { h = String(h.dropFirst().dropLast()) }
        if h.hasSuffix(".") { h.removeLast() }
        if h.isEmpty || h == "localhost" || h.hasSuffix(".local") || !h.contains(".") { return true }
        if h.contains(":") { return true }  // IPv6 literal
        let parts = h.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts.allSatisfy { p in !p.isEmpty && p.count <= 3 && p.allSatisfy(\.isASCII) && p.allSatisfy(\.isNumber) }
    }

    /// The address as it will be requested: `http://` to a public host becomes `https://` (an explicit port 80 is dropped with it).
    static func secured(_ url: URL) -> URL {
        guard url.scheme?.lowercased() == "http", let host = url.host, !isLocal(host: host),
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        parts.scheme = "https"
        if parts.port == 80 { parts.port = nil }
        return parts.url ?? url
    }

    static func secured(_ request: URLRequest) -> URLRequest {
        guard let url = request.url else { return request }
        let s = secured(url)
        guard s != url else { return request }
        var r = request
        r.url = s
        return r
    }
}
