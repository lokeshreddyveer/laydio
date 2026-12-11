import Foundation

/// Listening statistics for the Android and Windows apps: the iPhone's counting, run over this device's listening history.
extension LaydioEngine {
    struct StatsArtist: Encodable, Sendable { var name: String; var plays: Int; var thumbnails: [MusicThumbnail] }
    struct StatsSong: Encodable, Sendable { var plays: Int; var track: MusicTrack }
    struct StatsAnswer: Encodable, Sendable {
        var seconds: Int, plays: Int, songs: Int, artists: Int, streak: Int, bestStreak: Int
        var topSongs: [StatsSong], topArtists: [StatsArtist]
    }

    func statsCall(_ a: Arguments) -> any Encodable & Sendable {
        var file = MusicStatsFile()
        for r in library.history.reversed() {
            file.listens.append(MusicListenRow(id: file.nextID, uid: r.track.uid, at: r.at, secs: Int(r.playedMs / 1000)))
            file.nextID += 1
            if file.songs[r.track.uid] == nil { file.songs[r.track.uid] = MusicSongEntry(track: r.track, firstAt: r.at) }
            if file.firstAt == nil || r.at < (file.firstAt ?? r.at) { file.firstAt = r.at }
        }
        let range = a.mode.flatMap(MusicStatsRange.init(rawValue:)) ?? .month
        let now = Date()
        let r = MusicStatsEngine.report(file, since: range.start(now: now), now: now)
        return StatsAnswer(seconds: r.totalSecs, plays: r.plays, songs: r.songs, artists: r.artists, streak: r.currentStreak, bestStreak: r.bestStreak,
                           topSongs: r.topSongs.prefix(20).map { StatsSong(plays: $0.plays, track: $0.track) },
                           topArtists: r.topArtists.prefix(10).map { StatsArtist(name: $0.name, plays: $0.plays, thumbnails: $0.thumbnails) })
    }
}
