import Foundation

// Bringing a YouTube or YouTube Music playlist over, from its link. Read through the person's own YouTube Music source (no new service, no account of ours); the songs then go
// through the same matching, review and creation as a Spotify list. Parsing is pure.

struct YouTubeListLink: Equatable, Sendable {
    var id: String

    /// A playlist or album link from youtube.com, music.youtube.com or youtu.be (with or without a scheme, inside share text). The `list` id only: a link to one video is not a list.
    /// Mixes (RD…), Watch later and Liked videos are not shareable lists, so they are not accepted.
    static func parse(_ raw: String) -> YouTubeListLink? {
        let junk = CharacterSet(charactersIn: "<>()[]\"'.,;!?")
        for word in raw.components(separatedBy: .whitespacesAndNewlines) {
            let w = word.trimmingCharacters(in: junk)
            let lower = w.lowercased()
            guard lower.contains("youtube.com/") || lower.contains("youtu.be/") else { continue }
            let text = lower.hasPrefix("http") ? w : "https://" + w
            guard let comps = URLComponents(string: text), let id = comps.queryItems?.first(where: { $0.name == "list" })?.value, valid(id) else { continue }
            return YouTubeListLink(id: id)
        }
        return nil
    }

    static func valid(_ id: String) -> Bool {
        guard (10...80).contains(id.count), id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }) else { return false }
        return !id.hasPrefix("RD") && id != "WL" && id != "LL"
    }
}

enum YouTubeListReader {
    static let maxSongs = 500

    /// The playlist's songs as import rows, read page by page with a short pause between pages.
    @MainActor
    static func read(_ link: YouTubeListLink, registry: MusicRegistry) async throws -> ImportList {
        guard let p = registry.metadata.first(where: { $0.id == YouTubeMusicProvider.providerID }) ?? registry.activeMetadata else {
            throw ImportError.network(String(localized: "Turn on YouTube Music in Music settings first."))
        }
        let info = try? await p.playlist(id: link.id)
        var tracks: [MusicTrack] = []
        var page: MusicPagination? = nil
        for _ in 0..<(maxSongs / 25 + 4) {
            try Task.checkCancellation()   // a cancelled import stops asking for pages
            let got: MusicPage<MusicTrack>
            do { got = try await p.playlistTracks(id: link.id, page: page) }
            catch MusicError.notFound { throw ImportError.private }
            catch { if tracks.isEmpty { throw ImportError.network(MusicFriendlyErrors.message(for: error)) } else { break } }
            tracks += got.items
            guard let next = got.next, tracks.count < maxSongs else { break }
            page = next
            try await Task.sleep(for: .milliseconds(Int.random(in: 300...600)))
        }
        guard !tracks.isEmpty else { throw ImportError.empty }
        var seen = Set<String>(), rows: [ImportSourceTrack] = []
        for t in tracks.prefix(maxSongs) where seen.insert(t.uid).inserted {
            rows.append(ImportSourceTrack(spotifyID: nil, title: t.title, artists: t.artists.map(\.name), album: t.album?.title,
                                          durationMs: t.durationMs > 0 ? t.durationMs : nil, explicit: nil))
        }
        return ImportList(kind: .playlist, name: info?.name ?? String(localized: "YouTube playlist"), owner: nil, coverURL: info?.thumbnails.best(minSide: 300),
                          shareURL: nil, tracks: rows, skipped: max(0, tracks.count - rows.count), truncated: tracks.count >= maxSongs)
    }
}
