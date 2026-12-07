import Foundation

/// "Play <song>" and "Play <artist>" said to Siri or run from Shortcuts. Songs the person already has (liked, played before) come first; otherwise the first match from the
/// browsing source plays, with the songs that follow it as a radio. Shared by Mac, iPhone and iPad.
@MainActor
enum MusicVoice {
    /// The person's own song that best fits the words, if one clearly does.
    static func ownMatch(_ words: String, hub: MusicHub) -> MusicTrack? {
        let q = MusicText.normalize(words)
        guard !q.isEmpty else { return nil }
        let own = hub.library.liked + hub.library.history.map(\.track)
        if let exact = own.first(where: { MusicText.normalize($0.title) == q }) { return exact }
        let titleAndArtist = own.first { MusicText.normalize($0.title + " " + $0.artistLine).contains(q) || q.contains(MusicText.normalize($0.title)) && MusicText.normalize($0.title).count >= 4 }
        return titleAndArtist
    }

    @discardableResult
    static func playSong(_ words: String, hub: MusicHub) async -> Bool {
        guard hub.canReplaceQueue() else { return false }
        var track = ownMatch(words, hub: hub)
        if track == nil, let source = hub.registry.activeMetadata {
            track = try? await source.searchTracks(words, page: nil).items.first
        }
        guard let t = track else { MusicToasts.shared.show(Localized.string("Could not find “%@”.", words)); return false }
        await MusicQueueActions.startRadio(t, hub: hub)
        // The radio did not start (no similar songs): the song alone still plays.
        if hub.player.current?.uid != t.uid { hub.play([t], at: 0, sourceName: t.title) }
        return true
    }

    @discardableResult
    static func playArtist(_ words: String, hub: MusicHub) async -> Bool {
        guard hub.canReplaceQueue() else { return false }
        let q = MusicText.normalize(words)
        var songs = (hub.library.liked + hub.library.history.map(\.track)).filter { t in t.artists.contains { MusicText.normalize($0.name).contains(q) } }
        var seen = Set<String>(); songs = songs.filter { seen.insert($0.uid).inserted }
        if songs.count < 5, let source = hub.registry.activeMetadata, let found = try? await source.searchTracks(words, page: nil).items {
            for t in found where t.artists.contains(where: { MusicText.normalize($0.name).contains(q) }) && seen.insert(t.uid).inserted { songs.append(t) }
        }
        guard !songs.isEmpty else { MusicToasts.shared.show(Localized.string("Could not find songs by “%@”.", words)); return false }
        hub.playShuffled(songs, sourceName: words)
        return true
    }
}
