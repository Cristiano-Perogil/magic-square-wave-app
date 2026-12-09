// swift-tools-version: 6.2
import PackageDescription

// Keep interpreter throughput above the audio clock in local debug builds.
let emulatorOptimization: CSetting = .unsafeFlags(["-O2"], .when(configuration: .debug))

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
        .target(name: "CSevenZip", exclude: ["LICENSE"],
                cSettings: [.define("Z7_EXTRACT_ONLY"), .define("Z7_PPMD_SUPPORT")]),
        .target(name: "CBRSTM", exclude: ["LICENSE"]),
        .target(name: "CPlayStationAudio", exclude: ["LICENSE"],
                cSettings: [.headerSearchPath("psx"), emulatorOptimization]),
        .target(name: "CNintendoDSAudio", exclude: ["LICENSE", "Core/freebios/drastic_bios_readme.txt",
                                                  "Core/freebios/bios_common.S"], cSettings: [emulatorOptimization]),
        .target(name: "SPCDecoder", dependencies: ["CGME"]),
        .target(
            name: "MediaDecoder", dependencies: ["PlayerDomain", "SPCDecoder", "CBRSTM", "CMiniz",
                                                 "CPlayStationAudio", "CNintendoDSAudio"],
            resources: [.copy("Resources")]
        ),
        .target(
            name: "PlayerStorage",
            dependencies: ["PlayerDomain", "MediaDecoder", "CMiniz", "CSevenZip"],
            resources: [.process("Resources")]
        ),
        .target(name: "PlayerAudio", dependencies: ["MediaDecoder", "PlayerDomain"]),
        .target(name: "TrackMetadata", dependencies: ["PlayerDomain"]),
        .target(name: "PlayerCatalog", dependencies: ["PlayerDomain", "PlayerStorage", "TrackMetadata"],
                resources: [.process("Resources")]),
        .testTarget(name: "PlayerKitTests", dependencies: ["PlayerStorage", "PlayerCatalog", "SPCDecoder", "MediaDecoder", "PlayerAudio", "TrackMetadata", "CMiniz"], exclude: ["Fixtures"]),
    ],
    cxxLanguageStandard: .cxx17
)
