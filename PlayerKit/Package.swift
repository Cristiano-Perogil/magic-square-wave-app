// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PlayerKit",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "PlayerKit", targets: ["PlayerDomain", "PlayerStorage", "PlayerAudio", "PlayerCatalog", "TrackMetadata"]),
    ],
    targets: [
        .target(name: "PlayerDomain"),
        .target(
            name: "CGME", exclude: ["LICENSE.LGPL-2.1", "LICENSE.GPL-2"],
            cxxSettings: [.define("BLARGG_LITTLE_ENDIAN")]
        ),
        .target(name: "CMiniz", exclude: ["LICENSE"]),
        .target(name: "CBRSTM", exclude: ["LICENSE"]),
        .target(name: "SPCDecoder", dependencies: ["CGME"]),
        .target(name: "MediaDecoder", dependencies: ["PlayerDomain", "SPCDecoder", "CBRSTM"]),
        .target(
            name: "PlayerStorage",
            dependencies: ["PlayerDomain", "MediaDecoder", "CMiniz"],
            resources: [.process("Resources")]
        ),
        .target(name: "PlayerAudio", dependencies: ["MediaDecoder"]),
        .target(name: "TrackMetadata", dependencies: ["PlayerDomain"]),
        .target(name: "PlayerCatalog", dependencies: ["PlayerStorage", "TrackMetadata"], resources: [.process("Resources")]),
        .testTarget(name: "PlayerKitTests", dependencies: ["PlayerStorage", "PlayerCatalog", "SPCDecoder", "MediaDecoder", "PlayerAudio", "TrackMetadata", "CMiniz"], exclude: ["Fixtures"]),
    ],
    cxxLanguageStandard: .cxx17
)
