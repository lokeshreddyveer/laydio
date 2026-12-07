import Foundation

// The rules for notifications, as plain values with no clock, no UI and no system calls, so every rule can be tested.
// A notice is something worth telling the person: it always goes into the Activity inbox, and the rules below decide whether it also
// appears as a banner or a system notification, and when. Laydio never uses the time-sensitive level and never sends marketing.

enum MusicDaypart: String, Codable, CaseIterable, Sendable {
    case morning, afternoon, evening, night

    static func of(hour: Int) -> MusicDaypart {
        switch hour {
        case 5..<12: .morning
        case 12..<17: .afternoon
        case 17..<22: .evening
        default: .night
        }
    }

    var title: String {
        switch self {
        case .morning: Localized.string("morning")
        case .afternoon: Localized.string("afternoon")
        case .evening: Localized.string("evening")
        case .night: Localized.string("night")
        }
    }
}

/// The groups a person switches on and off.
enum MusicNoticeScenario: String, Codable, CaseIterable, Sendable {
    case activity, releases, podcasts, picks, recap

    var title: String {
        switch self {
        case .activity: Localized.string("Downloads, imports and timers")
        case .releases: Localized.string("New releases from artists you follow")
        case .podcasts: Localized.string("New podcast episodes")
        case .picks: Localized.string("Songs for this time of day")
        case .recap: Localized.string("Weekly recap and milestones")
        }
    }

    var detail: String {
        switch self {
        case .activity: Localized.string("When a download, import or timer finishes, and when something needs your attention.")
        case .releases: Localized.string("A note when an artist you follow puts out an album or single.")
        case .podcasts: Localized.string("A note when a show you follow publishes a new episode.")
        case .picks: Localized.string("Songs you often play in the morning, afternoon or evening, offered at that time.")
        case .recap: Localized.string("Your week in listening, and round numbers like your 1,000th play.")
        }
    }

    var symbol: String {
        switch self {
        case .activity: "arrow.down.circle"
        case .releases: "sparkles"
        case .podcasts: "mic"
        case .picks: "sun.and.horizon"
        case .recap: "chart.bar"
        }
    }
}

enum MusicNoticeKind: String, Codable, CaseIterable, Sendable {
    // Answers to something the person did or is waiting for: delivered at once, not counted against the daily limit.
    case message, downloadFinished, downloadFailed, smartOffline, importFinished, sleepTimer, continueElsewhere
    // Discovery: Laydio's own suggestion, so it is limited, timed to the day and kept quiet in quiet modes.
    case newRelease, newEpisode, weeklyRecap, milestone, daypartPicks

    var scenario: MusicNoticeScenario {
        switch self {
        case .message, .downloadFinished, .downloadFailed, .smartOffline, .importFinished, .sleepTimer, .continueElsewhere: .activity
        case .newRelease: .releases
        case .newEpisode: .podcasts
        case .weeklyRecap, .milestone: .recap
        case .daypartPicks: .picks
        }
    }

    var isDiscovery: Bool { scenario != .activity }
    /// Uses the person's listening history or follows: left out in a guest or private session.
    var isPersonal: Bool { isDiscovery || self == .smartOffline }
    /// The person started it and is waiting for it, so quiet hours do not hold it back.
    var ignoresQuietHours: Bool { self == .sleepTimer || self == .downloadFailed }

    var symbol: String {
        switch self {
        case .message: "bell"
        case .downloadFinished: "arrow.down.circle.fill"
        case .downloadFailed: "exclamationmark.arrow.triangle.2.circlepath"
        case .smartOffline: "arrow.down.circle"
        case .importFinished: "square.and.arrow.down"
        case .sleepTimer: "moon.zzz.fill"
        case .continueElsewhere: "iphone.and.arrow.forward"
        case .newRelease: "sparkles"
        case .newEpisode: "mic.fill"
        case .weeklyRecap: "chart.bar.fill"
        case .milestone: "party.popper"
        case .daypartPicks: "sun.and.horizon.fill"
        }
    }

