import Foundation
#if canImport(UserNotifications)
import UserNotifications
#endif

/// The looks that find news: new releases from artists the person follows, new podcast episodes, the weekly recap, round-number milestones and the songs for this time of day.
/// They run while the app is open (every 20 minutes and when it comes forward), and when the system gives the app a moment in the background. Each one remembers what it has already seen,
/// so the first look only learns what exists and tells nothing.
extension MusicNotifier {
    enum Gap { static let releases: TimeInterval = 3 * 3600, episodes: TimeInterval = 3600 }

    func runChecks(hub: MusicHub, background: Bool) async {
        guard !running, prefs.master, !hub.gated, !hub.needsConsent else { return }
        running = true; defer { running = false; save() }
        let now = Date()
        // Reads only what is on the device: any time.
        var found: [MusicNotice] = []
        found += milestone(hub)
        found += weeklyRecap(hub, now: now)
        found += daypartPicks(hub, now: now)
        postAll(found)
        // Reads the network: not in modes that save data or battery, and not on a metered link in the background.
        let mode = MusicListeningModes.stored
        guard MusicNoticePolicy.allowsBackgroundChecks(mode: mode, lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled, metered: background && MusicMotionLink.shared.isMetered),
              MusicNetwork.watch.isOnline, !MusicPrivateListening.shared.isOn else { return }
        var news: [MusicNotice] = []
        if due("releases", Gap.releases, now), prefs.isOn(.releases) { news += await newReleases(hub, now: now); state.lastChecks["releases"] = now }
        if !Task.isCancelled, due("episodes", Gap.episodes, now), prefs.isOn(.podcasts) { news += await newEpisodes(now: now); state.lastChecks["episodes"] = now }
        postAll(news)
        await offerPermission(hub)
        #if os(iOS)
        MusicNotifier.scheduleBackgroundTask()
        #endif
    }

    private func due(_ name: String, _ gap: TimeInterval, _ now: Date) -> Bool {
        guard let last = state.lastChecks[name] else { return true }
        return now.timeIntervalSince(last) >= gap
    }

    // MARK: Releases

    /// A release is new when it was not on the artist's page the last time, and its date is recent. The first look at an artist only records their page.
    func newReleases(_ hub: MusicHub, now: Date) async -> [MusicNotice] {
        let artists = hub.library.followedArtists
            .sorted { (state.artistChecked[$0.uid] ?? .distantPast) < (state.artistChecked[$1.uid] ?? .distantPast) }
            .prefix(12)
        var out: [MusicNotice] = []
        for artist in artists {
            if Task.isCancelled { break }
            guard let provider = hub.registry.provider(id: artist.providerID) as? any MusicMetadataProvider, let page = try? await provider.artistAlbums(id: artist.id, page: nil) else { continue }
            let ids = page.items.map(\.id)
            state.artistChecked[artist.uid] = now
            guard let before = state.releasesSeen[artist.uid] else { state.releasesSeen[artist.uid] = ids; continue }
            let known = Set(before)
            for album in page.items where !known.contains(album.id) && Self.isRecent(album.releaseDate, now: now) {
                out.append(MusicNotice(kind: .newRelease, title: artist.name, body: Localized.string("New: %@", album.title), key: "release." + artist.uid + "." + album.id,
                                       link: Self.link("album", album.providerID, album.id), artworkURL: album.thumbnails.first?.url))
            }
            state.releasesSeen[artist.uid] = Array((ids + before).uniqued().prefix(60))
        }
        let followed = Set(hub.library.followedArtists.map(\.uid))
        for k in state.releasesSeen.keys where !followed.contains(k) { state.releasesSeen[k] = nil; state.artistChecked[k] = nil }
        return out
    }

    /// A release with no date is treated as new (the source said nothing to the contrary); one dated more than 45 days ago is not.
    nonisolated static func isRecent(_ date: String?, now: Date) -> Bool {
        guard let date, date.count >= 4 else { return true }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC")
        for fmt in ["yyyy-MM-dd", "yyyy-MM", "yyyy"] {
            f.dateFormat = fmt
            if let d = f.date(from: String(date.prefix(fmt.count))) { return now.timeIntervalSince(d) < 45 * 86_400 && d.timeIntervalSince(now) < 7 * 86_400 }
        }
        return true
    }

    nonisolated static func link(_ kind: String, _ provider: String, _ id: String) -> String? {
        var allowed = CharacterSet.urlPathAllowed; allowed.remove("/")
        guard let p = provider.addingPercentEncoding(withAllowedCharacters: allowed), let i = id.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return "laydio://music/\(kind)/\(p)/\(i)"
    }

    // MARK: Podcasts

