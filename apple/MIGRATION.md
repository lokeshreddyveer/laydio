# Laydio for Apple platforms: migration ledger

Laydio's Music and Podcasts code was copied from StreamSetu (`~/Documents/iptv`, `macos/Sources/REDDY`, at commit 99cd3aee; the tree is in
`~/Desktop/reports/Music architecture tree.md`) and adapted to run on its own. StreamSetu was only read: nothing in it was changed, built or run.
This file accounts for every source and test file, and records only the exclusions and adaptations.

## Accounting

| StreamSetu | Files | Laydio | Files | Difference |
|---|---|---|---|---|
| `Services/Music` | 599 | `Sources/Laydio/Services/Music` | 592 | 9 excluded, 2 added (see below) |
| `Features/Music` | 327 | `Sources/Laydio/Features/Music` | 327 | none |
| `Services/Podcast*.swift` | 5 | `Sources/Laydio/Services/Podcasts` | 5 | none |
| `Features/Podcasts` | 6 | `Sources/Laydio/Features/Podcasts` | 6 | none |
| `Tests/REDDYTests/Music` | 337 | `Tests/LaydioTests/Music` | 335 | 2 excluded (tests of excluded code) |
| `Tests/REDDYTests/Podcast*.swift` | 5 | `Tests/LaydioTests/Podcasts` | 5 | none |
| `Sources/CChromaprint` | all | `Sources/CChromaprint` | all | unmodified, with its LICENSE.md |
| other StreamSetu files the code needs | 37 | `Sources/Laydio/Support` | 37 | copied or cut down to what Music uses (below) |

Not carried over: everything for IPTV, Live TV, the guide, Movies, Series, the Streaming Hub, the video players, the Atlas help assistant and its
catalogue, Sparkle updates, StreamSetu's opening, theme list, sidebar, settings window and app shell. `TopBarPodcastsTests` tested StreamSetu's
top bar and was not copied.

## Excluded: protection circumvention

These files existed to get past YouTube's stream protection or its access check. Laydio does not carry them:

- `YouTubeSignature.swift`, `YouTubePlayerScript.swift`, `YouTubeMusic/YouTubeMusicCipher.swift`, `Extractor/YouTubeEntryExtractor.swift`: running the
  signature and throttling (`n`) transforms taken from YouTube's player script. The one helper other files used, percent-encoding, is now `YouTubeURLText.encode`.
- `Extractor/YouTubePoTokenProvider.swift`, `Extractor/YouTubeAttestation.swift`: minting BotGuard proof-of-origin tokens (never installed in the app either).
- `Extractor/YouTubeSabr.swift`, `Extractor/YouTubeUMP.swift`: the streaming protocol that only delivers with those tokens (unused by the app).
- `YouTubeMusic/YouTubeIPv4Transport.swift`: sending YouTube calls over IPv4 because YouTube refused them over IPv6.

What changed around them:
- `YouTubeMusicStreams.swift`, `YouTubeMusicProvider.swift`: a format is used only when YouTube hands it a direct address, exactly as given; a ciphered
  format is skipped and no transform is run. Every client stays in the chain (a signed-in account still goes first through the TV client).
- `YouTubeNetworkPath.swift`: a "confirm you're not a bot" refusal is final; a second try is made only when the first failed or was too slow.
- Tests: `YouTubeSignatureTests`, `YouTubeIPv4TransportTests` removed; the extractor, client and network-path tests keep every case that still applies
  and the network-path cases now check the new rule.

Kept as they were (unofficial but not a circumvention of a technical measure; the owner approved unofficial endpoints for StreamSetu): providers that read
public pages or a public web client's identifier (SoundCloud's web key, Apple's web catalogue and lyrics token, Musixmatch, JioSaavn and the rest).

## Support files (`Sources/Laydio/Support`)

Copied unchanged except for names: `SQLite`, `DatabaseManager+Music`, `HTTPClient`, `RedirectPolicy`, `NetworkConfiguration`, `NetworkError`, `RequestBuilder`,
`RetryPolicy`, `ProxyConfig`, `ImageCache`, `CachePolicy`, `CacheCleaner`, `CredentialStore`, `KeychainManager`, `CredentialRedactor`, `Locked`,
`CollectionExtensions`, `Signposts`, `PerfProbe`, `MediaCommandRouter`, `SleepTimer`, `SponsorBlockClient`, `TMDBAccess`, `TestIsolation`,
`ArtworkService`, `NotificationPermission`, `SettingsComponents`, `SetuTimeline`, `MusicAssistantAction`.

