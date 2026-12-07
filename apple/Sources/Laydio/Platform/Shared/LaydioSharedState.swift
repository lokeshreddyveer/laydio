import Foundation

// What the app tells its widgets, its Live Activity and the Apple Watch app. These files compile into the app and into the extensions, so they use nothing but Foundation.
// The app writes; the others only read. Nothing here leaves the person's own devices.

enum LaydioShared {
    /// The App Group the app and its widgets share.
    static let groupID = "group.com.laydio.music"
    static var directory: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID) }
}

/// The song in the player, as the widgets and the watch show it.
struct LaydioNowPlayingSnapshot: Codable, Equatable, Sendable {
    var hasTrack = false
    var trackID = ""
    var title = ""
    var artist = ""
    var album = ""
    var isPlaying = false
    var liked = false
    /// Seconds into the song when `stamp` was taken; a view adds the time since while it plays.
    var position: Double = 0
    var duration: Double = 0
    var stamp: Double = 0

    static let empty = LaydioNowPlayingSnapshot()

    /// Where the song is now, for a view that draws it later than the app wrote it.
    func livePosition(at now: Date = Date()) -> Double {
        guard isPlaying else { return position }
        let p = position + max(0, now.timeIntervalSince1970 - stamp)
        return duration > 0 ? min(p, duration) : p
    }
}

/// A button on the Quick Play widget and the watch: a playlist, the liked songs, a radio.
struct LaydioQuickItem: Codable, Equatable, Sendable, Identifiable {
    enum Kind: String, Codable, Sendable { case liked, shuffleLiked, playlist, radio }
    var kind: Kind
    var ident: String = ""
    var title: String
    var id: String { kind.rawValue + ":" + ident }
}

/// The shared folder: one small JSON file for the song, one for the quick items, one picture.
enum LaydioSharedStore {
    private static func url(_ name: String) -> URL? { LaydioShared.directory?.appendingPathComponent(name) }

    static var artworkURL: URL? { url("artwork.jpg") }

    static func readNowPlaying() -> LaydioNowPlayingSnapshot? {
        guard let u = url("nowplaying.json"), let d = try? Data(contentsOf: u) else { return nil }
        return try? JSONDecoder().decode(LaydioNowPlayingSnapshot.self, from: d)
    }

    static func writeNowPlaying(_ s: LaydioNowPlayingSnapshot, artwork: Data?) {
        if let artwork, let u = artworkURL { try? artwork.write(to: u, options: .atomic) }
        if !s.hasTrack, let u = artworkURL { try? FileManager.default.removeItem(at: u) }
        guard let u = url("nowplaying.json"), let d = try? JSONEncoder().encode(s) else { return }
        try? d.write(to: u, options: .atomic)
    }

    static func readQuick() -> [LaydioQuickItem] {
        guard let u = url("quick.json"), let d = try? Data(contentsOf: u) else { return [] }
        return (try? JSONDecoder().decode([LaydioQuickItem].self, from: d)) ?? []
    }

    static func writeQuick(_ items: [LaydioQuickItem]) {
        guard let u = url("quick.json"), let d = try? JSONEncoder().encode(items) else { return }
        try? d.write(to: u, options: .atomic)
    }
}
