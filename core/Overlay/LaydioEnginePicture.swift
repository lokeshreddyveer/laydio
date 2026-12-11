import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The picture for a person, film or album card that came without one, found by the iPhone's own resolver: the same sources in the same
/// order, and nothing it could not verify.
extension LaydioEngine {
    struct PictureAnswer: Encodable, Sendable { var url: String? }

    private static var artwork: MusicEntityArtworkResolver?

    private func artworkResolver() -> MusicEntityArtworkResolver {
        if let kept = Self.artwork { return kept }
        let switches = MusicMetadataSwitches()
        let transport = MusicGovernedTransport(governor: MusicRequestGovernor.shared, background: false, priority: .foreground)
        let probe: @Sendable (String) async -> Bool = { address in
            guard let url = URL(string: address) else { return false }
            var request = URLRequest(url: url)
            request.httpMethod = "HEAD"
            request.setValue("Laydio/1.0", forHTTPHeaderField: "User-Agent")
            guard let (_, response) = try? await URLSession.shared.data(for: request), let http = response as? HTTPURLResponse else { return false }
            return (200..<300).contains(http.statusCode) && http.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("image/") == true
        }
        let made = MusicEntityArtworkResolver(
            sources: [WikimediaArtworkSource(), TMDBArtworkSource(), IMDbArtworkSource(), CoverArtArtworkSource(), DeezerArtworkSource(), ITunesArtworkSource(), JioSaavnArtworkSource()],
            graph: MusicGraphArtworkContext(store: MusicGraphRuntime.shared.store),
            cache: MusicArtworkResolutionCache(file: MusicStorage.subfolder("ArtworkResolution").appendingPathComponent("resolution.json")),
            gate: MusicArtworkGate(networkAllowed: { true }, sourceOn: { switches.isOn($0) }),
            context: MusicArtworkContext(transport: transport, tmdb: nil), maxConcurrent: 2, probe: probe)
        Self.artwork = made
        return made
    }

    /// `id` is the graph's id for the thing, `name` what the card calls it.
    func pictureCall(_ a: Arguments) async throws -> any Encodable & Sendable {
        let id = try need(a.id.flatMap(MusicEntityID.init(rawValue:)))
        let found = await artworkResolver().resolve(MusicArtworkSubject(kind: id.kind, name: try need(a.name), id: id))
        return PictureAnswer(url: found?.address)
    }
}