    /// The parts of the day it suits. Empty means any.
    var dayparts: Set<MusicDaypart> {
        switch self {
        case .newRelease, .newEpisode, .daypartPicks: [.morning, .afternoon, .evening]
        case .weeklyRecap: [.morning, .evening]
        default: []
        }
    }
}

struct MusicNotice: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var kind: MusicNoticeKind
    var title: String
    var body: String = ""
    var at: Date = Date()
    /// Two notices with the same key are the same news; the second is dropped.
    var key: String
    /// A `laydio://` link the notice opens.
    var link: String? = nil
    var artworkURL: String? = nil
    var read = false
    /// It went out as a system notification or a banner (not only into the inbox).
    var delivered = false
    var count = 1

    var thread: String { "music.notice." + kind.scenario.rawValue }
}

struct MusicNoticePrefs: Codable, Equatable, Sendable {
    var master = true
    var off: Set<MusicNoticeScenario> = []
    var systemBanners = true
    var quietHours = true
    var quietStart = 22
    var quietEnd = 7

    func isOn(_ s: MusicNoticeScenario) -> Bool { master && !off.contains(s) }

    func isQuiet(hour: Int) -> Bool {
        guard quietHours, quietStart != quietEnd else { return false }
        return quietStart < quietEnd ? (quietStart..<quietEnd).contains(hour) : (hour >= quietStart || hour < quietEnd)
    }
}

/// What came of the last discovery notices: opened, or left alone. It sets how much Laydio says.
struct MusicNoticeStats: Codable, Equatable, Sendable {
    struct Outcome: Codable, Equatable, Sendable { var id: UUID; var opened: Bool }
    var recent: [Outcome] = []
    /// Delivered discovery notices per "yyyy-MM-dd" and per "yyyy-MM-dd/daypart".
    var counts: [String: Int] = [:]

    mutating func delivered(_ id: UUID, day: String, daypart: MusicDaypart) {
        recent.append(Outcome(id: id, opened: false)); if recent.count > 20 { recent.removeFirst(recent.count - 20) }
        counts[day, default: 0] += 1; counts[day + "/" + daypart.rawValue, default: 0] += 1
        if counts.count > 40 { for k in counts.keys.sorted().dropLast(30) { counts[k] = nil } }
    }

    mutating func opened(_ id: UUID) { if let i = recent.firstIndex(where: { $0.id == id }) { recent[i].opened = true } }

    var ignoredStreak: Int { recent.reversed().prefix { !$0.opened }.count }
    /// Share opened, once there are enough to say.
    var openRate: Double? { recent.count >= 6 ? Double(recent.filter(\.opened).count) / Double(recent.count) : nil }
}

enum MusicNoticePolicy {
    /// How many discovery notices a day. A person who opens them hears more; one who ignores them hears less, down to one a day.
    static func dailyCap(_ s: MusicNoticeStats) -> Int {
        if s.ignoredStreak >= 8 { return 1 }
        if s.ignoredStreak >= 4 { return 2 }
        if let r = s.openRate { return r >= 0.4 ? 6 : r < 0.1 ? 2 : 4 }
        return 4
    }

    /// The share of the day's limit each part of the day may use.
    static func daypartCap(_ d: MusicDaypart) -> Int {
        switch d { case .morning: 2; case .afternoon: 1; case .evening: 2; case .night: 1 }
    }

    enum Decision: Equatable, Sendable {
        case drop(String)
        /// Kept in the inbox only.
        case inbox
        /// Also tells the person now.
        case deliver
    }

    struct Context: Sendable {
        var now: Date
        var calendar: Calendar = .current
        var prefs = MusicNoticePrefs()
        var stats = MusicNoticeStats()
        var mode: MusicListeningMode = .standard
        var privateSession = false
        var seenKeys: Set<String> = []
    }

