import Foundation

/// The path a call to YouTube goes out over. A lookup asks once and asks again only when the first try failed or was too slow; a bot refusal is never re-asked.
enum IPFamily: String, Sendable { case v4, v6
    var other: IPFamily { self == .v4 ? .v6 : .v4 }
}

final class YouTubeNetworkPath: @unchecked Sendable {
    static let shared = YouTubeNetworkPath()
    /// The family the current call is made over; the transport reads it. Set only by `run`.
    @TaskLocal static var forced: IPFamily?

    /// How long the first family may take before the other one is asked.
    let firstTryTimeout: TimeInterval
    private let lock = NSLock()
    private var current: IPFamily
    private(set) var switches = 0

    init(preferred: IPFamily = .v4, firstTryTimeout: TimeInterval = 4) {
        self.current = preferred; self.firstTryTimeout = firstTryTimeout
    }

    var preferred: IPFamily { lock.withLock { current } }
    func prefer(_ f: IPFamily) { lock.withLock { if current != f { current = f; switches += 1 } } }

    struct Answer: @unchecked Sendable {
        var response: YTMResponse?
        /// The family that gave the answer that was used (nil when none did).
        var family: IPFamily?
        /// YouTube answered with its "not a bot" refusal. A refusal is final: it is not tried again over the other route, so one refusal (on the first request, or on the second after the first failed) is what closes the gate.
        var refusedEverywhere: Bool
        var requests: Int
    }

    /// YouTube's "confirm you're not a bot" answer to a player request.
    static func isBotRefusal(_ r: YTMResponse) -> Bool {
        let s = r.dict["playabilityStatus"] as? [String: Any]
        return YouTubeBotGate.isBotCheck(status: s?["status"] as? String ?? "", reason: s?["reason"] as? String ?? "")
    }

    private struct Attempt: @unchecked Sendable { var response: YTMResponse? }

    /// Asks once; a second time only when the first request failed or took longer than `firstTryTimeout` (a broken or slow path). At most two requests.
    /// A "confirm you're not a bot" refusal is final: Laydio does not ask again over another route to get past it (that would evade YouTube's access check).
    func run(bothFamilies: Bool = true, _ call: @escaping @Sendable () async throws -> YTMResponse) async -> Answer {
        let first = preferred
        let r1 = await attempt(first, call)
        if let r1, !Self.isBotRefusal(r1) { return Answer(response: r1, family: first, refusedEverywhere: false, requests: 1) }
        if let r1, Self.isBotRefusal(r1) { return Answer(response: r1, family: nil, refusedEverywhere: true, requests: 1) }
        if !bothFamilies { return Answer(response: r1, family: nil, refusedEverywhere: false, requests: 1) }
        if Task.isCancelled { return Answer(response: r1, family: nil, refusedEverywhere: false, requests: 1) }
        let second = first.other
        let r2 = await attempt(second, call)
        if let r2, !Self.isBotRefusal(r2) { prefer(second); return Answer(response: r2, family: second, refusedEverywhere: false, requests: 2) }
        // Neither attempt gave a usable answer.
        return Answer(response: r2 ?? r1, family: nil, refusedEverywhere: r2.map(Self.isBotRefusal) == true, requests: 2)
    }

    private func attempt(_ family: IPFamily, _ call: @escaping @Sendable () async throws -> YTMResponse) async -> YTMResponse? {
        let box = FirstResult<Attempt>()
        let work = Task { let r = try? await YouTubeNetworkPath.$forced.withValue(family) { try await call() }; box.resolve(Attempt(response: r)) }
        let timer = Task { try? await Task.sleep(nanoseconds: UInt64(firstTryTimeout * 1_000_000_000)); box.resolve(Attempt(response: nil)) }
        let got: Attempt = await withTaskCancellationHandler { await box.value() } onCancel: { work.cancel(); timer.cancel(); box.resolve(Attempt(response: nil)) }
        timer.cancel()
        work.cancel()          // a call still waiting when the time ran out is let go; one that finished is unaffected
        return got.response
    }
}
