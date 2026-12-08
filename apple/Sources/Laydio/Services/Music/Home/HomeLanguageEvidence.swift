import Foundation

/// Listen Now's use of the MusicBrainz language check: read what is checked while composing (no request), and after the page is composed check a few unlabelled songs in the background,
/// paced by the app's request governor and remembered on disk, so the next compose knows them. Each song is asked once; a recording MusicBrainz cannot place stays unknown.
@MainActor
enum HomeVerifiedLanguages {
    /// At most this many songs are queued for checking after one compose.
    static let perCompose = 8

    static func read(_ tracks: [MusicTrack]) async -> [String: [String]] {
        HomeLanguageEvidence.verified(await ExploreModel.sharedVerifier.evidence(for: tracks))
    }

    static func queue(_ tracks: [MusicTrack]) {
        guard !tracks.isEmpty else { return }
        let verifier = ExploreModel.sharedVerifier
        Task(priority: .background) {
            let todo = Array(await verifier.unchecked(tracks).prefix(perCompose))
            if !todo.isEmpty { await verifier.verify(todo) }
        }
    }
}
