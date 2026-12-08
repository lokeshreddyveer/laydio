import Foundation

/// An item that can be played, queued, dragged or listed, whichever page it appears on.
enum MusicEntity: Hashable, Sendable {
    case track(MusicTrack), album(MusicAlbum), playlist(MusicPlaylist), artist(MusicArtist)

    var key: String {
        switch self {
        case .track(let t): "track:" + t.uid
        case .album(let a): "album:" + a.uid
        case .playlist(let p): "playlist:" + p.uid
        case .artist(let a): "artist:" + a.uid
        }
    }
    var title: String {
        switch self { case .track(let t): t.title; case .album(let a): a.title; case .playlist(let p): p.name; case .artist(let a): a.name }
    }
    var isLocal: Bool {
        switch self {
        case .track(let t): t.providerID == MusicStatsRules.localProviderID
        case .album(let a): a.providerID == MusicStatsRules.localProviderID
        case .playlist(let p): p.providerID == MusicStatsRules.localProviderID
        case .artist(let a): a.providerID == MusicStatsRules.localProviderID
        }
    }
}

#if canImport(Darwin)
extension MusicEntity {
    /// The drag item for a card or row. It is visible to this app only, so no other app can read what is being moved.
    func dragProvider() -> NSItemProvider {
        let provider = NSItemProvider()
        let data = MusicDragPayload(self).encoded() ?? Data()
        provider.registerDataRepresentation(forTypeIdentifier: MusicDragKind.browseItem.identifier, visibility: .ownProcess) { completion in
            completion(data, nil)
            return nil
        }
        provider.suggestedName = title
        return provider
    }
}
#endif
