import Foundation

struct MusicSpatialSettings: Codable, Equatable, Sendable {
    var enabled = false
    /// 0...1: how much the side signal is boosted (0 = off, 1 = 2.5 times).
    var amount = 0.5
    static let range = 0.0...1.0
    init() {}

    private enum CodingKeys: String, CodingKey { case enabled, amount }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        let a = try c.decodeIfPresent(Double.self, forKey: .amount) ?? 0.5
        amount = a.isFinite ? min(1, max(0, a)) : 0.5
    }
    var isAudible: Bool { enabled && amount > 0.001 }
}
