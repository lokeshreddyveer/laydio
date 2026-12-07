import Foundation
import Observation

/// What Laydio remembers about live radio on this device: favourite stations, recently played, how often each was really listened to, and the broadcast languages
/// and formats that listening points to. Kept apart from music's taste (a person may play Telugu songs and listen to English news radio).
/// One small JSON value in preferences, written on discrete actions only (never on a clock tick).
@MainActor @Observable final class LiveRadioLibrary {
    /// Every field optional, so a value saved by an older build always decodes.
    private struct Stored: Codable {
        var favourites: [LiveStation]?
        var recents: [LiveStation]?
        var plays: [String: Int]?
        var tags: [String: Double]?
        var languages: [String: Double]?
        var chosenLanguages: [String]?
    }

    static let recentLimit = 30
    static let favouriteLimit = 200
    /// A play counts toward taste only after this long (a station tried for a few seconds says nothing).
    static let listenThreshold: TimeInterval = 30

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let key = "radio.live.library.v1"
    private var stored: Stored { didSet { save() } }
    /// Stations that failed recently in this session (not saved): they sink in recommendations for a while.
    @ObservationIgnored private var failures: [String: Date] = [:]

    init(defaults: UserDefaults = .app) {
        self.defaults = defaults
        stored = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Stored.self, from: $0) } ?? Stored()
    }

    private func save() { defaults.set(try? JSONEncoder().encode(stored), forKey: key) }

    // MARK: favourites

    var favourites: [LiveStation] { stored.favourites ?? [] }
    func isFavourite(_ id: String) -> Bool { favourites.contains { $0.id == id } }
    func toggleFavourite(_ s: LiveStation) {
        var list = favourites
        if let i = list.firstIndex(where: { $0.id == s.id }) { list.remove(at: i) } else { list.insert(s, at: 0); if list.count > Self.favouriteLimit { list.removeLast() } }
        stored.favourites = list
        if isFavourite(s.id) { learn(s, weight: 2) }
    }

    // MARK: recents and listening

    var recents: [LiveStation] { stored.recents ?? [] }
    func clearRecents() { stored.recents = [] }
    func plays(_ id: String) -> Int { stored.plays?[id] ?? 0 }

    /// A station started: it moves to the front of Recently Played.
    func recordStart(_ s: LiveStation) {
        var list = recents.filter { $0.id != s.id }
        list.insert(s, at: 0)
        if list.count > Self.recentLimit { list.removeLast(list.count - Self.recentLimit) }
        stored.recents = list
        failures[s.id] = nil
    }

    /// The station was really listened to (past `listenThreshold`): it and its declared languages and tags gain weight.
    func recordListen(_ s: LiveStation) {
        var p = stored.plays ?? [:]; p[s.id, default: 0] += 1; stored.plays = p
        learn(s, weight: 1)
    }

    private func learn(_ s: LiveStation, weight: Double) {
        var t = stored.tags ?? [:]
        for tag in s.tags.prefix(6) { t[tag, default: 0] += weight }
        if t.count > 120 { for k in t.sorted(by: { $0.value < $1.value }).prefix(t.count - 120).map(\.key) { t[k] = nil } }
        var l = stored.languages ?? [:]
        for c in s.languageCodes.prefix(2) { l[c, default: 0] += weight }      // only declared languages; unknown adds nothing
        stored.tags = t; stored.languages = l
    }

    func noteFailure(_ id: String) { failures[id] = Date() }

    // MARK: languages

    /// The radio languages the person chose; nil when they never chose (then listening and the device's languages decide).
    var chosenLanguages: [String]? { get { stored.chosenLanguages } set { stored.chosenLanguages = newValue?.isEmpty == true ? nil : newValue } }

    /// Broadcast languages, most wanted first: the chosen ones, else the most listened, then the device's preferred languages.
    var languages: [String] {
        if let c = chosenLanguages, !c.isEmpty { return c }
        var out = (stored.languages ?? [:]).sorted { $0.value > $1.value }.prefix(3).map(\.key)
        for l in Locale.preferredLanguages { if let b = PodcastFeed.baseLanguage(l), !out.contains(b) { out.append(b) } }
        return Array(out.prefix(4))
    }

    func taste(region: String?) -> LiveRadioRules.Taste {
        let recent = Date().addingTimeInterval(-30 * 60)
        return LiveRadioRules.Taste(languages: languages, tags: stored.tags ?? [:], favourites: Set(favourites.map(\.id)), plays: stored.plays ?? [:],
                                    regionCode: region?.uppercased(), failing: Set(failures.filter { $0.value > recent }.map(\.key)))
    }

    /// The format tags the person listens to most (for the Recommended row's reasons and the genre chips' order).
    var topTags: [String] { (stored.tags ?? [:]).sorted { $0.value > $1.value }.prefix(6).map(\.key) }
}
