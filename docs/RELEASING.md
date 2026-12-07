# Releasing Laydio Music Beta

Everything lives in this repository: the source, and the downloads (GitHub Releases). A release is named by date (for example `2026.12.06`). The iPhone and iPad beta goes to TestFlight.

1. Tests: `cd apple && swift build --build-tests && swift test --skip-build --no-parallel`. All must pass.
2. Mac: `apple/Scripts/make-app.sh release`, then sign with the Developer ID certificate (hardened runtime, timestamp), notarize with `notarytool` and staple. Then `Scripts/make-mac-packages.sh` builds `LaydioMusicBeta-<version>-Mac.zip` (the file the in-app updater reads) and `LaydioMusicBeta-<version>-Mac.dmg` (the first download; signed, notarized and stapled, about 2 extra minutes) in `apple/dist/`.
3. iPhone and iPad: archive with the App Store profiles and upload to TestFlight (App Store Connect app "Laydio Music Player", bundle id `com.laydio.music`). The version people see stays **1.0** (`VERSION` in `ios/Scripts/generate-project.py`) until the App Store release; every upload changes only the build number, which is shared with the Mac and counted up by `apple/Scripts/bump-build.py`.
4. Write `docs/releases/<tag>.md`.
5. `MAC=<version> Scripts/release.sh <tag> docs/releases/<tag>.md` checks both Mac files (signature, notarization, checksums), uploads them as a draft, confirms size and checksum, then publishes, and updates the download table in `README.md`.

Signing material is never in the repository: the Developer ID certificate and the App Store Connect key live in the Keychain and in `~/Documents/keys/`. `Scripts/check-no-secrets.sh` runs in CI and before a release.
