# Releasing Laydio Music Beta

Everything lives in this repository: the source, and the downloads (GitHub Releases). A release is named by date (for example `2026.12.06`). The iPhone and iPad beta goes to TestFlight.

1. Tests: `cd apple && swift build --build-tests && swift test --skip-build --no-parallel`. All must pass.
2. Mac: `apple/Scripts/make-app.sh release`, then sign with the Developer ID certificate (hardened runtime, timestamp), notarize with `notarytool` and staple. Then `Scripts/make-mac-packages.sh` builds `LaydioMusicBeta-<version>-Mac.zip` (the file the in-app updater reads) and `LaydioMusicBeta-<version>-Mac.dmg` (the first download; signed, notarized and stapled, about 2 extra minutes) in `apple/dist/`.
3. iPhone and iPad: archive with the App Store profiles and upload to TestFlight (App Store Connect app "Laydio Music Player", bundle id `com.laydio.music`). The version people see stays **1.0** (`VERSION` in `ios/Scripts/generate-project.py`) until the App Store release; every upload changes only the build number, which is shared with the Mac and counted up by `apple/Scripts/bump-build.py`.
4. Write `docs/releases/<tag>.md`.
5. `MAC=<version> Scripts/release.sh <tag> docs/releases/<tag>.md` runs every gate first (`Scripts/verify-release-artifacts.sh`: committed and pushed code, the app built from it, signature, notarization, versions, secrets, attribution, dependencies, notes, tag) and uploads nothing unless all pass. Then it uploads as a draft one file at a time (four tries each), checks size and SHA-256 of what arrived, publishes as the latest release, and runs `Scripts/update-feed.sh` (signed update-feed entry and the README download table). If the feed step fails, fix the cause and run `MAC=<version> Scripts/update-feed.sh <tag> <notes>`; it adds nothing twice. Then `git push origin main` so the feed goes live.
6. `Scripts/test-release-gates.sh` tests the gates themselves with stand-ins (nothing real is touched); it runs in CI.
7. `python3 Scripts/audit-dependencies.py` checks the pinned Swift packages against the public OSV database; the release gate runs it. `REPLACE=1` is needed to replace a published tag.

Signing material is never in the repository: the Developer ID certificate and the App Store Connect key live in the Keychain and in `~/Documents/keys/`. `Scripts/check-no-secrets.sh` runs in CI and before a release.
