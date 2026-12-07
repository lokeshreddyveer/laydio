# Building

## Folders
- `apple/`: Swift package for the Mac app and all shared code (`Sources/Laydio`), tests (`Tests/LaydioTests`), packaging scripts (`Scripts/`).
- `ios/`: generator for the iPhone, iPad, widgets and Watch project. It compiles the same sources in place. `Laydio.xcodeproj` is generated; never edit it by hand.
- `windows/`: early Windows skeleton.
- `legal/`, `docs/`, `Scripts/`: policies, documentation, repository checks and release tooling.

## Mac
    cd apple
    swift build --build-tests
    swift test --skip-build --no-parallel      # the full suite needs --no-parallel
    Scripts/make-app.sh release                # dist/Laydio.app

## iPhone and iPad
    cd ios
    python3 Scripts/update-sources.py && python3 Scripts/generate-project.py
    xcodebuild -project Laydio.xcodeproj -scheme Laydio -configuration Release -destination 'generic/platform=iOS' build

Signing uses manual profiles named "Laydio iOS Development", "Laydio Widgets Development" and "Laydio Watch Development" (App Store: "Laydio App Store", "Laydio Widgets App Store", "Laydio Watch App Store"). Profiles, keys and certificates are never in the repository.

## Compatibility
macOS 14, iOS 18. Swift 6 language mode.
