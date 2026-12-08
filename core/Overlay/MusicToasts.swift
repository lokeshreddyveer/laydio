/// Portable stand-in: the Android or Windows UI sets `sink` and draws the message its own way.
@MainActor final class MusicToasts {
    static let shared = MusicToasts()
    enum Kind: Sendable { case info, success, error }
    var sink: ((String, Kind, String?, (@MainActor () -> Void)?) -> Void)?
    func show(_ text: String, kind: Kind = .info, actionTitle: String? = nil, action: (@MainActor () -> Void)? = nil) { sink?(text, kind, actionTitle, action) }
}
