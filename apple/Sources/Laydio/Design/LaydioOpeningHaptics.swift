#if os(iOS)
import CoreHaptics

/// The opening's haptics: one Core Haptics pattern timed to the same beats as the picture. Haptics only, so it never touches the audio session or interrupts what is playing.
/// The system's own "System Haptics" setting is honoured by Core Haptics itself; a device without a haptic engine simply stays silent.
@MainActor
final class LaydioOpeningHaptics {
    private var engine: CHHapticEngine?
    private var player: CHHapticPatternPlayer?

    static var isSupported: Bool { CHHapticEngine.capabilitiesForHardware().supportsHaptics }

    /// The pattern: a soft impulse (awakening), two light ones on the wave beats (rhythm), then the logo's impact, a short decaying swell with a sharp edge, and a faint tick as the light crosses the wordmark.
    static func pattern() throws -> CHHapticPattern {
        func tap(_ t: Double, _ intensity: Float, _ sharpness: Float) -> CHHapticEvent {
            CHHapticEvent(eventType: .hapticTransient, parameters: [.init(parameterID: .hapticIntensity, value: intensity), .init(parameterID: .hapticSharpness, value: sharpness)], relativeTime: t)
        }
        var events = [tap(LaydioOpeningBeats.awaken, 0.35, 0.15)]
        events += zip(LaydioOpeningBeats.rhythm, [Float(0.30), 0.45]).map { tap($0, $1, 0.45) }
        let r = LaydioOpeningBeats.reveal
        events.append(tap(r, 0.95, 0.65))
        events.append(CHHapticEvent(eventType: .hapticContinuous, parameters: [.init(parameterID: .hapticIntensity, value: 0.55), .init(parameterID: .hapticSharpness, value: 0.3)], relativeTime: r, duration: 0.24))
        events.append(tap(LaydioOpeningBeats.sweepStart + 0.1, 0.22, 0.8))
        let fade = CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: [.init(relativeTime: 0, value: 1), .init(relativeTime: 0.24, value: 0)], relativeTime: r)
        return try CHHapticPattern(events: events, parameterCurves: [fade])
    }

    /// Starts the engine and loads the pattern. False when this device has no haptics or the engine will not start; the opening then plays without them.
    func prepare() async -> Bool {
        guard Self.isSupported else { return false }
        do {
            let e = try CHHapticEngine()
            e.playsHapticsOnly = true
            e.isAutoShutdownEnabled = true
            try await e.start()
            player = try e.makePlayer(with: try Self.pattern())
            engine = e
            return true
        } catch { return false }
    }

    func play() { try? player?.start(atTime: CHHapticTimeImmediate) }

    /// Releases the engine as soon as the opening is over.
    func stop() {
        try? player?.cancel()
        engine?.stop()
        player = nil; engine = nil
    }
}
#endif
