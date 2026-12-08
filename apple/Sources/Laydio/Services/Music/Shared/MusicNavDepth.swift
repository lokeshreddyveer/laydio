import Foundation

/// Back and forward depth inside Music, as the shell's `MusicNavHistory` reports it (`history.depth`). Entering Music starts both at 0; a step moves by its sign; any other navigation adds 1 to the depth and
/// forgets what was ahead.
struct MusicNavDepth: Equatable, Sendable {
    private(set) var depth = 0
    private(set) var deepest = 0

    init(depth: Int = 0, deepest: Int = 0) {
        let top = max(0, deepest)
        self.deepest = top
        self.depth = min(max(0, depth), top)
    }

    var canGoBack: Bool { depth > 0 }
    var canGoForward: Bool { depth < deepest }

    mutating func reset() { depth = 0; deepest = 0 }
    mutating func navigated() { depth += 1; deepest = depth }
    mutating func step(_ delta: Int) { depth = min(max(0, depth + delta), deepest) }
}
