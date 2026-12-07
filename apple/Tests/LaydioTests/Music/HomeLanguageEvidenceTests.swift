import Foundation
import Testing
@testable import Laydio

/// A singer of several languages brings "fans also play" answers, playlists and new albums in all of them. Listen Now keeps to the languages the person plays, judged only by what is known about
/// each item itself; nothing that shows no language is dropped, the artist never decides, and a person whose languages are unknown sees everything. Every language the app knows behaves alike.
@Suite("Listen Now: recommendations keep to the person's languages")
struct HomeLanguageEvidenceTests {
    /// Every language whose English name the label rule reads (one word of four letters or more; shorter names such as "Ga" are ordinary words in titles).
    private var named: [MusicLanguage] {
        MusicLanguage.pickable.filter { HomeLanguageEvidence.names[HomeLanguageEvidence.fold($0.englishName)] == $0 }
    }
    /// A different language to play against each one.
    private func other(than l: MusicLanguage) -> MusicLanguage { named.first { $0 != l && $0.script != l.script } ?? named.first { $0 != l }! }

    @Test func coverageIsEveryNamedLanguageNotAFewPairs() {
        #expect(named.count > 100, "the rule must read the names of the whole catalogue, not a list: \(named.count)")
        for l in [MusicLanguage.telugu, .tamil, .hindi, .kannada, .malayalam, .bengali, .punjabi, .marathi, .gujarati, .english, .spanish, .korean, .japanese, .arabic] {
            #expect(named.contains(l), "\(l.englishName)")
        }
    }

    @Test func aLanguageNamedAsALabelIsEvidenceForEveryLanguage() {
        for l in named {
            let n = l.englishName
            #expect(HomeLanguageEvidence.named(in: "Singer \(n) Hit Songs").contains(l), "\(n) [\(l.rawValue)]: next to a music word")
            #expect(HomeLanguageEvidence.named(in: "Singer - Love Songs - \(n)").contains(l), "\(n): after a dash")
            #expect(HomeLanguageEvidence.named(in: "Album (\(n))").contains(l), "\(n): in brackets")
        }
    }

    @Test func romanisedTitlesAndArtistNamesProveNothing() {
        for title in ["Chilipiga", "Nallaru Po (From \"Dude\")", "Swag Of Arjun", "Hiphop Tamizha", "Karthik"] {
            #expect(HomeLanguageEvidence.named(in: title).isEmpty, "\(title)")
        }
    }

    @Test func theMostReliableSignalWinsWhenTheyDisagree() {
        // the source's statement beats a label in the title, and a MusicBrainz verdict beats a label too
        var stated = HomePersona.track("s1", "Song (Tamil Version)", artist: "Singer")
        stated.hints = MusicProviderHints(language: "telugu")
        #expect(HomeLanguageEvidence.languages(of: stated) == [.telugu])
        let labelled = HomePersona.track("s2", "Song (Tamil Version)", artist: "Singer")
        #expect(HomeLanguageEvidence.languages(of: labelled, verified: [labelled.uid: ["telugu"]]) == [.telugu])
        #expect(HomeLanguageEvidence.languages(of: labelled) == [.tamil])
    }

    @Test func aVerifiedLanguageNeedsOneAgreedAnswer() {
        func evidence(_ kind: ExploreRecordingLanguageKind, _ langs: [String], conflicts: [[String]] = []) -> ExploreRecordingEvidence {
            ExploreRecordingEvidence(key: "isrc:X", kind: kind, languages: langs, conflicts: conflicts, source: ExploreRecordingEvidence.sourceName, sourceVersion: ExploreRecordingEvidence.currentVersion,
                                     verifiedAt: Date(), expiresAt: Date().addingTimeInterval(86_400))
        }
        #expect(HomeLanguageEvidence.verified(["a": evidence(.languages, ["tel"])])["a"] == ["telugu"])
        #expect(HomeLanguageEvidence.verified(["a": evidence(.languages, ["tel"], conflicts: [["tel"], ["tam"]])])["a"] == nil, "works that disagree are not a verdict")
        #expect(HomeLanguageEvidence.verified(["a": evidence(.undetermined, [])])["a"] == nil)
        #expect(HomeLanguageEvidence.verified(["a": evidence(.multilingual, [])])["a"] == nil)
    }

