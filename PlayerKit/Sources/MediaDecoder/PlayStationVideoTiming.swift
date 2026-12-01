import Foundation

enum PlayStationVideoTiming: Int {
    case pal = 50
    case ntsc = 60

    init?(tag: String) {
        guard let rate = Int(tag) else { return nil }
        self.init(rawValue: rate)
    }

    static func taggedTrack(_ track: PortableSoundFile, loadOrder: [PortableSoundFile]) -> Self? {
        for file in [track] + loadOrder {
            if let tag = file.tags["_refresh"], let timing = Self(tag: tag) { return timing }
        }
        return nil
    }

    init?(executable: Data) {
        let markerStart = 0x4c
        let headerSize = 0x800
        guard executable.count >= headerSize else { return nil }
        let bytes = executable[markerStart..<headerSize].prefix { $0 != 0 }
        guard let marker = String(bytes: bytes, encoding: .ascii) else { return nil }
        if marker.localizedCaseInsensitiveContains("Europe") {
            self = .pal
        } else if marker.localizedCaseInsensitiveContains("Japan")
                    || marker.localizedCaseInsensitiveContains("North America") {
            self = .ntsc
        } else {
            return nil
        }
    }
}
