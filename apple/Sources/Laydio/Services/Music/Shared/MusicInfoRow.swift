import Foundation

struct MusicInfoRow: Equatable, Sendable, Identifiable {
    var label: String
    var value: String
    var id: String { label }
}
