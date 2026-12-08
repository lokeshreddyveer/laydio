import Foundation

struct MusicEffectSettings: Codable, Equatable, Sendable {
    /// Tempo (speed) 0.5...2 on a 0.05 grid in the UI.
    var speed = 1.0
    /// Pitch in semitones, -12...12, independent of tempo.
    var semitones = 0
    var reverb = MusicReverbSettings()

    static let speedRange = 0.5...2.0
    static let semitoneRange = -12...12
    static let speedStep = 0.05
    static let original = MusicEffectSettings()
    /// The speed steps offered for podcast episodes, sharing the same session tempo.
    static let podcastSpeeds: [Double] = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2]

    init() {}

    init(speed: Double = 1, semitones: Int = 0, reverb: MusicReverbSettings = MusicReverbSettings()) {
        self.speed = speed; self.semitones = semitones; self.reverb = reverb
    }

    private enum CodingKeys: String, CodingKey { case speed, semitones, reverb }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        speed = try c.decodeIfPresent(Double.self, forKey: .speed) ?? 1
        semitones = try c.decodeIfPresent(Int.self, forKey: .semitones) ?? 0
        reverb = try c.decodeIfPresent(MusicReverbSettings.self, forKey: .reverb) ?? MusicReverbSettings()
    }

    /// Rejects the whole set when any value is outside its range, NaN or infinite.
    func validate() throws {
        guard speed.isFinite, Self.speedRange.contains(speed), Self.semitoneRange.contains(semitones) else { throw MusicEffectError.invalidValues }
        let r = reverb
        guard [r.dry, r.wet, r.decay, r.preDelay, r.damping, r.reflections].allSatisfy(\.isFinite), r.isValid else { throw MusicEffectError.invalidValues }
    }

    var isValid: Bool { (try? validate()) != nil }
    var isOriginal: Bool { self == .original }

    /// True whenever something is set, so the effects button can stay lit and a forgotten setting is noticeable.
    var isActive: Bool { speed != 1 || semitones != 0 || reverb.enabled }

    /// 2^(n/12).
    var pitchFactor: Double { pow(2, Double(semitones) / 12) }

    /// Pitch and reverb need the audio-engine path; tempo alone stays on the plain player.
    var needsEngine: Bool { semitones != 0 || reverb.isAudible }

    /// Whether two settings sound the same. Reverb details are ignored while reverb is off or silent.
    func sameSound(as o: MusicEffectSettings) -> Bool {
        guard speed == o.speed, semitones == o.semitones else { return false }
        if !reverb.enabled && !o.reverb.enabled { return true }
        return reverb == o.reverb
    }

    /// Picking a room turns reverb on and resets the decay to that room's own length; every other reverb value stays.
    mutating func chooseRoom(_ room: MusicReverbRoom) {
        reverb.enabled = true
        reverb.preset = room.rawValue
        reverb.decay = room.naturalDecay
    }

    /// The same settings with tempo forced to normal (a listening room refuses tempo changes).
    func inRoom() -> MusicEffectSettings { var s = self; s.speed = 1; return s }

    /// "1.20x" or "Normal".
    static func speedLabel(_ s: Double) -> String { abs(s - 1) < 0.001 ? "Normal" : String(format: "%.2fx", s) }

    /// "+3", "-3" or "0".
    static func pitchLabel(_ n: Int) -> String { n > 0 ? "+\(n)" : "\(n)" }

    /// Snaps a tempo to the 0.05 grid inside 0.5...2.
    static func snappedSpeed(_ v: Double) -> Double {
        guard v.isFinite else { return 1 }
        return min(2, max(0.5, (v / speedStep).rounded() * speedStep))
    }
}
