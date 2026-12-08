import Foundation

/// The six reverb rooms. Each has its own synthesised response (see `MusicReverbIR`) and, as a fallback, the Apple factory preset of the same name.
enum MusicReverbRoom: Int, CaseIterable, Codable, Sendable, Identifiable {
    case smallRoom = 1, mediumRoom, largeRoom, mediumHall, largeHall, plate

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .smallRoom: "Small room"; case .mediumRoom: "Medium room"; case .largeRoom: "Large room"
        case .mediumHall: "Medium hall"; case .largeHall: "Large hall"; case .plate: "Plate"
        }
    }

    /// How long the room rings by itself, in seconds. Choosing a room sets the decay to this.
    var naturalDecay: Double {
        switch self {
        case .smallRoom: 0.4; case .mediumRoom: 0.7; case .largeRoom: 1.1
        case .mediumHall: 1.8; case .largeHall: 3.2; case .plate: 1.8
        }
    }
}
