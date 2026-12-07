import Foundation

/// Telling the versions of one song apart. The same tune is often recorded in two languages (a Telugu song and its Tamil dub, with the same
/// singers and nearly the same title), and title, artist and length alone cannot tell them apart. The song's stated language and its album can.
enum MusicVersionMatch {
    /// Languages whose names appear in titles ("Tamil Version", "Telugu").
    private static let names: Set<String> = ["telugu", "tamil", "hindi", "kannada", "malayalam", "bengali", "punjabi", "marathi", "gujarati", "english"]
    /// Languages with a writing system of their own: a title in that script is that language and no other.
    private static let ownScript: Set<String> = ["telugu", "tamil", "kannada", "malayalam", "bengali", "punjabi", "gujarati"]

    /// 1 for a candidate that fits the wanted song; lower when it says (by a language word or its writing) that it is another language, or when it
    /// comes from another album than the song's own. Only a nudge for the album: a compilation of the same recording is still the song.
    static func factor(track: MusicTrack, candidateTitle: String, candidateArtist: String?, candidateAlbum: String?) -> Float {
        var f: Float = 1
        if let wanted = MusicLanguageDetector.stated(track)?.rawValue {
            let text = [candidateTitle, candidateAlbum ?? ""].joined(separator: " ")
            let words = Set(MusicTextMatch.tokens(MusicTextMatch.normalize(text)))
            let others = words.intersection(names).subtracting([wanted])
            if !others.isEmpty, !words.contains(wanted) { f *= 0.5 }
            if ownScript.contains(wanted), let script = MusicLanguageDetector.language(of: text), script != .latin, script.rawValue != wanted { f *= 0.5 }
        }
        if let mine = track.album?.title, let theirs = candidateAlbum, !mine.isEmpty, !theirs.isEmpty {
            let a = Set(MusicTextMatch.coreTokens(mine)), b = Set(MusicTextMatch.coreTokens(theirs))
            if !a.isEmpty, !b.isEmpty, a.isDisjoint(with: b) { f *= 0.9 }
        }
        return f
    }
}