    @Test func itemsShowingAnotherLanguageAreLeftOutForEveryLanguage() {
        for mine in named {
            let other = other(than: mine)
            let person: Set<String> = [mine.rawValue]
            let foreign = HomeItem.make(MusicPlaylist(id: "a", providerID: "p", name: "Singer \(other.englishName) Hits"))
            let own = HomeItem.make(MusicPlaylist(id: "b", providerID: "p", name: "Singer - Love Songs - \(mine.englishName)"))
            let silent = HomeItem.make(MusicPlaylist(id: "c", providerID: "p", name: "Singer Melodies"))
            #expect(!HomeLanguageEvidence.fits(foreign, person: person), "\(mine.englishName) person, \(other.englishName) playlist")
            #expect(HomeLanguageEvidence.fits(own, person: person), "\(mine.englishName)")
            #expect(HomeLanguageEvidence.fits(silent, person: person), "an item that shows no language is kept")
            #expect(HomeLanguageEvidence.fits(foreign, person: []), "nothing is dropped while the person's languages are unknown")
        }
    }

    @Test func aMultilingualListenerKeepsEveryLanguageTheyPlay() {
        let person: Set<String> = [MusicLanguage.telugu.rawValue, MusicLanguage.hindi.rawValue]
        for (name, kept) in [("Singer Telugu Hits", true), ("Singer Hindi Hits", true), ("Singer Tamil Hits", false), ("Singer Melodies", true)] {
            #expect(HomeLanguageEvidence.fits(HomeItem.make(MusicPlaylist(id: name, providerID: "p", name: name)), person: person) == kept, "\(name)")
        }
    }

    @Test func aMultilingualArtistKeepsTheSongsNotShownToBeInAnotherLanguage() {
        let person: Set<String> = [MusicLanguage.telugu.rawValue]
        let labelled = HomeItem.make(HomePersona.track("s1", "Song (Tamil Version)", artist: "Both Singer"))
        let unlabelled = HomeItem.make(HomePersona.track("s2", "Song Two", artist: "Both Singer"))
        let artist = HomeItem.make(MusicArtist(id: "x", providerID: "p", name: "Both Singer"))
        let verifiedOwn = HomeItem.make(HomePersona.track("s3", "Song Three", artist: "Both Singer"))
        let kept = HomeLanguageEvidence.adjacent([labelled, unlabelled, artist, verifiedOwn], person: person, verified: [verifiedOwn.track!.uid: ["telugu"]]).map(\.id)
        #expect(!kept.contains(labelled.id))
        #expect(kept.contains(unlabelled.id) && kept.contains(artist.id), "the artist never decides: unlabelled songs and the artist stay")
        #expect(kept.contains(verifiedOwn.id))
    }

    @Test func thePersonsLanguagesFollowWhatTheyPlayAndChangeWithIt() {
        func persona(_ l: MusicLanguage, plays: Int = 40) -> HomeTaste {
            let tracks = (0..<plays).map { HomePersona.track(l.rawValue + "\($0)", "Song \($0)", artist: "Singer \($0 % 5)") }
            let history = tracks.enumerated().map { HomePersona.play($1, daysAgo: Double($0 % 20)) }
            return HomeTaste.build(history: history, liked: [], followed: [], now: HomePersona.ctx(seed: 1).now, languageOf: Dictionary(uniqueKeysWithValues: tracks.map { ($0.uid, l.rawValue) }))
        }
        #expect(HomeLanguageEvidence.person(persona(.telugu)) == ["telugu"])
        #expect(HomeLanguageEvidence.person(persona(.tamil)) == ["tamil"], "a listener who changes language gets the new one")
        #expect(HomeLanguageEvidence.main(persona(.kannada)) == .kannada)
        let unknown = HomeTaste.build(history: [HomePersona.play(HomePersona.track("u", "Song", artist: "A"), daysAgo: 1)], liked: [], followed: [], now: HomePersona.ctx(seed: 1).now)
        #expect(HomeLanguageEvidence.person(unknown).isEmpty && HomeLanguageEvidence.main(unknown) == nil, "unknown stays unknown")
    }

