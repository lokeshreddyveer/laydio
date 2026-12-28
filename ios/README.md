# Laydio for iPhone and iPad

One universal SwiftUI app (iOS 18+), bundle id `com.laydio.music`. It compiles the same Laydio sources as the Mac app, in place from
`../apple/Sources/Laydio` (platform-only code sits inside `#if os(macOS)` / `#else`), Chromaprint from `../apple/Sources/CChromaprint`,
and the iOS-only files in `Laydio/` (Info.plist, icon, launch colour).

## Generate and build

    python3 Scripts/update-sources.py        # writes SharedSources.txt from ../apple/Sources/Laydio
    python3 Scripts/generate-project.py      # writes Laydio.xcodeproj (never edit it by hand)
    xcodebuild -project Laydio.xcodeproj -scheme Laydio -destination 'generic/platform=iOS Simulator' build

The generator also runs `../apple/Scripts/gen-builtin-key.py`, so the built-in service keys are compiled in when the key files exist.
Those key files are not in the repository (`apple/Sources/Laydio/Generated/` is ignored), and the checked-in `Laydio.xcodeproj` lists them. On a fresh clone run both scripts
first; opening the checked-in project as it is reports the generated files as missing.

## Run it on your iPhone or iPad

Run the generator, open `Laydio.xcodeproj`, and choose the device. The project signs manually (Apple Development, the provisioning profile named "Laydio iOS Development"),
with the team the generator keeps in `.signing-team`; to sign with your own team, change the team there and the profile name in `Scripts/generate-project.py`, then generate again.
