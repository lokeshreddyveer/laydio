import SwiftUI

/// How an episode's facts read on touch. Pure, so the words are tested on the Mac too.
enum LaydioEpisodeWords {
    /// "Today", "Yesterday", "Tuesday" within a week, else the date.
    static func date(_ d: Date?, now: Date = Date(), calendar: Calendar = .current) -> String? {
        guard let d else { return nil }
        if calendar.isDate(d, inSameDayAs: now) { return Localized.string("Today") }
        if let y = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(d, inSameDayAs: y) { return Localized.string("Yesterday") }
        if let days = calendar.dateComponents([.day], from: d, to: now).day, days >= 0, days < 7 { return d.formatted(.dateTime.weekday(.wide)) }
        let sameYear = calendar.component(.year, from: d) == calendar.component(.year, from: now)
        return sameYear ? d.formatted(.dateTime.day().month(.abbreviated)) : d.formatted(date: .abbreviated, time: .omitted)
    }

    /// "1 h 5 min", "45 min".
    static func length(_ s: TimeInterval) -> String {
        let t = max(0, Int(s.rounded())); let h = t / 3600, m = (t % 3600) / 60
        if h > 0 { return m > 0 ? Localized.string("%@ h %@ min", "\(h)", "\(m)") : Localized.string("%@ h", "\(h)") }
        return Localized.string("%@ min", "\(max(1, m))")
    }

    /// The time line of a row: played, time left, or the length.
    static func time(progress: PodcastProgress?, duration: TimeInterval?) -> String? {
        if progress?.played == true { return Localized.string("Played") }
        if let p = progress, p.position > 10, let left = PodcastCompletion.remaining(position: p.position, duration: p.duration ?? duration) {
            return Localized.string("%@ left", length(left))
        }
        return duration.map(length)
    }
}

#if os(iOS)

/// One episode on touch: date, title, two lines of notes, and a row of the play capsule (time left or length), its played and download state and the episode menu.
/// Tapping the row opens the episode's details; the capsule plays.
struct LaydioEpisodeRow: View {
    let podcasts: PodcastsHub
    let ref: PodcastEpisodeRef
    var showsArtwork = true
    var showsShow = true
    var numberLabel: String?
    @State private var details = false