    static func dayKey(_ d: Date, _ c: Calendar) -> String {
        let p = c.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0)
    }

    static func decide(_ n: MusicNotice, _ c: Context) -> Decision {
        if c.seenKeys.contains(n.key) { return .drop("same news already told") }
        let k = n.kind
        if !c.prefs.isOn(k.scenario) { return .drop("switched off") }
        let guest = c.mode == .guest
        if k.isPersonal, guest || c.privateSession { return .drop("personal notice in a private or guest session") }
        let hour = c.calendar.component(.hour, from: c.now)
        let part = MusicDaypart.of(hour: hour)
        let quietMode = quietModes.contains(c.mode)
        if k.isDiscovery {
            if quietMode || c.mode == .party || c.mode == .roadTrip { return .inbox }
            if c.prefs.isQuiet(hour: hour) { return .inbox }
            if !k.dayparts.isEmpty, !k.dayparts.contains(part) { return .inbox }
            let day = dayKey(c.now, c.calendar)
            if c.stats.counts[day, default: 0] >= dailyCap(c.stats) { return .inbox }
            if c.stats.counts[day + "/" + part.rawValue, default: 0] >= daypartCap(part) { return .inbox }
            return .deliver
        }
        // Answers: quiet modes keep them in the inbox unless something went wrong or the person is waiting on them.
        if quietMode, k != .downloadFailed, k != .sleepTimer { return .inbox }
        if c.prefs.isQuiet(hour: hour), !k.ignoresQuietHours { return .inbox }
        return .deliver
    }

    static let quietModes: Set<MusicListeningMode> = [.study, .practice, .classical, .audiophile, .album, .exhibition, .background]

    /// Background checks (looking up releases and episodes) are not made where the mode asks for little work or data.
    static func allowsBackgroundChecks(mode: MusicListeningMode, lowPower: Bool, metered: Bool) -> Bool {
        mode != .batterySaving && mode != .dataSaving && mode != .guest && !lowPower && !metered
    }

    /// Several notices of one kind waiting at once become one: "3 new releases", not three banners.
    static func merge(_ items: [MusicNotice]) -> [MusicNotice] {
        var order: [MusicNoticeKind] = []; var groups: [MusicNoticeKind: [MusicNotice]] = [:]
        for n in items { if groups[n.kind] == nil { order.append(n.kind) }; groups[n.kind, default: []].append(n) }
        return order.compactMap { kind in
            guard let g = groups[kind], var first = g.first else { return nil }
            guard g.count > 1 else { return first }
            let names = g.prefix(2).map(\.title).joined(separator: ", ")
            first.count = g.count
            switch kind {
            case .newRelease: first.title = Localized.string("%@ new releases", String(g.count))
            case .newEpisode: first.title = Localized.string("%@ new episodes", String(g.count))
            default: first.title = Localized.string("%@ updates", String(g.count))
            }
            first.body = g.count > 2 ? names + " " + Localized.string("and %@ more", String(g.count - 2)) : names
            first.key = g.map(\.key).sorted().joined(separator: "+")
            first.link = g.count == 1 ? first.link : nil
            return first
        }
    }

    /// "Your morning songs": the songs played most in this part of the day over the last 30 days, at least twice each.
    static func daypartSongs(history: [(uid: String, at: Date)], part: MusicDaypart, now: Date, calendar: Calendar = .current, limit: Int = 5) -> [String] {
        let since = now.addingTimeInterval(-30 * 86_400)
        var counts: [String: Int] = [:]
        for h in history where h.at >= since && h.at <= now && MusicDaypart.of(hour: calendar.component(.hour, from: h.at)) == part { counts[h.uid, default: 0] += 1 }
        return counts.filter { $0.value >= 2 }.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(limit).map(\.key)
    }

    /// The next round number of plays that was passed, if it is above the last one told.
    static func milestone(total: Int, last: Int) -> Int? {
        let marks = [100, 250, 500, 1_000, 2_500, 5_000, 10_000, 25_000, 50_000, 100_000]
        return marks.last { $0 <= total && $0 > last }
    }
}
