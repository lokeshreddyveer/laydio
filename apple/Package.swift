// swift-tools-version:6.0
import PackageDescription
import Foundation

// Optional built-in service keys are generated, gitignored files (Scripts/gen-builtin-key.py reads them from the owner's key folder at build time).
// The code that reads each key is compiled only when its generated file exists.
let generatedDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Sources/Laydio/Generated").path
let builtInFlag: [SwiftSetting] = [
    ("GeneratedTMDB", "LAYDIO_BUILTIN_TMDB"), ("GeneratedFanart", "LAYDIO_BUILTIN_FANART"),
    ("GeneratedLastFM", "LAYDIO_BUILTIN_LASTFM"), ("GeneratedLastFMSecret", "LAYDIO_BUILTIN_LASTFM_SECRET"),
    ("GeneratedAcoustID", "LAYDIO_BUILTIN_ACOUSTID"), ("GeneratedSetlistFM", "LAYDIO_BUILTIN_SETLISTFM"),
    ("GeneratedCommunityLyrics", "LAYDIO_BUILTIN_COMMUNITY_LYRICS"),
]
.filter { FileManager.default.fileExists(atPath: generatedDir + "/" + $0.0 + ".swift") }
.map { .define($0.1) }

let package = Package(
    name: "Laydio",
    platforms: [.macOS(.v14)],
    dependencies: [
        // Updates for the downloadable Mac app (signed feed). Mac only: iPhone and iPad update through TestFlight or the App Store.
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.0"),
    ],
    targets: [
        // Chromaprint 1.6.2 (acoustid.org/chromaprint), vendored unmodified, with Apple's vDSP for the FFT.
        // Its resampler is FFmpeg-derived (LGPL 2.1), so it stays a separate target with its own LICENSE.md.
        .target(
            name: "CChromaprint",
            path: "Sources/CChromaprint",
            exclude: ["LICENSE.md"],
            publicHeadersPath: "include",
            cxxSettings: [.headerSearchPath("."), .define("HAVE_CONFIG_H"), .define("CHROMAPRINT_NODLL")],
            linkerSettings: [.linkedFramework("Accelerate")]
        ),
        .executableTarget(
            name: "Laydio",
            dependencies: ["CChromaprint", .product(name: "Sparkle", package: "Sparkle", condition: .when(platforms: [.macOS]))],
            path: "Sources/Laydio",
            exclude: ["Services/Music/Plugins/SAMPLE-PLUGIN.md"],
            swiftSettings: [.swiftLanguageMode(.v6)] + builtInFlag
        ),
        .testTarget(
            name: "LaydioTests",
            dependencies: ["Laydio"],
            path: "Tests/LaydioTests",
            exclude: ["Music/Fixtures", "Music/Artwork/Fixtures", "Fixtures"]
        ),
    ],
    cxxLanguageStandard: .cxx17
)
