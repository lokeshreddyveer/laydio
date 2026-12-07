import Foundation

// From StreamSetu `Tests/REDDYTests/ArtworkAutoMatchTests.swift`: the test target's own lock box (it shadows the app's `Locked` inside the tests).
final class Locked<T>: @unchecked Sendable {
    private let lock = NSLock(); private var v: T
    init(_ v: T) { self.v = v }
    var value: T { lock.withLock { v } }
    func mutate(_ f: (inout T) -> Void) { lock.withLock { f(&v) } }
}
