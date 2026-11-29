// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PlayerKit",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "PlayerKit", targets: ["PlayerDomain", "PlayerStorage", "PlayerAudio", "PlayerCatalog"]),
    ],
    targets: [
        .target(name: "PlayerDomain"),
        .target(
            name: "CGME", exclude: ["LICENSE.LGPL-2.1", "LICENSE.GPL-2"],
            cxxSettings: [.define("BLARGG_LITTLE_ENDIAN")]
        ),
        .target(name: "CMiniz", exclude: ["LICENSE"]),
        .target(name: "SPCDecoder", dependencies: ["CGME"]),
        .target(
            name: "PlayerStorage",
            dependencies: ["PlayerDomain", "SPCDecoder", "CMiniz"],
            resources: [.process("Resources")]
        ),
        .target(name: "PlayerAudio", dependencies: ["SPCDecoder"]),
        .target(name: "PlayerCatalog", dependencies: ["PlayerStorage"], resources: [.process("Resources")]),
        .testTarget(name: "PlayerKitTests", dependencies: ["PlayerStorage", "PlayerCatalog", "SPCDecoder", "CMiniz"], exclude: ["Fixtures"]),
    ],
    cxxLanguageStandard: .cxx17
)
