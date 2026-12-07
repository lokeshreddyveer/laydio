import Foundation

/// A music video row asked to play as sound: its official audio twin is used when the service names one, else found by search.
enum MusicOfficialAudio {
    static let runtimeWindowMs: Int64 = 10_000

    private static let videoPhrases = ["full video song", "video song", "official video", "music video", "lyrical video", "lyric video", "full song video", "(video)", "[video]", "official music video"]

    /// A row that is a music video even when its service did not say so: uploads called "Full Video Song" or "Official Video" carry the film's or the artist's video
    /// (an intro, a longer cut, a lower-grade sound), not the song. Such a row asked to play as sound looks for its official audio like a flagged video does.
    static func looksLikeVideo(_ t: MusicTrack) -> Bool {
        if t.isVideo == true { return true }
        let title = t.title.lowercased()
        return videoPhrases.contains { title.contains($0) }
    }

    /// The same row as its audio twin, from the id the service gave.
    static func counterpart(of video: MusicTrack) -> MusicTrack? {
        guard video.isVideo == true, let id = video.counterpartVideoID, !id.isEmpty, id != (video.videoID ?? video.id) else { return nil }
        var t = video
        t.id = id; t.videoID = id; t.isVideo = false; t.counterpartVideoID = video.videoID ?? video.id
        t.directStreams = nil
        return t
    }

    /// The song's own name in a video upload's title: what comes before the first "||" or "|", with the video words taken off ("Ra Rakumara Full Video Song || Govindudu
    /// Andarivadele Video Songs || Ram Charan, Kajal" is "Ra Rakumara").
    static func songName(of video: MusicTrack) -> String {
        var name = video.title
        if let r = name.range(of: "|") { name = String(name[..<r.lowerBound]) }
        var lower = name.lowercased()
        for p in videoPhrases.sorted(by: { $0.count > $1.count }) { lower = lower.replacingOccurrences(of: p, with: " ") }
        let cleaned = lower.split(whereSeparator: { $0 == " " || $0 == "-" || $0 == "(" || $0 == ")" || $0 == "[" || $0 == "]" }).joined(separator: " ")
        return cleaned.isEmpty ? video.title : cleaned
    }

    /// A video upload's channel is the uploader, not the singer: the singers are named in the title's tail. True when the title names one of the candidate's artists.
    static func titleNamesArtist(of video: MusicTrack, candidate: MusicTrack) -> Bool {
        let title = MusicText.normalize(video.title)
        return candidate.artists.contains { a in let n = MusicText.normalize(a.name); return n.count >= 3 && title.contains(n) }
    }

    /// The search text for a video row.
    static func query(for video: MusicTrack) -> String {
        let isUpload = looksLikeVideo(video) && video.title.contains("|")
        return [isUpload ? songName(of: video) : MusicCandidateRules.cleanTitle(video.title), isUpload ? nil : MusicCandidateRules.primaryArtist(video)].compactMap { $0 }.joined(separator: " ")
    }

    /// From search results, the audio-only row with the same version and an artist in common whose runtime is nearest to the video's, within 10 s.
    static func choose(for video: MusicTrack, among results: [MusicTrack]) -> MusicTrack? {
        let wantedTags = MusicCandidateRules.versionTags(title: video.title, album: video.album?.title)
        var best: (MusicTrack, Int64)?
        for r in results where r.isVideo != true && r.id != video.id && r.id != video.videoID {
            guard MusicCandidateRules.versionTags(title: r.title, album: r.album?.title) == wantedTags else { continue }
            guard MusicCandidateRules.sharesArtist(track: video, candidateArtist: r.artistLine, candidateTitle: r.title) == true || titleNamesArtist(of: video, candidate: r) else { continue }
            let wantedName = songName(of: video)
            guard MusicText.normalize(MusicCandidateRules.cleanTitle(r.title)) == MusicText.normalize(MusicCandidateRules.cleanTitle(video.title))
                    || MusicText.normalize(MusicCandidateRules.cleanTitle(r.title)) == MusicText.normalize(wantedName)
                    || MusicTextMatch.similarity(MusicTextMatch.coreTokens(video.title), MusicTextMatch.coreTokens(r.title)) >= 0.8 else { continue }
            guard video.durationMs > 0, r.durationMs > 0 else { continue }
            let drift = abs(video.durationMs - r.durationMs)
            guard drift <= runtimeWindowMs else { continue }
            if best == nil || drift < best!.1 { best = (r, drift) }
        }
        return best?.0
    }
}
