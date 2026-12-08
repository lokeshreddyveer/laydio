import Foundation

/// What gets written into a downloaded file. Built from the track alone so it can be tested without a file.
struct MusicTagInfo: Equatable, Sendable {
    var title: String
    var artists: [String]
    var album: String?
    var albumArtist: String?
    var trackNumber: Int?
    var trackTotal: Int?
    var discNumber: Int?
    var year: String?
    var isrc: String?
    var coverJPEG: Data?

    init(title: String, artists: [String] = [], album: String? = nil, albumArtist: String? = nil, trackNumber: Int? = nil,
         trackTotal: Int? = nil, discNumber: Int? = nil, year: String? = nil, isrc: String? = nil, coverJPEG: Data? = nil) {
        self.title = title; self.artists = artists; self.album = album; self.albumArtist = albumArtist
        self.trackNumber = trackNumber; self.trackTotal = trackTotal; self.discNumber = discNumber
        self.year = year; self.isrc = isrc; self.coverJPEG = coverJPEG
    }

    init(track: MusicTrack, coverJPEG: Data? = nil) {
        let albumArtists = track.album?.artists.map(\.name).filter { !$0.isEmpty } ?? []
        self.init(
            title: track.title,
            artists: track.artists.map(\.name).filter { !$0.isEmpty },
            album: track.album?.title,
            albumArtist: albumArtists.isEmpty ? nil : albumArtists.joined(separator: ", "),
            trackNumber: track.trackNumber,
            trackTotal: track.album?.totalTracks,
            discNumber: track.discNumber,
            year: Self.year(from: track.album?.releaseDate),
            isrc: track.isrc,
            coverJPEG: coverJPEG)
    }

    /// The four-digit year at the start of "2019", "2019-05" or "2019-05-17".
    static func year(from date: String?) -> String? {
        guard let date else { return nil }
        let digits = date.prefix(4)
        return digits.count == 4 && digits.allSatisfy({ $0.isASCII && $0.isNumber }) ? String(digits) : nil
    }
}
