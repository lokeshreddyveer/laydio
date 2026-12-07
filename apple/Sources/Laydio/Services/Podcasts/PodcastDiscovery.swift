import Foundation

/// A show's own listening order: a serial show by season and episode number (then date), an episodic one by date, oldest first.
/// Used for "next episode" and "previous episode": the neighbour within the same show, skipping episodes already played. Pure.
enum PodcastShowOrder {
    static func listening(_ feed: PodcastFeed) -> [PodcastEpisode] {
        feed.episodes.sorted { a, b in
            if feed.isSerial, let na = a.number, let nb = b.number {
                let sa = a.season ?? 0, sb = b.season ?? 0
                if sa != sb { return sa < sb }
                if na != nb { return na < nb }
            }
            return (a.published ?? .distantPast) < (b.published ?? .distantPast)
        }
    }

    static func neighbour(of ref: PodcastEpisodeRef, in feed: PodcastFeed, forward: Bool, isPlayed: (PodcastEpisode) -> Bool) -> PodcastEpisode? {
        let order = listening(feed)
        guard let i = order.firstIndex(where: { $0.itemID == ref.itemID || (ref.guid != nil && $0.id == ref.guid) }) else { return nil }
        let rest = forward ? Array(order[(i + 1)...]) : Array(order[..<i].reversed())
        return rest.prefix(50).first { !isPlayed($0) }
    }
}

/// "New from your shows": a followed show's recent unplayed episodes. Pure.
enum PodcastNewEpisodes {
    static func pick(_ feed: PodcastFeed, show: PodcastSubscription, days: Int, perShow: Int, now: Date = Date(), isPlayed: (PodcastEpisode) -> Bool) -> [PodcastEpisodeRef] {
        let since = now.addingTimeInterval(-Double(days) * 86_400)
        return feed.episodes
            .filter { ($0.published ?? .distantPast) >= since && !isPlayed($0) }
            .sorted { ($0.published ?? .distantPast) > ($1.published ?? .distantPast) }
            .prefix(perShow)
            .map { PodcastEpisodeRef($0, show: show, showArtwork: feed.artwork) }
    }
}

/// The languages Podcasts offers as shelves, and the person's podcast languages, kept apart from the music languages (someone may listen to Telugu
/// songs and English podcasts). With no choice made, the device's preferred languages are used.
enum PodcastLanguages {
    static let key = "podcasts.pref.languages"

    /// The shelves offered, by base code. A broad worldwide set; nothing is assumed from the region.
    static let offered = ["en", "es", "pt", "fr", "de", "it", "nl", "sv", "pl", "tr", "ru", "ar", "hi", "te", "ta", "kn", "ml", "mr", "bn", "ur", "ja", "ko", "zh", "id"]

    static func chosen(_ d: UserDefaults = .app) -> [String] {
        if let list = d.array(forKey: key) as? [String], !list.isEmpty { return list }
        var out: [String] = []
        for l in Locale.preferredLanguages { if let b = PodcastFeed.baseLanguage(l), !out.contains(b) { out.append(b) } }
        return out.isEmpty ? ["en"] : Array(out.prefix(3))
    }

    static func setChosen(_ codes: [String], _ d: UserDefaults = .app) {
        if codes.isEmpty { d.removeObject(forKey: key) } else { d.set(codes, forKey: key) }
    }

    /// The language's name in the person's language ("Telugu", "तेलुगु"…), for chips and headings.
    static func name(_ code: String, locale: Locale = .current) -> String {
        locale.localizedString(forLanguageCode: code)?.capitalized(with: locale) ?? code.uppercased()
    }

    /// What the directory is searched for: the language's English name, which is how shows in it describe themselves most often. Results are then checked
    /// against each feed's own `<language>`.
    static func searchTerm(_ code: String) -> String {
        Locale(identifier: "en").localizedString(forLanguageCode: code) ?? code
    }

    /// The shelves to show first: the person's languages, then the rest.
    static func ordered(_ d: UserDefaults = .app) -> [String] {
        let mine = chosen(d)
        return mine + offered.filter { !mine.contains($0) }
    }
}
