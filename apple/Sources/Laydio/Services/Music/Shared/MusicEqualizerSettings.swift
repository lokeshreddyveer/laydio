import Foundation

struct MusicEqualizerSettings: Codable, Equatable, Sendable {
    var enabled = false
    /// Gains in dB for the seven bands, each -12...12.
    var bands: [Double] = Array(repeating: 0, count: MusicEqualizerMath.bandCentres.count)
    /// The tone pad: -1...1 on each axis. Bass is the horizontal axis, treble the vertical one; the corners are +/-9 dB.
    var padBass = 0.0
    var padTreble = 0.0
    var spatial = MusicSpatialSettings()
    /// Lower the whole curve by its highest boost so a boost never clips. On unless the person turns it off.
    var autoPreamp = true
    /// Bands placed by hand, after the seven fixed ones (up to `MusicParametricBand.slots`).
    var parametric: [MusicParametricBand] = []
    /// -1 (left only) ... 1 (right only). Works with or without the curve.
    var balance = 0.0
    /// Both ears hear the same mix: the sides are folded into the middle.
    var mono = false

    static let gainRange = -12.0...12.0
    static let padRange = -1.0...1.0
    init() {}

    private enum CodingKeys: String, CodingKey { case enabled, bands, padBass, padTreble, spatial, autoPreamp, parametric, balance, mono }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        let b = try c.decodeIfPresent([Double].self, forKey: .bands) ?? []
        bands = b.count == MusicEqualizerMath.bandCentres.count ? b.map { $0.isFinite ? min(12, max(-12, $0)) : 0 } : Array(repeating: 0, count: MusicEqualizerMath.bandCentres.count)
        let pb = try c.decodeIfPresent(Double.self, forKey: .padBass) ?? 0
        let pt = try c.decodeIfPresent(Double.self, forKey: .padTreble) ?? 0
        padBass = pb.isFinite ? min(1, max(-1, pb)) : 0
        padTreble = pt.isFinite ? min(1, max(-1, pt)) : 0
        spatial = try c.decodeIfPresent(MusicSpatialSettings.self, forKey: .spatial) ?? MusicSpatialSettings()
        autoPreamp = try c.decodeIfPresent(Bool.self, forKey: .autoPreamp) ?? true
        parametric = Array(((try? c.decodeIfPresent([MusicParametricBand].self, forKey: .parametric)) ?? []).filter(\.isValid).prefix(MusicParametricBand.slots))
        let bal = try c.decodeIfPresent(Double.self, forKey: .balance) ?? 0
        balance = bal.isFinite ? min(1, max(-1, bal)) : 0
        mono = try c.decodeIfPresent(Bool.self, forKey: .mono) ?? false
    }

    func validate() throws {
        guard bands.count == MusicEqualizerMath.bandCentres.count, bands.allSatisfy({ $0.isFinite && Self.gainRange.contains($0) }),
              padBass.isFinite, padTreble.isFinite, Self.padRange.contains(padBass), Self.padRange.contains(padTreble),
              spatial.amount.isFinite, MusicSpatialSettings.range.contains(spatial.amount),
              parametric.count <= MusicParametricBand.slots, parametric.allSatisfy(\.isValid), balance.isFinite, (-1.0...1.0).contains(balance) else { throw MusicEffectError.invalidValues }
    }

    var isValid: Bool { (try? validate()) != nil }

    /// The curve changes the sound: on, and at least one band or pad value away from zero.
    var curveIsAudible: Bool { enabled && (bands.contains { abs($0) >= 0.05 } || parametric.contains(where: \.isAudible) || abs(padBass) >= 0.01 || abs(padTreble) >= 0.01) }

    /// The equalizer chain has work to do (curve or widening). Used to decide whether playback must go through the audio engine.
    var needsEngine: Bool { curveIsAudible || spatial.isAudible || mono || abs(balance) >= 0.01 }

    var presetID: String? { MusicEqualizerPresets.matching(bands)?.id }

    mutating func apply(_ p: MusicEqualizerPreset) { bands = p.gains; padBass = 0; padTreble = 0; parametric = []; enabled = true }
    mutating func reset() { self = MusicEqualizerSettings() }
}
