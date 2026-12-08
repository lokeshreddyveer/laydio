import Foundation

/// Day and hour numbers in the person's own calendar. Day 0 is 1970-01-01 local; the maths follows the zone's offset at that moment.
struct MusicDayMath: Sendable {
    var calendar: Calendar
    init(calendar: Calendar = .current) { self.calendar = calendar }

    private func local(_ d: Date) -> Double { d.timeIntervalSince1970 + Double(calendar.timeZone.secondsFromGMT(for: d)) }
    func day(_ d: Date) -> Int { Int((local(d) / 86_400).rounded(.down)) }
    func hour(_ d: Date) -> Int { let s = local(d); return Int(((s - (s / 86_400).rounded(.down) * 86_400) / 3_600).rounded(.down)) }
    /// A running hour number: day * 24 + hour.
    func hourIndex(_ d: Date) -> Int { day(d) * 24 + hour(d) }
    /// 0 = Sunday ... 6 = Saturday. Day 0 (1970-01-01) was a Thursday.
    static func weekday(ofDay day: Int) -> Int { (((day + 4) % 7) + 7) % 7 }
}
