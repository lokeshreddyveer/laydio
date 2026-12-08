import Foundation

enum MusicSearchRunner {
    /// One source's answer for one query and chip. A source that does not offer a type answers with nothing, not an error.
    static func run(provider: any MusicMetadataProvider, query: String, kind: MusicSearchKind, page: MusicPagination?) async throws -> MusicSearchChunk {
        try await MusicSearchEnrichment.run(provider: provider, query: query, kind: kind, page: page, plain: plainRun)
    }

    static func plainRun(provider: any MusicMetadataProvider, query: String, kind: MusicSearchKind, page: MusicPagination?) async throws -> MusicSearchChunk {
        do {
            switch kind {
            case .all, .films, .podcasts: return MusicSearchChunk(providerID: provider.id, results: try await provider.search(query, types: kind.types), next: nil)
            case .songs: let p = try await provider.searchTracks(query, page: page); return MusicSearchChunk(providerID: provider.id, results: p.items.map { .track($0) }, next: p.next)
            case .artists: let p = try await provider.searchArtists(query, page: page); return MusicSearchChunk(providerID: provider.id, results: p.items.map { .artist($0) }, next: p.next)
            case .albums: let p = try await provider.searchAlbums(query, page: page); return MusicSearchChunk(providerID: provider.id, results: p.items.map { .album($0) }, next: p.next)
            case .playlists: let p = try await provider.searchPlaylists(query, page: page); return MusicSearchChunk(providerID: provider.id, results: p.items.map { .playlist($0) }, next: p.next)
            }
        } catch MusicError.unsupported { return MusicSearchChunk(providerID: provider.id, results: [], next: nil) }
    }
}
