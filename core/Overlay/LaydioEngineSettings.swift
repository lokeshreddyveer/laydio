import Foundation

/// Settings, history and backup for the Android and Windows apps, kept in the same library files and backup format as the iPhone app.
extension LaydioEngine {
    struct SettingsAnswer: Encodable, Sendable { var autoplay: Bool, country: String, crossfade: Int, shuffleMode: String }
    struct BackupAnswer: Encodable, Sendable { var text: String }

    func settingsCall(_ method: String, _ a: Arguments) async throws -> any Encodable & Sendable {
        switch method {
        case "settings.get": break
        case "settings.autoplay": library.settings.endlessPlayback = a.flag ?? true
        case "settings.crossfade": library.settings.crossfadeSeconds = MusicCrossfade.length(setting: Double(a.to ?? 0))
        case "settings.shuffleMode": MusicShuffleModeStore.save(MusicShuffleMode(rawValue: a.mode ?? "") ?? .defaultMode)
        case "settings.country":
            if let code = a.name, code.count == 2 {
                library.settings.countryCode = code.uppercased()
                await MusicCatalogRuntime.shared.refreshCountry()
            }
        case "settings.clearHistory": library.clearHistory()
        case "settings.export": return BackupAnswer(text: String(decoding: library.exportJSON(), as: UTF8.self))
        case "settings.import":
            let added = try library.importJSON(Data((a.query ?? "").utf8))
            library.flush()
            return BackupAnswer(text: "Added \(added.likedAdded) liked songs, \(added.playlistsAdded) playlists, \(added.historyAdded) plays, \(added.artistsAdded) artists and \(added.albumsAdded) albums.")
        default: throw MusicError.unsupported(method)
        }
        library.flush()
        return SettingsAnswer(autoplay: library.settings.endlessPlayback, country: library.settings.countryCode.lowercased(),
                              crossfade: Int(MusicCrossfade.length(setting: library.settings.crossfadeSeconds)),
                              shuffleMode: MusicShuffleModeStore.load().rawValue)
    }
}
