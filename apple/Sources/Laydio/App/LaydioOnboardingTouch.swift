#if os(iOS)
import SwiftUI

/// First launch on iPhone and iPad: one welcome page with the app's own artwork, then the existing setup steps (languages, genres, artists, extras), every one
/// skippable. Nothing asks for a permission here: a permission is asked when the feature that needs it is first used. A person who already finished or
/// skipped setup never sees this again; "Set up again" from Settings opens the steps without the welcome.
struct LaydioOnboarding: View {
    let hub: MusicHub
    let welcome: Bool
    let close: () -> Void
    @State private var started = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {   // first-run: pale-ice accent, never orange
            Color.black.ignoresSafeArea()
            if welcome && !started {
                welcomePage.transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 1.04)))
            } else {
                MusicSetupSheet(hub: hub, close: close)
                    .frame(maxWidth: 680)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
            }
        }
        .preferredColorScheme(.dark)
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.45), value: started)
        .environment(\.laydioAccent, LaydioSetupInk.signal)
    }

    private var accent: Color { LaydioSetupInk.signal }

    private var welcomePage: some View {
        ZStack {
            LaydioSetupBackdrop(phase: 0).ignoresSafeArea()
            VStack(spacing: 0) {
                Spacer(minLength: 24)
                ZStack {
                    LaydioSetupArt(scene: .listening, energy: 1).frame(height: 150).opacity(0.55)
                    LaydioWaveMark(animated: !reduceMotion).frame(width: 84, height: 84).shadow(color: .white.opacity(0.18), radius: 22)
                }
                .padding(.horizontal, 12)
                Text(verbatim: "laydio").font(.system(size: 58, weight: .bold, design: .serif)).tracking(-1).foregroundStyle(ColorTokens.textPrimary).padding(.top, 12)
                    .accessibilityAddTraits(.isHeader)
                Text(Localized.string("Music, podcasts and radio in every language you love."))
                    .font(.title3).foregroundStyle(ColorTokens.textSecondary).multilineTextAlignment(.center).padding(.top, 6).padding(.horizontal, 32)
                VStack(alignment: .leading, spacing: 18) {
                    promise("globe", Localized.string("Every language"), Localized.string("Tell it what you listen to; suggestions follow."))
                    promise("waveform.path", Localized.string("Automix and smart Shuffle"), Localized.string("Songs that flow, an order that feels right."))
                    promise("lock.shield", Localized.string("Private by design"), Localized.string("Your taste stays on this device."))
                }
                .padding(.top, 28).padding(.horizontal, 36).frame(maxWidth: 480)
                Spacer(minLength: 24)
                VStack(spacing: 6) {
                    Button { started = true } label: {
                        Text(Localized.string("Get Started")).font(.system(.headline, weight: .semibold)).foregroundStyle(.black)
                            .frame(maxWidth: 420, minHeight: 54).background(ColorTokens.textPrimary, in: Capsule())
                    }
                    .buttonStyle(LaydioPressStyle())
                    .sensoryFeedback(.impact(weight: .light), trigger: started)
                    Button(Localized.string("Not Now"), action: close)
                        .font(.body.weight(.medium)).foregroundStyle(ColorTokens.textSecondary).frame(minHeight: MusicTokens.hitTarget)
                    Text(Localized.string("You can change everything later in Settings. Nothing is required to start listening."))
                        .font(.footnote).foregroundStyle(ColorTokens.textTertiary).multilineTextAlignment(.center).padding(.horizontal, 32)
                }
                .padding(.horizontal, 24).padding(.bottom, 20)
            }
        }
    }

    private func promise(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.system(.title3, weight: .medium)).foregroundStyle(accent).frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title).font(.system(.body, weight: .semibold)).foregroundStyle(ColorTokens.textPrimary)
                Text(verbatim: detail).font(.subheadline).foregroundStyle(ColorTokens.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
#endif
