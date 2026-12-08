import Foundation

/// One band the person places by hand: where it sits, how much it lifts or cuts, and how wide it is.
struct MusicParametricBand: Codable, Equatable, Sendable, Identifiable {
    enum Shape: String, Codable, Sendable, CaseIterable { case bell, lowShelf, highShelf }
    var id = UUID()
    var shape = Shape.bell
    var hz = 1_000.0
    var gainDB = 0.0
    var q = 1.0
    var enabled = true

    static let hzRange = 20.0...20_000.0
    static let gainRange = -12.0...12.0
    static let qRange = 0.3...10.0
    static let slots = 6

    var isValid: Bool {
        hz.isFinite && gainDB.isFinite && q.isFinite && Self.hzRange.contains(hz) && Self.gainRange.contains(gainDB) && Self.qRange.contains(q)
    }
    var isAudible: Bool { enabled && abs(gainDB) >= 0.05 }
}