    var body: some View {
        let progress = podcasts.library.progress(of: ref)
        let played = progress?.played ?? false
        let isCurrent = podcasts.player.current?.itemID == ref.itemID
        HStack(alignment: .top, spacing: 12) {
            if showsArtwork {
                ArtworkImage(url: ref.artwork?.absoluteString, kind: .poster, contentMode: .fill, symbol: "mic.fill")
                    .frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .opacity(played ? 0.55 : 1)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                let eyebrow = [numberLabel, LaydioEpisodeWords.date(ref.published), showsShow ? ref.showTitle : nil].compactMap { $0 }.joined(separator: " · ")
                if !eyebrow.isEmpty {
                    Text(verbatim: eyebrow).font(.caption.weight(.semibold)).foregroundStyle(ColorTokens.textSecondary).lineLimit(1).textCase(.uppercase)
                }
                Text(verbatim: ref.title).font(.body.weight(.semibold)).foregroundStyle(isCurrent ? ColorTokens.accent : (played ? ColorTokens.textSecondary : ColorTokens.textPrimary))
                    .lineLimit(3).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                if !ref.summary.isEmpty {
                    Text(verbatim: ref.summary).font(.subheadline).foregroundStyle(ColorTokens.textSecondary).lineLimit(2).multilineTextAlignment(.leading)
                }
                HStack(spacing: 10) {
                    LaydioEpisodePlayCapsule(podcasts: podcasts, ref: ref, progress: progress)
                    LaydioDownloadGlyph(downloads: podcasts.downloads, itemID: ref.itemID)
                    Spacer(minLength: 0)
                    Menu { LaydioEpisodeMenu(podcasts: podcasts, ref: ref, showsGoToShow: showsShow, details: $details) } label: {
                        Image(systemName: "ellipsis").font(.body.weight(.semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .foregroundStyle(ColorTokens.textSecondary)
                    .accessibilityLabel(Localized.string("More for %@", ref.title))
                }
                .padding(.top, 2)
            }
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .onTapGesture { details = true }
        .contextMenu { LaydioEpisodeMenu(podcasts: podcasts, ref: ref, showsGoToShow: showsShow, details: $details) }
        .sheet(isPresented: $details) { LaydioEpisodeDetailsSheet(podcasts: podcasts, ref: ref) }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .accessibilityAction(named: Localized.string("Episode Details")) { details = true }
    }
}

/// Play or pause with the time beside it, and the place as a short bar inside the capsule.
struct LaydioEpisodePlayCapsule: View {
    let podcasts: PodcastsHub
    let ref: PodcastEpisodeRef
    let progress: PodcastProgress?

    var body: some View {
        let p = podcasts.player
        let isCurrent = p.current?.itemID == ref.itemID
        let playing = isCurrent && p.isPlaying
        let fraction = (progress?.played ?? false) ? 0 : (progress?.fraction ?? 0)
        Button {
            if isCurrent { p.toggle() } else { p.play(ref) }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: playing ? "pause.fill" : "play.fill").font(.caption.weight(.heavy)).contentTransition(.symbolEffect(.replace))
                if fraction > 0.01, !playing {
                    ZStack(alignment: .leading) {
                        Capsule().fill(ColorTokens.textPrimary.opacity(0.2))
                        Capsule().fill(ColorTokens.textPrimary).frame(width: 28 * fraction)
                    }
                    .frame(width: 28, height: 3)
                }
                if let words = LaydioEpisodeWords.time(progress: progress, duration: ref.duration) {
                    Text(verbatim: playing ? Localized.string("Playing") : words).font(.caption.weight(.semibold)).monospacedDigit()
                }
            }
            .padding(.horizontal, 12).frame(minHeight: 32)
            .background(ColorTokens.elevated, in: Capsule())
            .frame(minHeight: 44)
            .contentShape(Rectangle()) // the whole 44 pt row takes the tap, not only the 32 pt capsule
        }
        .buttonStyle(LaydioPressStyle())
        .foregroundStyle(ColorTokens.textPrimary)
        .accessibilityLabel(playing ? MusicA11yLabels.pause : Localized.string("Play %@", ref.title))
        .accessibilityValue(LaydioEpisodeWords.time(progress: progress, duration: ref.duration) ?? "")
    }
}

/// The download state as one small symbol: nothing, a ring filling, a filled arrow, or a warning. Reads only its own item, so progress redraws only it.
struct LaydioDownloadGlyph: View {
    let downloads: PodcastDownloads
    let itemID: String
    var body: some View {
        if let item = downloads.item(itemID) {
            Group {
                switch item.state {
                case .queued: Image(systemName: "arrow.down.circle.dotted").accessibilityLabel(Localized.string("Waiting to download"))
                case .downloading(let f):
                    ProgressView(value: f).progressViewStyle(.circular).controlSize(.mini)
                        .accessibilityLabel(Localized.string("Downloading")).accessibilityValue("\(Int(f * 100))%")
                case .done: Image(systemName: "arrow.down.circle.fill").accessibilityLabel(Localized.string("Downloaded"))
                case .failed: Image(systemName: "exclamationmark.arrow.circlepath").foregroundStyle(ColorTokens.warning).accessibilityLabel(Localized.string("Download failed"))
                }
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(ColorTokens.textSecondary)
        }
    }
}

/// Everything one can do with an episode, in the row's menu, its long press and the details sheet.
struct LaydioEpisodeMenu: View {
    let podcasts: PodcastsHub
    let ref: PodcastEpisodeRef
    var showsGoToShow = true
    /// Where "Episode Details" opens; nil where there is nothing to open (the details sheet itself, a card without a sheet), so the item is not offered.
    var details: Binding<Bool>? = nil

    var body: some View {
        let progress = podcasts.library.progress(of: ref)
        let played = progress?.played ?? false
        let begun = (progress?.position ?? 0) > 10 && !played
        Button(begun ? Localized.string("Resume") : Localized.string("Play"), systemImage: "play.fill") { podcasts.player.play(ref) }
        if begun || played { Button(Localized.string("Play from Beginning"), systemImage: "backward.end.fill") { podcasts.player.play(ref, fromStart: true) } }
        Button(Localized.string("Play Next"), systemImage: "text.line.first.and.arrowtriangle.forward") { podcasts.library.playNext(ref) }
        Button(Localized.string("Add to Up Next"), systemImage: "text.line.last.and.arrowtriangle.forward") { podcasts.library.addToQueue(ref) }
        Divider()
        downloadButton
        Button(played ? Localized.string("Mark as Unplayed") : Localized.string("Mark as Played"), systemImage: played ? "circle" : "checkmark.circle") {
            podcasts.library.markPlayed(ref, !played)
        }
        Divider()
        if let details { Button(Localized.string("Episode Details"), systemImage: "info.circle") { details.wrappedValue = true } }
        if showsGoToShow {
            Button(Localized.string("Go to Show"), systemImage: "mic") { podcasts.open(PodcastSubscription(feedURL: ref.feedURL, title: ref.showTitle, author: "", artwork: ref.artwork)) }
        }
        ShareLink(item: ref.audioURL, subject: Text(verbatim: ref.title), message: Text(verbatim: ref.showTitle)) { Label(Localized.string("Share Episode"), systemImage: "square.and.arrow.up") }
    }

    @ViewBuilder private var downloadButton: some View {
        let d = podcasts.downloads
        switch d.item(ref.itemID)?.state {
        case .done?: Button(Localized.string("Remove Download"), systemImage: "trash", role: .destructive) { d.remove(ref.itemID) }
        case .queued?, .downloading?: Button(Localized.string("Cancel Download"), systemImage: "xmark.circle") { d.cancel(ref.itemID) }
        case .failed?: Button(Localized.string("Retry Download"), systemImage: "arrow.clockwise") { d.start(ref) }
        case nil: Button(Localized.string("Download"), systemImage: "arrow.down.circle") { d.start(ref) }
        }
    }
}

/// An episode's details: artwork, show, date and length, the actions, the show notes as the feed wrote them (plain text, links shown as text, nothing run),
/// and the transcript only when the feed links one.
struct LaydioEpisodeDetailsSheet: View {
    let podcasts: PodcastsHub
    let ref: PodcastEpisodeRef
    @State private var transcript: [PodcastTranscriptLine]?
    @State private var transcriptFailed = false
    @State private var loadingTranscript = false
    @State private var transcriptJob: Task<Void, Never>?
    @ScaledMetric(relativeTo: .caption) private var stampWidth: CGFloat = 52
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .top, spacing: 14) {
                        ArtworkImage(url: ref.artwork?.absoluteString, kind: .poster, contentMode: .fill, symbol: "mic.fill")
                            .frame(width: 96, height: 96).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: ref.showTitle).font(.subheadline.weight(.semibold)).foregroundStyle(ColorTokens.textSecondary).lineLimit(2)
                            let facts = [LaydioEpisodeWords.date(ref.published), ref.duration.map(LaydioEpisodeWords.length)].compactMap { $0 }.joined(separator: " · ")
                            if !facts.isEmpty { Text(verbatim: facts).font(.footnote).foregroundStyle(ColorTokens.textSecondary) }
                            LaydioDownloadGlyph(downloads: podcasts.downloads, itemID: ref.itemID)
                        }
                    }
                    Text(verbatim: ref.title).font(.title2.weight(.bold)).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    HStack(spacing: 10) {
                        LaydioEpisodePlayCapsule(podcasts: podcasts, ref: ref, progress: podcasts.library.progress(of: ref))
                        Spacer(minLength: 0)
                        Menu { LaydioEpisodeMenu(podcasts: podcasts, ref: ref) } label: {
                            Image(systemName: "ellipsis.circle").font(.title3).frame(width: 44, height: 44)
                        }
                        .accessibilityLabel(Localized.string("More"))
                    }
                    if ref.summary.isEmpty {
                        Text(Localized.string("This episode has no show notes.")).font(.body).foregroundStyle(ColorTokens.textSecondary)
                    } else {
                        Text(verbatim: ref.summary).font(.body).foregroundStyle(ColorTokens.textPrimary).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    }
                    if ref.transcriptURL != nil { transcriptSection }
                }
                .padding(20)
                .frame(maxWidth: 680, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle(Localized.string("Episode"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(Localized.string("Done")) { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .onDisappear { transcriptJob?.cancel() }
    }

    @ViewBuilder private var transcriptSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(Localized.string("Transcript")).font(.headline).accessibilityAddTraits(.isHeader)
            if let transcript {
                if transcript.isEmpty { Text(Localized.string("The transcript file is empty.")).foregroundStyle(ColorTokens.textSecondary) }
                ForEach(transcript.prefix(400)) { line in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        if let s = line.start { Text(verbatim: PodcastTime.clock(s)).font(.caption.monospacedDigit()).foregroundStyle(ColorTokens.textSecondary).frame(width: stampWidth, alignment: .leading) }
                        Text(verbatim: line.text).font(.subheadline).textSelection(.enabled)
                    }
                }
            } else if transcriptFailed {
                Button(Localized.string("Couldn't load the transcript. Try Again")) { startTranscript() }.font(.subheadline)
            } else {
                Button { startTranscript() } label: {
                    HStack { if loadingTranscript { ProgressView().controlSize(.small) }; Text(Localized.string("Show the Transcript")) }
                }
                .font(.subheadline.weight(.semibold)).disabled(loadingTranscript)
            }
        }
    }

    /// One load at a time, cancelled when the sheet goes away.
    private func startTranscript() {
        transcriptJob?.cancel()
        transcriptJob = Task { await loadTranscript() }
    }

    /// The transcript the feed links, as written by the show. Never generated.
    private func loadTranscript() async {
        guard let u = ref.transcriptURL else { return }
        loadingTranscript = true; transcriptFailed = false
        defer { loadingTranscript = false }
        guard let data = try? await podcasts.service.data(u) else { transcriptFailed = true; return }
        let lines = await Task.detached { PodcastExtras.parseTranscript(data) }.value
        guard !Task.isCancelled else { return }
        transcript = lines
    }
}

#endif
