import Foundation

enum MusicAutomixStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    /// Fades only, but placed at the real end of each song (after trailing silence). No tempo matching or filtering.
    case fadeOnly
    /// Beat-matched overlaps with a gentle hand-over of the low end.
    case smooth
    /// Beat-matched overlaps with a sharper, shorter low-end swap on a bar line.
    case club

    var id: String { rawValue }
    var title: String {
        switch self { case .fadeOnly: "Fade at the true end"; case .smooth: "Smooth"; case .club: "Club" }
    }
    var detail: String {
        switch self {
        case .fadeOnly: "A plain crossfade that starts when the music really ends, not when the file does."
        case .smooth: "Matches the beat and blends the bass over several bars."
        case .club: "Matches the beat and swaps the bass on a bar line."
        }
    }
}
