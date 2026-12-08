import Foundation

struct MusicAutomixSettings: Codable, Equatable, Sendable {
    var enabled = false
    var style: MusicAutomixStyle = .smooth
    /// 0...1: how long the overlaps run and how far the next song's tempo may be stretched.
    var strength = 0.5

    init() {}
    init(enabled: Bool = false, style: MusicAutomixStyle = .smooth, strength: Double = 0.5) {
        self.enabled = enabled; self.style = style; self.strength = min(1, max(0, strength))
    }

    private enum CodingKeys: String, CodingKey { case enabled, style, strength }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        style = (try? c.decodeIfPresent(MusicAutomixStyle.self, forKey: .style)) ?? .smooth
        let s = try c.decodeIfPresent(Double.self, forKey: .strength) ?? 0.5
        strength = s.isFinite ? min(1, max(0, s)) : 0.5
    }
}