    @Test func theComposedPageDropsAnotherLanguagesPlaylistsForEveryLanguage() {
        for mine in named.prefix(40) {
            let other = other(than: mine)
            var s = HomeSignals()
            let tracks = (0..<60).map { HomePersona.track("m\($0)", "Song \($0)", artist: "Singer \($0 % 6)", album: "Album \($0 % 6)") }
            s.history = tracks.enumerated().map { HomePersona.play($1, daysAgo: Double($0 % 30)) }
            for t in tracks { s.trackLanguages[t.uid] = mine.rawValue }
            s.playlistsForYou = (0..<5).map { HomeItem.make(MusicPlaylist(id: "f\($0)", providerID: "p", name: "Singer \($0) \(other.englishName) Hits")) }
                + (0..<5).map { HomeItem.make(MusicPlaylist(id: "o\($0)", providerID: "p", name: "Singer \($0) - Love Songs - \(mine.englishName)")) }
            let feed = HomeEngine.compose(s, ctx: HomePersona.ctx(seed: 11))
            let shown = feed.sections.first { $0.id == "playlistsForYou" }?.items.compactMap(\.playlist?.id) ?? []
            #expect(!shown.isEmpty, "\(mine.englishName)")
            #expect(shown.allSatisfy { $0.hasPrefix("o") }, "\(mine.englishName) person shown \(other.englishName) playlists: \(shown)")
        }
    }

    @Test func aSharedScriptIsNotALanguage() {
        // Devanagari is Hindi, Marathi, Nepali and more: a song written in it is possibly any of them until a label or a source says which
        let devanagari = HomeLanguageEvidence.languages(of: HomePersona.track("d1", "हिन्दी गाना", artist: "Singer"))
        #expect(devanagari.contains(.hindi) && devanagari.contains(.marathi) && devanagari.count > 2, "\(devanagari.map(\.rawValue))")
        let labelled = HomeLanguageEvidence.languages(of: HomePersona.track("d2", "गाणे (Marathi)", artist: "Singer"))
        #expect(labelled == [.marathi], "a label settles which language of the script it is")
        // a script one language has to itself still names it
        #expect(HomeLanguageEvidence.languages(of: HomePersona.track("t1", "తెలుగు పాట", artist: "Singer")) == [.telugu])
        #expect(HomeLanguageEvidence.languages(of: HomePersona.track("t2", "தமிழ் பாடல்", artist: "Singer")) == [.tamil])
        // a Marathi listener (whose Devanagari songs the page counts as Hindi) keeps a Marathi-labelled playlist; a Telugu listener does not get a Devanagari one
        let marathiHits = HomeItem.make(MusicPlaylist(id: "m", providerID: "p", name: "Marathi Hits"))
        #expect(HomeLanguageEvidence.fits(marathiHits, person: Set(HomeLanguageEvidence.sharing(.hindi).map(\.rawValue))))
        // the script of a title is about the text, not the recording: on its own it never removes a song (it is kept as unknown)
        let devItem = HomeItem.make(HomePersona.track("d3", "हिन्दी गाना", artist: "Singer"))
        #expect(HomeLanguageEvidence.fits(devItem, person: ["telugu"]))
        #expect(HomeLanguageEvidence.fits(devItem, person: ["marathi"]))
        #expect(!HomeLanguageEvidence.isStrong(devItem))
        // with a label, it is strong evidence and does decide
        let devLabelled = HomeItem.make(HomePersona.track("d4", "गाणे (Marathi)", artist: "Singer"))
        #expect(HomeLanguageEvidence.isStrong(devLabelled))
        #expect(!HomeLanguageEvidence.fits(devLabelled, person: ["telugu"]))
        #expect(HomeLanguageEvidence.fits(devLabelled, person: ["marathi"]))
        // the same rule for a script one language has to itself
        #expect(HomeLanguageEvidence.fits(HomeItem.make(HomePersona.track("t3", "తెలుగు పాట", artist: "Singer")), person: ["tamil"]))
    }

    @Test func everyNonLatinScriptGroupIsConsistent() {
        for l in MusicLanguage.pickable where l.script != .latin {
            let group = HomeLanguageEvidence.sharing(l.script)
            #expect(group.contains(l), "\(l.englishName) is in the group of its own script")
            #expect(!group.contains(.latin))
        }
    }

    @Test func aFeedSavedUnderAnOlderVersionIsRemovedWhenANewOneIsSaved() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("home-cache-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let old = folder.appendingPathComponent("feed-v\(HomeFeedCache.version - 1).json")
        try Data("{}".utf8).write(to: old)
        HomeFeedCache.save(HomeFeed(seed: 1, composedAt: Date(), mode: .full), in: folder)
        #expect(!FileManager.default.fileExists(atPath: old.path))
        #expect(FileManager.default.fileExists(atPath: HomeFeedCache.file(in: folder).path))
        #expect(HomeFeedCache.load(in: folder) != nil)
    }
}
