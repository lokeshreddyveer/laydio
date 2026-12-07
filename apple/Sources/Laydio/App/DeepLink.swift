import Foundation

/// What a `laydio://` link asks for. Links can come from a web page, a shortcut or another app, so they are parsed strictly
/// and can only open Music destinations (`MusicDeepLinks` reads them).
enum DeepLink: Equatable {
    case music(MusicLinkTarget)

    static let scheme = "laydio"

    /// laydio://music/…
    static func parse(_ url: URL) -> DeepLink? {
        guard url.scheme?.lowercased() == scheme else { return nil }
        return MusicDeepLinks.parse(url).map { .music($0) }
    }
}