    func newEpisodes(now: Date) async -> [MusicNotice] {
        let hub = PodcastsHub.shared
        guard !hub.following.isEmpty else { return [] }
        let refs = await hub.refreshFollowingAndWait()
        let seen = Set(state.episodesSeen)
        defer { state.episodesSeen = Array((refs.map(\.id) + state.episodesSeen).uniqued().prefix(600)); state.episodesBaselined = true }
        guard state.episodesBaselined else { return [] }
        return refs.filter { !seen.contains($0.id) && ($0.published.map { now.timeIntervalSince($0) < 3 * 86_400 } ?? true) }.prefix(6).map {
            MusicNotice(kind: .newEpisode, title: $0.showTitle, body: $0.title, key: "episode." + $0.id, link: MusicDeepLinks.link(section: .podcasts)?.absoluteString, artworkURL: $0.artwork?.absoluteString)
        }
    }

    // MARK: From the person's own history

    func daypartPicks(_ hub: MusicHub, now: Date) -> [MusicNotice] {
        guard prefs.isOn(.picks), wouldDeliver(.daypartPicks, now: now) else { return [] }
        let cal = Calendar.current
        let part = MusicDaypart.of(hour: cal.component(.hour, from: now))
        let day = MusicNoticePolicy.dayKey(now, cal)
        let key = "picks." + day + "." + part.rawValue
        guard !state.seenKeys.contains(key) else { return [] }
        let history = hub.library.history.map { (uid: $0.track.uid, at: $0.at) }
        let uids = MusicNoticePolicy.daypartSongs(history: history, part: part, now: now, calendar: cal)
        guard uids.count >= 3 else { return [] }
        var byID: [String: MusicTrack] = [:]
        for r in hub.library.history.suffix(2000) { byID[r.track.uid] = r.track }
        let tracks = uids.compactMap { byID[$0] }
        guard tracks.count >= 3 else { return [] }
        let names = tracks.prefix(3).map(\.title).joined(separator: ", ")
        let first = tracks[0]
        return [MusicNotice(kind: .daypartPicks, title: Localized.string("Your %@ songs", part.title), body: names, key: key, link: Self.link("track", first.providerID, first.id),
                            artworkURL: first.thumbnails.first?.url)]
    }

    func weeklyRecap(_ hub: MusicHub, now: Date) -> [MusicNotice] {
        let cal = Calendar.current
        let weekday = cal.component(.weekday, from: now)
        // Sunday evening or Monday morning, once a week.
        guard prefs.isOn(.recap), weekday == 1 || weekday == 2, wouldDeliver(.weeklyRecap, now: now) else { return [] }
        let hour = cal.component(.hour, from: now)
        guard (weekday == 1 && hour >= 17) || (weekday == 2 && hour < 12) else { return [] }
        let week = "\(cal.component(.yearForWeekOfYear, from: now))-\(cal.component(.weekOfYear, from: now))"
        guard state.lastRecapWeek != week else { return [] }
        let plays = hub.library.history.filter { now.timeIntervalSince($0.at) < 7 * 86_400 }
        guard plays.count >= 10 else { return [] }
        state.lastRecapWeek = week
        let minutes = Int(plays.reduce(0) { $0 + $1.playedMs } / 60_000)
        var artists: [String: Int] = [:]
        for p in plays { if let a = p.track.artists.first?.name { artists[a, default: 0] += 1 } }
        let top = artists.max { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }?.key
        let time = minutes >= 60 ? Localized.string("%1$@ h %2$@ min", String(minutes / 60), String(minutes % 60)) : Localized.string("%@ min", String(minutes))
        var body = Localized.string("%1$@ plays, %2$@.", String(plays.count), time)
        if let top { body += " " + Localized.string("Most played: %@.", top) }
        return [MusicNotice(kind: .weeklyRecap, title: Localized.string("Your week in music"), body: body, key: "recap." + week, link: MusicDeepLinks.link(section: .home)?.absoluteString)]
    }

    func milestone(_ hub: MusicHub) -> [MusicNotice] {
        guard prefs.isOn(.recap) else { return [] }
        let total = hub.library.history.count
        if state.lastMilestone == 0 { state.lastMilestone = MusicNoticePolicy.milestone(total: total, last: 0) ?? 0; return [] }       // the first look only learns
        guard let m = MusicNoticePolicy.milestone(total: total, last: state.lastMilestone) else { return [] }
        state.lastMilestone = m
        return [MusicNotice(kind: .milestone, title: Localized.string("%@ plays", m.formatted()), body: Localized.string("You have played %@ songs in Laydio.", m.formatted()), key: "milestone." + String(m))]
    }

    // MARK: Permission

    /// Once the person follows something, a note about it is worth asking for. The system question comes only after they say yes to ours.
    func offerPermission(_ hub: MusicHub) async {
        guard !state.askedPermission, Self.appIsActive, !hub.library.followedArtists.isEmpty || !PodcastsHub.shared.following.isEmpty,
              await NotificationPermission.current() == .notDetermined, let center = MusicToasts.shared.center else { return }
        state.askedPermission = true
        center.show(Localized.string("Get a note when artists and shows you follow have something new?"), symbol: "bell.badge.fill", duration: 12, actionTitle: Localized.string("Turn on")) {
            Task { _ = await NotificationPermission.request() }
        }
    }
}

extension Sequence where Element: Hashable {
    func uniqued() -> [Element] { var seen = Set<Element>(); return filter { seen.insert($0).inserted } }
}
