import Foundation
@testable import MediaDecoder
import Testing

@Test(arguments: [("Europe", 50), ("North America", 60), ("Japan", 60), ("Invalid", 0)])
func playStationVideoTimingReadsTheExecutableRegion(region: String, refresh: Int) {
    var executable = Data(count: 0x800)
    let marker = "Sony Computer Entertainment Inc. for \(region) area"
    executable.replaceSubrange(0x4c..<(0x4c + marker.utf8.count), with: marker.utf8)
    #expect(PlayStationVideoTiming(executable: executable) == PlayStationVideoTiming(rawValue: refresh))
    #expect(PlayStationVideoTiming(executable: Data()) == nil)
}

@Test func playStationVideoTimingPrefersTheMainRefreshTag() throws {
    let pal = try taggedPSF(refresh: "50")
    let ntsc = try taggedPSF(refresh: "60")
    let unknown = try taggedPSF(refresh: "59")
    #expect(PlayStationVideoTiming.taggedTrack(ntsc, loadOrder: [pal, ntsc]) == .ntsc)
    #expect(PlayStationVideoTiming.taggedTrack(unknown, loadOrder: [pal, unknown]) == .pal)
    #expect(PlayStationVideoTiming.taggedTrack(unknown, loadOrder: [unknown]) == nil)
}

private func taggedPSF(refresh: String) throws -> PortableSoundFile {
    var bytes = Data([0x50, 0x53, 0x46, 0x01])
    bytes.append(Data(count: 12))
    bytes.append(contentsOf: "[TAG]_refresh=\(refresh)\n".utf8)
    return try PortableSoundFile(bytes, version: 1)
}
