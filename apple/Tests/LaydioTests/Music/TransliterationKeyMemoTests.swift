import Foundation
import Testing
@testable import Laydio

/// The transliteration key is remembered by its text (it runs the system's transliteration, which every track row asked for as it was drawn). Remembering must never change an answer:
/// the key is a pure function of the text, so these check that a remembered key is the key, from many threads at once, past the memory's limit, and that "liked" follows every change.
@Suite("Transliteration key memory and liked state")
struct TransliterationKeyMemoTests {
    private let samples = ["Chilipiga", "Zinda Banda", "Jinda Banda", "Guzarish", "Gujarish", "K.G.F: Chapter 2", "A. R. Rahman", "Nuvvostanante Nenoddantana",
                           "తెలుగు పాట", "தமிழ் பாடல்", "हिन्दी गाना", "Ölümsüz Aşk", "Beyoncé", "", "   ", "Dakko Dakko Meka", "Daakko Daakko Meka"]

    @Test func aRememberedKeyIsTheSameAsAFreshOne() {
        let first = samples.map { MusicTransliterationKey.key($0) }
        let again = samples.map { MusicTransliterationKey.key($0) }
        #expect(first == again)
        // the existing meaning holds: spellings of one word meet, unrelated words do not
        #expect(MusicTransliterationKey.key("Zinda Banda") == MusicTransliterationKey.key("Jinda Banda"))
        #expect(MusicTransliterationKey.key("Guzarish") == MusicTransliterationKey.key("Gujarish"))
        #expect(MusicTransliterationKey.key("Dakko Dakko Meka") == MusicTransliterationKey.key("Daakko Daakko Meka"))
        #expect(MusicTransliterationKey.key("K.G.F: Chapter 2") == MusicTransliterationKey.key("KGF Chapter 2"))
    }

    @Test func manyThreadsAtOnceGetTheSameAnswers() async {
        let expected = samples.map { MusicTransliterationKey.key($0) }
        let results = await withTaskGroup(of: [String].self) { group -> [[String]] in
            for _ in 0..<16 { group.addTask { samples.shuffled().map { ($0, MusicTransliterationKey.key($0)) }.sorted { $0.0 < $1.0 }.map(\.1) } }
            var out: [[String]] = []
            for await r in group { out.append(r) }
            return out
        }
        let sortedExpected = zip(samples, expected).sorted { $0.0 < $1.0 }.map(\.1)
        #expect(results.allSatisfy { $0 == sortedExpected })
    }

    @Test func theMemoryIsBoundedAndStartingOverChangesNoAnswer() {
        let before = samples.map { MusicTransliterationKey.key($0) }
        // more distinct texts than the memory holds: it starts over at its limit
        for i in 0..<(MusicTransliterationKey.madeLimit + 500) { _ = MusicTransliterationKey.key("filler word \(i)") }
        #expect(samples.map { MusicTransliterationKey.key($0) } == before)
    }

    @Test @MainActor func likedFollowsLikeUnlikeAndAnotherSourcesCopy() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("liked-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let lib = MusicLibrary(directory: dir, debounce: .milliseconds(1))
        let a = MusicTrack(id: "1", providerID: "p1", title: "Zinda Banda", durationMs: 200_000, artists: [MusicArtistRef(id: "", name: "Anirudh")])
        let sameElsewhere = MusicTrack(id: "9", providerID: "p2", title: "Jinda Banda", durationMs: 200_500, artists: [MusicArtistRef(id: "", name: "Anirudh")])
        let other = MusicTrack(id: "2", providerID: "p1", title: "Another Song", durationMs: 180_000, artists: [MusicArtistRef(id: "", name: "Anirudh")])
        #expect(!lib.isLiked(a) && !lib.isLiked(other))
        lib.toggleLike(a)
        #expect(lib.isLiked(a))
        #expect(lib.isLiked(sameElsewhere) == MusicSongIdentity.sameSong(a, sameElsewhere), "another source's copy is liked exactly when it is the same recording")
        #expect(!lib.isLiked(other))
        lib.toggleLike(a)
        #expect(!lib.isLiked(a) && !lib.isLiked(sameElsewhere), "un-liking is seen at once, for every copy")
        lib.toggleLike(other); lib.toggleLike(a)
        #expect(lib.isLiked(other) && lib.isLiked(a))
    }
}

/// The isolation guard accepts the app's own temporary folder however the system spells it: with or without the "/private" prefix a device puts in front of "/var" (a profiling run on
/// an iPhone stopped at launch because the two spellings were compared as they came).
@Suite("Test isolation paths")
struct TestIsolationPathTests {
    @Test func theAppsOwnTemporaryFolderIsAcceptedInEitherSpelling() {
        let tmp = "/private/var/mobile/Containers/Data/Application/ABC/tmp/"
        for path in ["/private/var/mobile/Containers/Data/Application/ABC/tmp/laydio-caches-1", "/var/mobile/Containers/Data/Application/ABC/tmp/laydio-caches-1"] {
            #expect(TestIsolation.isContained(URL(fileURLWithPath: path), temporary: tmp), "\(path)")
            #expect(TestIsolation.isContained(URL(fileURLWithPath: path), temporary: "/var/mobile/Containers/Data/Application/ABC/tmp"), "\(path)")
        }
    }

    @Test func realDataStaysRefused() {
        let tmp = "/private/var/mobile/Containers/Data/Application/ABC/tmp/"
        for path in ["/private/var/mobile/Containers/Data/Application/ABC/Library/Caches/Laydio", "/var/mobile/Containers/Data/Application/ABC/Documents",
                     "/Users/someone/Library/Application Support/Laydio", "/private/var/mobile/Containers/Data/Application/ABC/tmpx/evil"] {
            #expect(!TestIsolation.isContained(URL(fileURLWithPath: path), temporary: tmp), "\(path)")
        }
        #expect(TestIsolation.isContained(URL(fileURLWithPath: "/private/tmp/laydio-x"), temporary: ""))
        #expect(TestIsolation.isContained(URL(fileURLWithPath: "/private/var/folders/ab/T/laydio-x"), temporary: ""))
    }
}
