import SwiftUI

/// The sheet behind "Identify song": listening, the answer with Play, or why there is none.
struct MusicSongFinderSheet: View {
    @Bindable var finder: MusicSongFinder
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 18) {
            switch finder.phase {
            case .idle, .listening:
                Image(systemName: "waveform")
                    .font(.system(size: 54, weight: .semibold))
                    .symbolEffect(.variableColor.iterative, isActive: !reduceMotion && finder.phase == .listening)
                    .foregroundStyle(ColorTokens.textPrimary)
                    .accessibilityHidden(true)
                Text(verbatim: Localized.string("Listening…")).font(.title3.weight(.semibold)).foregroundStyle(ColorTokens.textPrimary)
                Text(verbatim: Localized.string("Hold your device near the music. Laydio's own playback is paused while it listens.")).font(.subheadline)
                    .foregroundStyle(ColorTokens.textSecondary).multilineTextAlignment(.center)
            case .found(let f):
                AsyncImage(url: f.artworkURL) { $0.resizable().scaledToFill() } placeholder: { Color.white.opacity(0.08) }
                    .frame(width: 120, height: 120).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)).accessibilityHidden(true)
                Text(verbatim: f.title).font(.title3.weight(.bold)).foregroundStyle(ColorTokens.textPrimary).multilineTextAlignment(.center)
                if !f.artist.isEmpty { Text(verbatim: f.artist).font(.subheadline).foregroundStyle(ColorTokens.textSecondary) }
                Button { finder.play(f) } label: { Label(Localized.string("Play"), systemImage: "play.fill").frame(maxWidth: .infinity, minHeight: 44) }
                    .buttonStyle(.borderedProminent).atlas("control.music.identifyPlay")
            case .notFound:
                Image(systemName: "questionmark.circle").font(.system(size: 44)).foregroundStyle(ColorTokens.textSecondary).accessibilityHidden(true)
                Text(verbatim: Localized.string("No match")).font(.title3.weight(.semibold)).foregroundStyle(ColorTokens.textPrimary)
                Text(verbatim: Localized.string("It was not recognised. Move closer to the music and try again.")).font(.subheadline)
                    .foregroundStyle(ColorTokens.textSecondary).multilineTextAlignment(.center)
            case .failed(let message):
                Image(systemName: "exclamationmark.triangle").font(.system(size: 44)).foregroundStyle(ColorTokens.textSecondary).accessibilityHidden(true)
                Text(verbatim: message).font(.subheadline).foregroundStyle(ColorTokens.textSecondary).multilineTextAlignment(.center)
            }
            HStack(spacing: 12) {
                if finder.phase == .listening {
                    Button(Localized.string("Cancel")) { finder.close() }.atlas("control.music.identifyCancel")
                } else {
                    Button(Localized.string("Try again")) { finder.start() }.atlas("control.music.identifyAgain")
                    Button(Localized.string("Close")) { finder.close() }.atlas("control.music.identifyDone")
                }
            }
            .buttonStyle(.bordered).controlSize(.large)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        #if os(macOS)
        .frame(width: 380, height: 380)
        #else
        .presentationDetents([.medium])
        #endif
        .onDisappear { finder.stop() }
    }
}
