import Foundation
import AVFoundation

// A seven-band equalizer, a bass and treble pad, and a stereo widener. The settings are plain data; the response maths is plain functions
// so presets can be checked without sound; `MusicEqualizerUnit` is the only part that touches AVAudioUnitEQ.

// MARK: settings

// MARK: response maths

// MARK: glide

/// A change of gain is spread over 40 ms in equal steps so a slider move or a preset change never clicks (no zipper noise).
enum MusicEqualizerGlide {
    static let durationMs = 40
    static let stepCount = 8
    static var stepMs: Int { durationMs / stepCount }

    /// The values from `from` (exclusive) to `to` (inclusive) in `count` equal steps. The last one is exactly `to`.
    static func steps(from: Double, to: Double, count: Int = stepCount) -> [Double] {
        guard count > 1, from != to else { return [to] }
        return (1...count).map { $0 == count ? to : from + (to - from) * Double($0) / Double(count) }
    }
}

// MARK: stereo widening

/// Mid/side widening: the side signal is multiplied and the mid is left alone, so mono material is unchanged and only what is different
/// between the channels grows. The amount glides across each buffer so a slider move never clicks. It runs on whatever thread feeds the
/// engine, so the target is behind a lock.
final class MusicSpatialWidener: @unchecked Sendable {
    private let lock = NSLock()
    private var target = 0.0
    private var current = 0.0
    private var monoTarget = 0.0, monoCurrent = 0.0
    private var balanceTarget = 0.0, balanceCurrent = 0.0

    /// Left and right gains for a balance of -1...1: the far side is quietened, the near side stays at full level.
    static func balanceGains(_ b: Double) -> (left: Float, right: Float) {
        let c = min(1, max(-1, b))
        return (Float(c > 0 ? 1 - c : 1), Float(c < 0 ? 1 + c : 1))
    }

    /// Side-signal multiplier for an amount 0...1: 1 (unchanged) up to 2.5.
    static func sideGain(amount: Double) -> Double { 1 + 1.5 * min(1, max(0, amount)) }

    func set(_ s: MusicSpatialSettings) { lock.withLock { target = s.isAudible ? s.amount : 0 } }

    /// Widening, balance and mono from the equalizer settings, in one call.
    func set(_ e: MusicEqualizerSettings) {
        lock.withLock {
            target = e.spatial.isAudible ? e.spatial.amount : 0
            monoTarget = e.mono ? 1 : 0
            balanceTarget = e.balance
        }
    }

    /// Widens one stereo buffer in place.
    func process(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frames: Int) {
        let (goal, monoGoal, balGoal) = lock.withLock { (target, monoTarget, balanceTarget) }
        let idle = goal == 0 && current == 0 && monoGoal == 0 && monoCurrent == 0 && balGoal == 0 && balanceCurrent == 0
        guard frames > 0, !idle else { return }
        let start = current, monoStart = monoCurrent, balStart = balanceCurrent
        for i in 0..<frames {
            let t = Double(i + 1) / Double(frames)
            let a = start + (goal - start) * t
            let m = monoStart + (monoGoal - monoStart) * t
            let bal = Self.balanceGains(balStart + (balGoal - balStart) * t)
            let g = Float(Self.sideGain(amount: a) * (1 - m))
            let l = left[i], r = right[i]
            let mid = (l + r) * 0.5, side = (l - r) * 0.5 * g
            left[i] = (mid + side) * bal.left
            right[i] = (mid - side) * bal.right
        }
        current = goal; monoCurrent = monoGoal; balanceCurrent = balGoal
    }
}

// MARK: the audio unit

/// Nine bands of Apple's EQ: the seven manual bands and the pad's two shelves. The cascade never changes shape: a band at 0 dB is bypassed,
/// so moving a slider from zero is a gain change, not a rebuild. `globalGain` carries the make-up.
@MainActor
final class MusicEqualizerUnit {
    let unit = AVAudioUnitEQ(numberOfBands: MusicEqualizerMath.bandCentres.count + 2 + MusicParametricBand.slots)
    private(set) var settings = MusicEqualizerSettings()
    /// The gains now on the unit: nine bands, then the make-up. A glide starts from here.
    private var shown: [Double] = []
    private var glide: Task<Void, Never>?

    init() { try? write(MusicEqualizerSettings(), animated: false) }

    /// Applies new settings as one unit. If writing fails the previous settings are written back and the error is thrown.
    func apply(_ s: MusicEqualizerSettings) throws {
        try s.validate()
        let previous = settings
        do { try write(s) } catch {
            try? write(previous)
            throw error
        }
    }

    private func write(_ s: MusicEqualizerSettings, animated: Bool = true) throws {
        try s.validate()
        let secs = MusicEqualizerMath.sections(s)
        guard secs.count == unit.bands.count else { throw MusicEffectError.invalidValues }
        for (band, sec) in zip(unit.bands, secs) {
            switch sec.kind {
            case .lowShelf: band.filterType = .lowShelf
            case .highShelf: band.filterType = .highShelf
            case .bell:
                band.filterType = .parametric
                // bandwidth in octaves from Q
                band.bandwidth = Float(MusicEqualizerMath.octaves(fromQ: sec.q))
            }
            band.frequency = Float(sec.hz)
        }
        settings = s
        let target = secs.map(\.gainDB) + [MusicEqualizerMath.makeupGainDB(s)]
        glide?.cancel()
        glide = nil
        if !animated || shown.count != target.count || shown == target || unit.bypass && !s.curveIsAudible {
            place(target, final: true)
            return
        }
        // Bands that move are switched on for the glide; the final step restores the bypass of bands left at 0 dB.
        if s.curveIsAudible { unit.bypass = false }
        let start = shown
        let ramps = zip(start, target).map { MusicEqualizerGlide.steps(from: $0, to: $1) }
        glide = Task { [weak self] in
            for k in 0..<MusicEqualizerGlide.stepCount {
                try? await Task.sleep(for: .milliseconds(MusicEqualizerGlide.stepMs))
                if Task.isCancelled { return }
                self?.place(ramps.map { $0[min(k, $0.count - 1)] }, final: k == MusicEqualizerGlide.stepCount - 1)
            }
        }
    }

    /// Writes gains to the unit. Nine bands then the make-up. On the last step the bypass flags follow the settings.
    private func place(_ gains: [Double], final: Bool) {
        shown = gains
        for (i, band) in unit.bands.enumerated() where i < gains.count - 1 {
            band.gain = Float(gains[i])
            band.bypass = final ? abs(gains[i]) < 0.05 : false
        }
        unit.globalGain = Float(gains[gains.count - 1])
        if final { unit.bypass = !settings.curveIsAudible }
    }
}
