import Foundation

enum MusicSectionGroup: Sendable { case primary, more }

extension MusicSection {
    /// The six places in the main list; everything else sits in the quiet "More" group. Nothing is removed.
    var group: MusicSectionGroup {
        switch self {
        case .home, .explore, .podcasts, .search, .library, .radio: .primary
        case .downloads, .devices, .room, .settings: .more
        }
    }

    static var primarySections: [MusicSection] { allCases.filter { $0.group == .primary } }
    static var moreSections: [MusicSection] { allCases.filter { $0.group == .more } }

    /// The word used in `laydio://music/open/<section>`.
    var linkName: String {
        switch self {
        case .home: "listen-now"
        case .explore: "explore"
        case .podcasts: "podcasts"
        case .search: "search"
        case .library: "library"
        case .radio: "radio"
        case .downloads: "downloads"
        case .devices: "devices"
        case .room: "listen-together"
        case .settings: "settings"
        }
    }

    /// A section from its link word (also the raw name, so `home` works).
    static func from(linkName name: String) -> MusicSection? {
        let n = name.lowercased()
        return allCases.first { $0.linkName == n || $0.rawValue == n } ?? (n == "listen" || n == "listennow" ? .home : legacy(n))
    }

    /// A place that no longer exists, as a saved link, a saved session or a voice command still names it. Recently Added (later Latest Releases) is gone: new releases are in Explore.
    static func legacy(_ name: String) -> MusicSection? {
        switch name.lowercased().replacingOccurrences(of: "-", with: "").replacingOccurrences(of: "_", with: "") {
        case "recentlyadded", "latestreleases", "newreleases": .explore
        default: nil
        }
    }

    /// A saved place: the section it names, or where a retired one now lives.
    static func restoring(_ raw: String) -> MusicSection? { MusicSection(rawValue: raw) ?? legacy(raw) }
}
