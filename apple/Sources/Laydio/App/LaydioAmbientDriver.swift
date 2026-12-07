import SwiftUI

/// Lights Laydio's stage with the song that is playing: the cover's dominant colour and a companion a little round the colour wheel. Uses Music's
/// own cover-colour cache, so nothing extra is downloaded; with nothing playing the stage rests on the accent's glow.
struct LaydioAmbientDriver: ViewModifier {
    let hub: MusicHub
    @State private var ambient = LaydioAmbient.shared
    /// "Adapt colours to artwork" (Settings, on by default): off, the stage rests on the accent's glow whatever is playing.
    @AppStorage(MusicAdaptiveSettings.defaultsKey) private var adapt = true

    func body(content: Content) -> some View {
        content.task(id: adapt ? hub.player.current?.thumbnails.best(minSide: 120) : nil) {
            guard adapt, let url = hub.player.current?.thumbnails.best(minSide: 120) else {
                withAnimation(AnimationTokens.scene) { ambient.colors = [] }
                return
            }
            guard let raw = await MusicAdaptiveColorCache.shared.rawColor(for: url), !Task.isCancelled else { return }
            withAnimation(AnimationTokens.scene) { ambient.colors = Self.lights(from: raw) }
        }
    }

    /// The stage lights for a cover colour: the colour itself brought into a bright, saturated band, and a companion 38° round the wheel, a little darker.
    static func lights(from raw: MusicRGB) -> [Color] {
        let main = MusicAdaptiveColor.toAccent(raw, dark: true)
        let (h, s, v) = MusicAdaptiveColor.hsv(main)
        let companion = MusicAdaptiveColor.rgb(h: (h + 38).truncatingRemainder(dividingBy: 360), s: min(1, s * 1.05), v: v * 0.8)
        let floor = MusicAdaptiveColor.rgb(h: (h + 320).truncatingRemainder(dividingBy: 360), s: s * 0.7, v: v * 0.55)
        return [Color(main), Color(companion), Color(floor)]
    }
}
