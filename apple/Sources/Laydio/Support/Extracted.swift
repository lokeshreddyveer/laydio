import Foundation
#if canImport(SwiftUI)
import SwiftUI
#endif
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

// Small pieces taken from larger Laydio files whose remaining code is IPTV-only. Each is copied unchanged from the file named in its comment.

/// From Laydio `Services/MetadataMatchService.swift`: the TMDB attribution line shown in Settings and on film credits.
enum MetadataMatchService {
    static let attribution = "This product uses the TMDB API but is not endorsed or certified by TMDB."
    /// A v4 read-access token (a JWT, or any long token) goes in a header; a v3 key (32 hex) only in the query.
    static func isBearerToken(_ key: String) -> Bool { key.hasPrefix("eyJ") || key.count > 40 }
}

/// From Laydio `Services/GlobalSearchService.swift`: the ranking every global-search section shares.
enum GlobalSearchService {
    static func score(title: String, query: String, position: Int) -> Double {
        let q = MetadataNormalizer.normalize(query), t = MetadataNormalizer.normalize(title)
        guard !q.isEmpty else { return 0 }
        let bonus = max(0, 9 - Double(position) * 0.01)
        if t == q { return 1000 + bonus }
        if t.hasPrefix(q) { return 800 + bonus }
        let words = t.split(separator: " ")
        if words.contains(where: { $0.hasPrefix(q) }) || q.split(separator: " ").allSatisfy({ w in words.contains { $0.hasPrefix(w) } }) { return 600 + bonus }
        if t.contains(q) { return 400 + bonus }
        return 100 + bonus
    }
}

/// From Laydio `DesignSystem/Components/Cards/Cards.swift`: a stable hue per title for artwork that has not arrived.
enum PosterTint {
    /// Stable hue (0…360) derived from a title, so a missing poster always gets the same quiet colour.
    static func hue(for title: String) -> Double {
        var h: UInt64 = 1469598103934665603
        for b in title.lowercased().utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return Double(h % 360)
    }

#if canImport(SwiftUI)
    static func color(hue: Double, saturation: Double, lightness: Double) -> Color {
        // HSL → HSB
        let v = lightness + saturation * min(lightness, 1 - lightness)
        let s = v == 0 ? 0 : 2 * (1 - lightness / v)
        return Color(hue: hue / 360, saturation: s, brightness: v)
    }
#endif
}

/// From Laydio `Data/Network/SourceHeaders.swift`: the rules the redirect policy uses to drop credential-bearing headers when a request leaves its host.
enum SourceHeaders {
    /// Headers that could carry a login.
    static let blocked: Set<String> = ["authorization", "cookie", "proxy-authorization", "host", "content-length", "connection", "transfer-encoding"]

    /// A header whose name says it carries a secret (X-Api-Key, X-Auth, …).
    static func looksSecret(_ name: String) -> Bool {
        let n = name.lowercased()
        return ["token", "key", "auth", "secret", "password", "passwd", "credential", "session", "bearer", "signature", "sid"].contains { n.contains($0) }
    }
}

/// From Laydio `Data/Indexing/MetadataNormalizer.swift`: the search folding the shared ranking uses. The rest of that file cleans TV channel names.
enum MetadataNormalizer {
    /// "Café  Zürich+ HD" -> "cafe zurich plus hd"
    static func normalize(_ s: String) -> String {
        let folded = s.replacingOccurrences(of: "+", with: " plus ")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        return folded.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ")
    }
}

extension MetadataNormalizer {
    /// From the same file: trims, collapses whitespace and strips control characters.
    static func cleanDisplay(_ s: String) -> String {
        let noControl = String(s.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) })
        return noControl.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
    }
}

/// From Laydio `Services/LocalMedia.swift`: the stable id a podcast episode's resume position is kept under. The rest of that file is about video files.
enum LocalMedia {
    /// The same file gets the same id every time, so its resume position is remembered.
    static func itemID(_ key: String) -> String {
        "local:" + SHA256.hash(data: Data(key.utf8)).prefix(10).map { String(format: "%02x", $0) }.joined()
    }
}
