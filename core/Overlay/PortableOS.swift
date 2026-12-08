// Stand-ins for the few `os` types the shared code uses.
#if !canImport(os)
import Foundation

final class OSAllocatedUnfairLock<State>: @unchecked Sendable {
    private let lock = NSLock()
    private var state: State
    init(initialState: State) { state = initialState }
    func withLock<R>(_ body: (inout State) throws -> R) rethrows -> R {
        lock.lock(); defer { lock.unlock() }
        return try body(&state)
    }
}

struct OSSignpostIntervalState: Sendable {}
struct OSSignpostID: Sendable {}

/// Signposts are an Instruments feature; here they do nothing.
struct OSSignposter: Sendable {
    init(subsystem: String, category: String) {}
    func makeSignpostID() -> OSSignpostID { OSSignpostID() }
    func beginInterval(_ name: StaticString, id: OSSignpostID) -> OSSignpostIntervalState { OSSignpostIntervalState() }
    func endInterval(_ name: StaticString, _ state: OSSignpostIntervalState) {}
}

typealias CFAbsoluteTime = Double
func CFAbsoluteTimeGetCurrent() -> CFAbsoluteTime { Date().timeIntervalSinceReferenceDate }
#endif
