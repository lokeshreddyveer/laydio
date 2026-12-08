import Foundation

struct MusicReverbSettings: Codable, Equatable, Sendable {
    var enabled = false
    /// Room number 1...6.
    var preset = 3
    /// Level of the untouched signal, 0...100.
    var dry = 100.0
    /// Level of the reverberant signal ("Amount"), 0...100.
    var wet = 25.0
    /// Nominal decay in seconds, 0.1...10.
    var decay = 1.1
    /// Delay of the wet path only, 0...200 ms.
    var preDelay = 0.0
    /// High cut on the wet path, 500...20000 Hz.
    var damping = 8000.0
    /// Level of the first 80 ms relative to the tail, 0...100 percent.
    var reflections = 100.0

    static let dryRange = 0.0...100.0
    static let wetRange = 0.0...100.0
    static let decayRange = 0.1...10.0
    static let preDelayRange = 0.0...200.0
    static let dampingRange = 500.0...20_000.0
    static let reflectionsRange = 0.0...100.0

    init() {}

    init(enabled: Bool = false, preset: Int = 3, dry: Double = 100, wet: Double = 25, decay: Double = 1.1,
         preDelay: Double = 0, damping: Double = 8000, reflections: Double = 100) {
        self.enabled = enabled; self.preset = preset; self.dry = dry; self.wet = wet
        self.decay = decay; self.preDelay = preDelay; self.damping = damping; self.reflections = reflections
    }

    private enum CodingKeys: String, CodingKey { case enabled, preset, dry, wet, decay, preDelay, damping, reflections }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = MusicReverbSettings()
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? d.enabled
        preset = try c.decodeIfPresent(Int.self, forKey: .preset) ?? d.preset
        dry = try c.decodeIfPresent(Double.self, forKey: .dry) ?? d.dry
        wet = try c.decodeIfPresent(Double.self, forKey: .wet) ?? d.wet
        decay = try c.decodeIfPresent(Double.self, forKey: .decay) ?? d.decay
        preDelay = try c.decodeIfPresent(Double.self, forKey: .preDelay) ?? d.preDelay
        damping = try c.decodeIfPresent(Double.self, forKey: .damping) ?? d.damping
        reflections = try c.decodeIfPresent(Double.self, forKey: .reflections) ?? d.reflections
    }

    var room: MusicReverbRoom { MusicReverbRoom(rawValue: preset) ?? .largeRoom }

    /// The reverb is heard only when it is on and the wet level is above zero.
    var isAudible: Bool { enabled && wet > 0 }

    var isValid: Bool {
        MusicReverbRoom(rawValue: preset) != nil
            && Self.dryRange.contains(dry) && Self.wetRange.contains(wet) && Self.decayRange.contains(decay)
            && Self.preDelayRange.contains(preDelay) && Self.dampingRange.contains(damping) && Self.reflectionsRange.contains(reflections)
    }

    /// Integer fields must be whole numbers when a preset is read from disk.
    var integersAreWhole: Bool {
        [Double(preset), dry, wet, preDelay, damping, reflections].allSatisfy { $0.rounded() == $0 }
    }
}
