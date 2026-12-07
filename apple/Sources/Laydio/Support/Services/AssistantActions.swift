import Foundation

// From Laydio `Services/AssistantActions.swift`: only the outcome type the Music assistant bridge reports with. The rest of that file is IPTV-only.

/// What an assistant action ended in.
enum AssistantOutcome: Equatable {
    /// It worked, with a sentence to say when there is something worth saying.
    case done(String?)
    case failed(String)
    var isDone: Bool { if case .done = self { true } else { false } }
    var message: String? { switch self { case .done(let m): m; case .failed(let m): m } }
}