Cut down to what Music and Podcasts use (the rest of each file served IPTV or video):
- `DatabaseManager`: no app-wide migrator or default database; every store passes its own (the music graph is the only one).
- `StorageService`: Laydio's own folders (below); the IPTV folders and playlist import are gone.
- `NetworkWatch`: the video player's recovery rules removed.
- `AudioOwnership` (from `ServiceMediaPolicy`): two participants, Music and Podcasts; the coordinator is unchanged.
- `NowPlayingArtwork` (from `NowPlayingService`): the Now Playing artwork builder only.
- `AssistantActions`: the `AssistantOutcome` type only.
- `AtlasMarkers`: control markers kept as stable ids for tests; with no Atlas assistant they record only when tests turn them on.
- `Extracted.swift`: `MetadataMatchService.attribution`/`isBearerToken`, `GlobalSearchService.score`, `PosterTint`, `SourceHeaders` rules,
  `MetadataNormalizer.normalize`/`cleanDisplay`, `LocalMedia.itemID`, each copied from the file named beside it.

Written for Laydio: `App/` (entry point, state, settings, container, `laydio://` links, global search model, licences, ambient light driver) and
`Design/` (the new design system: palette, colour, type, layout and motion tokens, stage backdrop, glass, the mark, wordmark and opening).
StreamSetu's `DesignSystem/Components` (artwork image, empty state, toasts, buttons, motion helpers) were moved into `Design/Components` and restyled.

## Other adaptations in copied files

- `MusicStorage`: the one-time move of an old `Application Support/StreamSetu/Music` folder is removed, so Laydio can never take StreamSetu's data.
- `MusicRoomSession`, `MusicDevices`: the device name comes from `MusicDeviceName` (System Configuration). `ProcessInfo.hostName` did a blocking DNS
  lookup on the main thread while Music started, which kept the window from opening on some networks (also present in StreamSetu).
- `MusicMainView`: no network proxy hookup (Laydio has no proxy setting).
- `PodcastsHub`: no app-lock check (Laydio has no app lock).
- `ExploreTestDriver`: the video-player commands of the UI test driver removed.
- Identity: user-visible names, the link scheme (`laydio://`), bundle-style ids (`com.laydio.music…`), the local network service (`_laydio._tcp`),
  drag types, keychain services, log subsystems, the HTTP user agent, environment variables (`LAYDIO_TESTING`, `LAYDIO_TEST_DATA`) and temp names,
  in code, tests and the Hindi and Telugu tables.

## Independent data

| What | StreamSetu | Laydio |
|---|---|---|
| Bundle id | `app.streamsetu.mac` | `com.laydio.music` |
| Preferences | its own domain | `com.laydio.music` |
| App support | `~/Library/Application Support/REDDY` | `~/Library/Application Support/Laydio` |
| Caches | `~/Library/Caches/REDDY` | `~/Library/Caches/Laydio` |
| Keychain | `StreamSetu.Music`, `app.reddy.iptv.credentials` | `com.laydio.music`, `com.laydio.music.credentials` |
| Links | `streamsetu://` | `laydio://` |
| Built-in service keys | its own generated files | `Scripts/gen-builtin-key.py` writes Laydio's own (gitignored) from `~/Documents/keys` |

## Tests adapted

Removed cases (each marked in its file with the reason): the Atlas assistant toolbox and coverage table, the Atlas screen catalogue, the Live TV guide
case of `Round9FixesTests`, Watch Movie handing audio to the video player, the library video player suite in `PodcastOverhaulTests`, the app-database
half of `databaseManagerMigratorParameterLeavesTheAppsMigrationsAlone`, the per-theme loops (Laydio has one look), the cipher registry suite.
Paths and names follow Laydio's layout (`Sources/Laydio`, `App/LaydioApp.swift`, `Tests/LaydioTests/...`). `Locked` (the test target's own box) is
in `Tests/LaydioTests/Support`.

## Open

- `MusicWiringTests.iosSourceListHasNoDuplicatesAndEveryFileExists` needs `ios/SharedSources.txt`, which comes with the iOS app.
- iOS and iPadOS app targets.
