// swift-tools-version:6.0
import PackageDescription

// LaydioCore: the platform-independent music engine, compiled for Android and Windows (and checked on macOS).
// It compiles the SAME source files as the Apple app, linked in by `Scripts/sync.sh` from `portable-files.txt`; no file is copied or moved,
// so the Mac, iPhone and iPad app is untouched. `Overlay/` holds the few portable stand-ins for Apple-only types.
let package = Package(
    name: "LaydioCore",
    products: [.library(name: "LaydioCore", type: .dynamic, targets: ["LaydioCore"])],
    dependencies: [.package(url: "https://github.com/apple/swift-crypto.git", from: "3.0.0")],
    targets: [
        // Apple platforms have SQLite3 and CryptoKit built in; Android and Windows get these.
        // The graph and library search use full-text tables (FTS5), which the amalgamation leaves out unless asked.
        .target(name: "SQLite3", path: "ThirdParty/SQLite3", publicHeadersPath: "include", cSettings: [.define("SQLITE_ENABLE_FTS5")]),
        .target(
            name: "LaydioCore",
            dependencies: [
                .target(name: "SQLite3", condition: .when(platforms: [.android, .windows, .linux])),
                .product(name: "Crypto", package: "swift-crypto", condition: .when(platforms: [.android, .windows, .linux])),
            ],
            path: "Sources/LaydioCore",
            swiftSettings: [.swiftLanguageMode(.v6), .define("LAYDIO_CORE")]
        ),
    ]
)
