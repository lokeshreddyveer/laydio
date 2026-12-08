import Foundation

enum MusicEqualizerMath {
    /// Seven centres, about 1.3 octaves apart. The lowest and highest are shelves, the five between are bells.
    static let bandCentres: [Double] = [50, 125, 320, 800, 2_000, 5_000, 12_000]
    /// A bell this wide (in octaves) just touches its neighbours, so a flat boost across all bands stays smooth.
    static let bellOctaves = 1.2
    /// A bell's width in octaves for a given Q (the audio unit takes octaves).
    static func octaves(fromQ q: Double) -> Double { 2 * asinh(1 / (2 * max(0.05, q))) / log(2) }
    static let padBassHz = 120.0
    static let padTrebleHz = 7_000.0
    /// The pad corner is this many dB.
    static let padDB = 9.0
    /// Take off this share of the curve's peak boost as make-up gain. All of it would make every boost sound like the song got quieter;
    /// none would send boosts into the limiter. 60% leaves a small net lift that the limiter after the chain catches.
    static let makeupShare = 0.6

    enum Kind: Equatable, Sendable { case lowShelf, bell, highShelf }
    struct Section: Equatable, Sendable {
        var kind: Kind
        var hz: Double
        var gainDB: Double
        var q: Double
    }

    /// Every section of the curve in the fixed order the audio unit uses: seven bands, then the pad's bass and treble shelves.
    static func sections(_ s: MusicEqualizerSettings) -> [Section] {
        var out: [Section] = []
        for (i, hz) in bandCentres.enumerated() {
            let kind: Kind = i == 0 ? .lowShelf : (i == bandCentres.count - 1 ? .highShelf : .bell)
            let gain = s.enabled && i < s.bands.count ? s.bands[i] : 0
            out.append(Section(kind: kind, hz: hz, gainDB: gain, q: kind == .bell ? 1 / (2 * sinh(log(2) / 2 * bellOctaves)) : 0.7))
        }
        out.append(Section(kind: .lowShelf, hz: padBassHz, gainDB: s.enabled ? s.padBass * padDB : 0, q: 0.7))
        out.append(Section(kind: .highShelf, hz: padTrebleHz, gainDB: s.enabled ? s.padTreble * padDB : 0, q: 0.7))
        // The hand-placed bands always fill the same slots, so the audio unit never changes shape; an unused slot sits at 0 dB.
        for i in 0..<MusicParametricBand.slots {
            guard i < s.parametric.count else { out.append(Section(kind: .bell, hz: 1_000, gainDB: 0, q: 1)); continue }
            let p = s.parametric[i]
            let kind: Kind = p.shape == .bell ? .bell : (p.shape == .lowShelf ? .lowShelf : .highShelf)
            out.append(Section(kind: kind, hz: p.hz, gainDB: s.enabled && p.enabled ? p.gainDB : 0, q: kind == .bell ? p.q : min(1.2, max(0.3, p.q))))
        }
        return out
    }

    /// Magnitude in dB of one biquad section at `hz` (the standard audio-EQ shelf and peaking filters).
    static func magnitudeDB(_ sec: Section, at hz: Double, sampleRate: Double = 44_100) -> Double {
        guard abs(sec.gainDB) > 0.0001 else { return 0 }
        let a = pow(10, sec.gainDB / 40)
        let w0 = 2 * Double.pi * min(sec.hz, sampleRate * 0.45) / sampleRate
        let cw = cos(w0), alpha = sin(w0) / (2 * sec.q)
        var b0 = 0.0, b1 = 0.0, b2 = 0.0, a0 = 1.0, a1 = 0.0, a2 = 0.0
        switch sec.kind {
        case .bell:
            b0 = 1 + alpha * a; b1 = -2 * cw; b2 = 1 - alpha * a
            a0 = 1 + alpha / a; a1 = -2 * cw; a2 = 1 - alpha / a
        case .lowShelf:
            let t = 2 * a.squareRoot() * alpha
            b0 = a * ((a + 1) - (a - 1) * cw + t); b1 = 2 * a * ((a - 1) - (a + 1) * cw); b2 = a * ((a + 1) - (a - 1) * cw - t)
            a0 = (a + 1) + (a - 1) * cw + t; a1 = -2 * ((a - 1) + (a + 1) * cw); a2 = (a + 1) + (a - 1) * cw - t
        case .highShelf:
            let t = 2 * a.squareRoot() * alpha
            b0 = a * ((a + 1) + (a - 1) * cw + t); b1 = -2 * a * ((a - 1) + (a + 1) * cw); b2 = a * ((a + 1) + (a - 1) * cw - t)
            a0 = (a + 1) - (a - 1) * cw + t; a1 = 2 * ((a - 1) - (a + 1) * cw); a2 = (a + 1) - (a - 1) * cw - t
        }
        let w = 2 * Double.pi * min(hz, sampleRate * 0.499) / sampleRate
        let c1 = cos(w), s1 = sin(w), c2 = cos(2 * w), s2 = sin(2 * w)
        let nr = b0 + b1 * c1 + b2 * c2, ni = -(b1 * s1 + b2 * s2)
        let dr = a0 + a1 * c1 + a2 * c2, di = -(a1 * s1 + a2 * s2)
        let num = (nr * nr + ni * ni), den = (dr * dr + di * di)
        guard den > 0, num > 0 else { return 0 }
        return 10 * log10(num / den)
    }

    /// Summed response in dB at `hz`.
    static func responseDB(_ s: MusicEqualizerSettings, at hz: Double) -> Double {
        sections(s).reduce(0) { $0 + magnitudeDB($1, at: hz) }
    }

    /// The curve sampled at 96 log-spaced points from 20 Hz to 20 kHz.
    static func curve(_ s: MusicEqualizerSettings, points: Int = 96) -> [Double] {
        let secs = sections(s)
        return (0..<points).map { i in
            let hz = 20 * pow(1_000, Double(i) / Double(points - 1))
            return secs.reduce(0) { $0 + magnitudeDB($1, at: hz) }
        }
    }

    /// Negative dB applied after the curve. With the automatic preamp on it is the whole highest boost, so no steady tone can pass full scale;
    /// with it off, 60% of the highest peak, so a big boost does not arrive louder than a flat song.
    static func makeupGainDB(_ s: MusicEqualizerSettings) -> Double {
        if s.autoPreamp { return autoPreampDB(s) }
        let peak = curve(s).max() ?? 0
        return peak > 0 ? -min(12, peak * makeupShare) : 0
    }

    static let preampRates: [Double] = [44_100, 48_000, 96_000]
    static let preampLimitDB = 24.0

    /// The highest boost of the curve in dB (never below 0), looked for on a 2% log grid from 20 Hz to 20 kHz plus every section centre, at a few playing rates.
    static func peakBoostDB(_ s: MusicEqualizerSettings) -> Double {
        let secs = sections(s).filter { abs($0.gainDB) > 0.0001 }
        guard !secs.isEmpty else { return 0 }
        var grid: [Double] = secs.map(\.hz)
        var hz = 20.0
        while hz <= 20_000 { grid.append(hz); hz *= 1.02 }
        var peak = 0.0
        for rate in preampRates {
            for f in grid { peak = max(peak, secs.reduce(0) { $0 + magnitudeDB($1, at: f, sampleRate: rate) }) }
        }
        return peak
    }

    /// 0 or negative: minus the highest boost, down to -24 dB.
    static func autoPreampDB(_ s: MusicEqualizerSettings) -> Double {
        let peak = peakBoostDB(s)
        return peak > 0.01 ? -min(preampLimitDB, peak) : 0
    }
}
