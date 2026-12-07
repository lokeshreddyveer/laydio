#if os(iOS)
import Foundation
import ActivityKit

/// The Live Activity (lock screen and Dynamic Island) for the song that is playing. The app starts, updates and ends it; the widget extension draws it.
struct LaydioPlayAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        var artist: String
        var isPlaying: Bool
        var position: Double
        var duration: Double
        /// When `position` was sampled (seconds since 1970).
        var stamp: Double

        /// The span the progress bar counts through while the song plays: it starts "position" seconds before `stamp`.
        var timerRange: ClosedRange<Date>? {
            guard isPlaying, duration > 0 else { return nil }
            let start = Date(timeIntervalSince1970: stamp - position)
            return start...start.addingTimeInterval(duration)
        }
    }
    var name: String = "Laydio"
}
#endif
