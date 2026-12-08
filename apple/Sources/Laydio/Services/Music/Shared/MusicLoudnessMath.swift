import Foundation

/// Loudness maths with no audio or disk in it, so it can be tested directly.
enum MusicLoudnessMath {
    /// Where tracks are brought to. -7 LUFS matches what the big streaming services play at; -14 would sound about 6 dB quieter.
    static let targetLUFS: Double = -7
    /// A reported loudness is measured against -14 LUFS: the absolute value is the report minus 14.
    static let reportedOffsetLUFS: Double = -14
    static let minGainDB: Double = -24
    /// Boosting more than this flattened dynamic masters in listening tests, and +3 still closes most of the gap to quiet old masters.
    static let maxGainDB: Double = 3
    /// A correction smaller than this is not applied at all (no 0 dB filter is inserted).
    static let deadZoneDB: Double = 0.05
    /// Fixed attenuation applied to every track on the player path that cannot exceed full scale, so a boost of up to `maxGainDB` is
    /// possible by starting this far below it. The engine path boosts for real and has a limiter instead.
    static let headroomDB: Double = 3
    /// ReplayGain 2 aims at -18 LUFS; iTunes Sound Check at about -16.
    static let replayGainReferenceLUFS: Double = -18
    static let soundCheckReferenceLUFS: Double = -16

    /// The correction that brings a track of the given absolute loudness to the target, clamped to -24...+3 dB. Zero (no filter) when
    /// the correction is under 0.05 dB or the loudness is unknown.
    static func gainDB(loudness: Double, target: Double = targetLUFS) -> Double {
        guard loudness.isFinite else { return 0 }
        let g = min(maxGainDB, max(minGainDB, target - loudness))
        return abs(g) < deadZoneDB ? 0 : g
    }

    /// Same rule for a loudness a service reported (measured against -14 LUFS).
    static func gainDB(reported: Double) -> Double {
        guard reported.isFinite else { return 0 }
        return gainDB(loudness: reported + reportedOffsetLUFS)
    }

    /// Any boost carries a peak limiter whose threshold is full scale; cuts never need one.
    static func needsLimiter(gainDB: Double) -> Bool { gainDB > 0 }

    /// True when the change is big enough to touch the audio at all.
    static func isAudible(change db: Double) -> Bool { abs(db) >= deadZoneDB }

    /// The AVPlayer volume factor for a gain: always 1.0 or lower.
    static func volumeFactor(gainDB: Double) -> Float {
        let total = min(maxGainDB, max(minGainDB, gainDB)) - headroomDB
        return Float(min(1, max(0, pow(10, total / 20))))
    }

    /// The linear amplitude for a gain on the engine path (no headroom: the limiter catches peaks).
    static func engineAmplitude(gainDB: Double) -> Float {
        Float(pow(10, min(maxGainDB, max(minGainDB, gainDB)) / 20))
    }

    /// The factor used while normalising with a track whose loudness is not known yet: the baseline alone.
    static var baselineFactor: Float { volumeFactor(gainDB: 0) }

    /// "-6.54 dB", "+3.2 dB" or "-6.54" give the number; anything else is nil.
    static func parseReplayGain(_ text: String) -> Double? {
        let cleaned = text.lowercased().replacingOccurrences(of: "db", with: "").trimmingCharacters(in: .whitespaces)
        guard let v = Double(cleaned), v.isFinite, abs(v) < 60 else { return nil }
        return v
    }

    /// The iTunNORM tag is ten hex words. The first two are the Sound Check adjustments for the left and right channel, as
    /// `1000 * 10^(-gain/10)`. The larger word (the smaller gain) is used so the result never clips. Returns the gain in dB.
    static func parseITunNorm(_ text: String) -> Double? {
        let words = text.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init)
        guard words.count >= 2, let a = UInt32(words[0], radix: 16), let b = UInt32(words[1], radix: 16) else { return nil }
        let w = Double(max(a, b))
        guard w > 0 else { return nil }
        let gain = -10 * log10(w / 1000)
        return gain.isFinite && abs(gain) < 60 ? gain : nil
    }

    static func loudness(replayGainDB: Double) -> Double { replayGainReferenceLUFS - replayGainDB }
    static func loudness(soundCheckGainDB: Double) -> Double { soundCheckReferenceLUFS - soundCheckGainDB }
}
