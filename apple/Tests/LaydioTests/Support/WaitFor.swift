import Foundation

/// Polls until `condition` holds, for at most `seconds`. True when it held. Stands in for a fixed sleep that guessed how long background work takes:
/// a slow machine waits longer instead of failing, and a fast one does not wait at all.
@discardableResult
func waitFor(_ seconds: Double = 5, isolation: isolated (any Actor)? = #isolation, _ condition: () async -> Bool) async -> Bool {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
        if await condition() { return true }
        try? await Task.sleep(nanoseconds: 5_000_000)
    }
    return await condition()
}
