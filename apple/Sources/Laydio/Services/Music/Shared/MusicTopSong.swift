import Foundation

struct MusicTopSong: Hashable, Sendable, Identifiable { var track: MusicTrack; var plays: Int; var secs: Int; var id: String { track.uid } }
