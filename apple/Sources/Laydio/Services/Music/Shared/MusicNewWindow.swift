import Foundation

/// How far back "new" reaches. A window is real only where a source dates its releases to the day: JioSaavn (the Indian languages) and ListenBrainz (every language, by the writing system of its titles).
/// A release dated to the month or the year only is never claimed for a window it might not belong to.
enum MusicNewWindow: String, CaseIterable, Sendable, Hashable {
    case week, month, quarter, year

    var days: Int { switch self { case .week: 7; case .month: 30; case .quarter: 90; case .year: 365 } }
    var title: String {
        switch self {
        case .week: Localized.string("This week")
        case .month: Localized.string("This month")
        case .quarter: Localized.string("3 months")
        case .year: Localized.string("This year")
        }
    }
}
