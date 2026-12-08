import SwiftUI

extension MusicSettingsTab {
    /// The tile colour of the pane in the Mac sidebar, as System Settings gives each pane its own.
    var tileColor: Color {
        switch self {
        case .general: Color(white: 0.55); case .playback: Color(red: 0.96, green: 0.27, blue: 0.36); case .lyrics: Color(red: 0.62, green: 0.35, blue: 0.9)
        case .plugins: Color(red: 0.2, green: 0.52, blue: 0.98); case .data: Color(red: 0.25, green: 0.74, blue: 0.4); case .devices: Color(red: 0.2, green: 0.7, blue: 0.85)
        case .privacy: Color(red: 0.35, green: 0.4, blue: 0.95)
        }
    }
}
