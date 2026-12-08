import Foundation

enum MusicReleaseDate {
    /// How exactly a release is dated.
    enum Precision: Int, Comparable, Sendable { case year = 0, month, day
        static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    }
    struct Parsed: Equatable, Sendable { var start: Date; var end: Date; var precision: Precision }

    /// All dates are read and compared in UTC, so the same release is in the same window wherever the person is.
    static let calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()

    /// "2026-11-19", "2026-11", "2026", or a full timestamp ("2026-11-19T10:00:00Z"). Anything else, or a date that does not exist, is nil.
    static func parse(_ raw: String?) -> Parsed? {
        guard let t = raw?.trimmingCharacters(in: .whitespacesAndNewlines), t.count >= 4, t.count <= 40 else { return nil }
        let parts = t.prefix(10).split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        guard let y = Int(parts[0]), parts[0].count == 4, (1900...2200).contains(y) else { return nil }
        func make(_ y: Int, _ m: Int, _ d: Int) -> Date? {
            var c = DateComponents(); c.year = y; c.month = m; c.day = d
            guard let date = calendar.date(from: c), calendar.component(.month, from: date) == m else { return nil }          // 2026-02-31 is not a date
            return date
        }
        if parts.count == 1 || (parts.count == 2 && parts[1].isEmpty) {
            guard let s = make(y, 1, 1), let e = make(y, 12, 31) else { return nil }
            return Parsed(start: s, end: e, precision: .year)
        }
        guard let m = Int(parts[1]), (1...12).contains(m) else { return nil }
        if parts.count == 2 {
            guard let s = make(y, m, 1), let e = calendar.date(byAdding: DateComponents(month: 1, day: -1), to: s) else { return nil }
            return Parsed(start: s, end: e, precision: .month)
        }
        guard parts.count == 3, let d = Int(parts[2]), (1...31).contains(d), let date = make(y, m, d) else { return nil }
        return Parsed(start: date, end: date, precision: .day)
    }

    /// Whether a release belongs in a window. A day is judged exactly (a release dated tomorrow still counts: time zones). A month counts only when all of it lies after the window began, so a release dated
    /// "2026-11" is never shown under "This week" (its first day is older than a week) but is under "This month" once the month began less than 30 days ago. A year counts under "This year" only, and only for the current calendar year.
    /// Whether a date a feed gives should replace the one a release already has: it must read as a date and be at least as exact (a day is not replaced by a year).
    static func isAsExact(_ new: String?, as old: String?) -> Bool {
        guard let n = parse(new) else { return false }
        guard let o = parse(old) else { return true }
        return n.precision >= o.precision
    }

    static func isWithin(_ raw: String?, _ w: MusicNewWindow, now: Date = Date()) -> Bool {
        guard let p = parse(raw) else { return false }
        let from = now.addingTimeInterval(-Double(w.days) * 86_400), until = now.addingTimeInterval(86_400)
        switch p.precision {
        case .day: return p.start >= calendar.startOfDay(for: from) && p.start <= until
        case .month: return p.start >= calendar.startOfDay(for: from) && p.start <= until          // the whole month lies after the window began (the current month counts: it cannot be dated later than today)
        case .year: return w == .year && calendar.component(.year, from: p.start) == calendar.component(.year, from: now)
        }
    }

    /// Newest first by the earliest moment the date can mean ("2026" is read as 1 January, so a release dated to the day this year ranks above it); at the same moment the more exactly dated one first. Undated releases sort last.
    static func sortKey(_ raw: String?) -> (Double, Int) {
        guard let p = parse(raw) else { return (-.infinity, 0) }
        return (p.start.timeIntervalSince1970, p.precision.rawValue)
    }
}
