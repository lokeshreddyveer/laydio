import Foundation

/// How much of Laydio's opening a launch plays, and when each beat of the full one lands. Plain values with no UI, so the rules are testable and
/// the picture and the haptics read the same clock.
enum LaydioOpeningStyle: Equatable, Sendable {
    /// The first launch: the whole sequence with its haptics.
    case full
    /// Every later cold launch: the same picture for the same length, no haptics.
    case brief
    /// Reduce Motion: the logo fades in and out, nothing moves.
    case still

    static func decide(firstLaunch: Bool, reduceMotion: Bool) -> LaydioOpeningStyle {
        reduceMotion ? .still : (firstLaunch ? .full : .brief)
    }

    /// Seconds until the opening has handed over to the app.
    var length: Double {
        switch self {
        case .full: LaydioOpeningBeats.total
        case .brief: LaydioOpeningBeats.total
        case .still: 0.7
        }
    }

    var playsHaptics: Bool { self == .full }
}

/// The keyframes of the full opening, in seconds from its start.
enum LaydioOpeningBeats {
    /// Awakening: the first pulse of light (one soft impulse).
    static let awaken = 0.0
    /// Rhythm: two beats the waves swell on (two light impulses).
    static let rhythm: [Double] = [0.5, 0.78]
    /// Identity: the waves have met and the mark lands (the distinct impact).
    static let reveal = 1.15
    /// The light sweep across the wordmark.
    static let sweepStart = 1.45, sweepEnd = 2.05
    /// Transition: the composition lifts into the app.
    static let liftStart = 2.3
    static let total = 2.8
}

/// Whether the opening has played before. The first full showing is recorded as it starts, so a launch that is cut short still counts.
enum LaydioOpeningLaunch {
    static let seenKey = "laydio.opening.seen.v1"
    static func isFirstLaunch(_ defaults: UserDefaults) -> Bool { !defaults.bool(forKey: seenKey) }
    static func markSeen(_ defaults: UserDefaults) { defaults.set(true, forKey: seenKey) }
}
