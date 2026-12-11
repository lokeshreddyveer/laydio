import Foundation

/// The listener's own stations and their thumbs, kept on this device: the iPhone's station model (`RadioStation`, `RadioFeedback`), so the same
/// songs are banned, rested and favoured by the same rules.
struct LaydioStationShelf: Codable {
    var stations: [RadioStation] = []
    /// "Not for a while": kept off every station.
    var tired: [String: Date] = [:]

    static let cap = 30
    private static var file: URL { MusicStorage.subfolder("Radio").appendingPathComponent("stations.json") }

    static func load() -> LaydioStationShelf {
        guard let data = try? Data(contentsOf: file), let shelf = try? JSONDecoder().decode(LaydioStationShelf.self, from: data) else { return LaydioStationShelf() }
        return shelf
    }

    func save() {
        try? FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(self).write(to: Self.file, options: .atomic)
    }

    /// The station moves to the front; a station of the same name and mode is the same station, so its thumbs are kept.
    mutating func use(_ station: RadioStation) -> RadioStation {
        let found = stations.first { $0.id == station.id || ($0.name == station.name && $0.mode == station.mode) } ?? station
        stations.removeAll { $0.id == found.id }
        stations.insert(found, at: 0)
        if stations.count > Self.cap { stations.removeLast(stations.count - Self.cap) }
        return found
    }
}

extension LaydioEngine {
    struct SavedStation: Encodable, Sendable { var id: String, name: String, mode: String }
    struct ThumbAnswer: Encodable, Sendable { var kind: String }

    func stationsCall(_ method: String, _ a: Arguments) throws -> any Encodable & Sendable {
        var shelf = LaydioStationShelf.load()
        switch method {
        case "radio.remove":
            let id = try need(a.id)
            shelf.stations.removeAll { $0.id == id }
            shelf.save()
        case "radio.thumb":
            // `mode` is up, down or tired. Asking for the thumb a song already has takes it back.
            let id = try need(a.id), t = try need(a.track), kind = try need(a.mode.flatMap(RadioFeedbackKind.init(rawValue:)))
            let i = try need(shelf.stations.firstIndex { $0.id == id })
            let had = shelf.stations[i].feedback.last { $0.trackUID == t.uid }?.kind
            shelf.stations[i].feedback.removeAll { $0.trackUID == t.uid }
            shelf.stations[i].bannedUIDs.removeAll { $0 == t.uid }
            shelf.tired[t.uid] = nil
            if had != kind {
                let fb = RadioFeedback(track: t, kind: kind)
                shelf.stations[i].feedback.append(fb)
                if kind == .down { shelf.stations[i].ban(t.uid) }
                if kind == .tired { shelf.tired[t.uid] = fb.at }
                if kind == .up, !library.isLiked(t) { library.toggleLike(t) }
            }
            shelf.save()
            return ThumbAnswer(kind: had == kind ? "" : kind.rawValue)
        default: break
        }
        return shelf.stations.map { SavedStation(id: $0.id, name: $0.name, mode: $0.mode.rawValue) }
    }
}
