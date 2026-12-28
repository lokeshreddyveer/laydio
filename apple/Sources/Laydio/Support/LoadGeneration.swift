import Foundation

/// Tells which of several overlapping loads is the newest, so an earlier one that finishes late (usually because it was cancelled) does not clear
/// the "loading" state or the result of the load that replaced it.
struct LoadGeneration {
    private(set) var current = 0

    /// Starts a load and returns its token.
    mutating func begin() -> Int { current += 1; return current }

    /// Whether this token is still the newest load.
    func isCurrent(_ token: Int) -> Bool { token == current }
}

/// Lets one run of a repeatable action go at a time: a second request while one is running is turned away.
struct OneAtATime {
    private(set) var running = false
    private(set) var started = 0

    /// True when the caller may go ahead; it must call `finish()` when done.
    mutating func begin() -> Bool {
        guard !running else { return false }
        running = true; started += 1
        return true
    }
    mutating func finish() { running = false }
}
