import Foundation
import Observation

/// Laydio's app-wide observable state: the toast centre every screen reports through.
@MainActor @Observable
final class AppState {
    let toasts = ToastCenter()
}
