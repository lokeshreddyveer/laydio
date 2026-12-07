import SwiftUI
import Observation

struct Toast: Identifiable, Equatable {
    enum Kind { case info, success, warning, error }
    let id = UUID()
    let text: String
    let symbol: String
    let kind: Kind
    /// Label of an action button ("Undo"); its closure is kept by the center, so the toast stays Equatable.
    var actionTitle: String? = nil
    /// A second line under the message (a notice's body).
    var detail: String? = nil
    var duration: Double = 4.5
}

@MainActor @Observable
final class ToastCenter {
    private(set) var items: [Toast] = []

    private var actions: [UUID: @MainActor () -> Void] = [:]
    /// Called with every message shown, so it can be kept in the Activity inbox.
    var onShow: (@MainActor (Toast) -> Void)?
    func run(_ id: UUID) { let a = actions[id]; dismiss(id); a?() }

    func show(_ text: String, symbol: String = "info.circle.fill", kind: Toast.Kind = .info, duration: Double = 4.5, actionTitle: String? = nil, action: (@MainActor () -> Void)? = nil, detail: String? = nil, record: Bool = true) {
        let t = Toast(text: CredentialRedactor.redact(text), symbol: symbol, kind: kind, actionTitle: action == nil ? nil : actionTitle, detail: detail, duration: duration)
        if record { onShow?(t) }
        if let action { actions[t.id] = action }
        items.append(t)
        if items.count > 4 { let dropped = items.removeFirst(); actions[dropped.id] = nil }          // its action closure goes with it
        AccessibilityNotification.Announcement(t.text).post()
        Task { try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000)); dismiss(t.id) }
    }

    func dismiss(_ id: UUID) { items.removeAll { $0.id == id }; actions[id] = nil }
}

