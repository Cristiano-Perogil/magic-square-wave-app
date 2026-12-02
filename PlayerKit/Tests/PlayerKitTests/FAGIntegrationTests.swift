import Foundation
import MediaDecoder
import PlayerStorage
import Testing

@Test func fagDecodesDataWithANonzeroStartIndex() throws {
    let header: [UInt8] = [1, 0, 0, 0, 12, 0, 0, 0, 44, 0, 0, 0]
    let left = Data([12, 0] + Array(repeating: 0x11, count: 14))
    let right = Data([12, 0] + Array(repeating: 0x22, count: 14))
    let storage = Data(repeating: 0, count: 64) + Data(header) + left + right
    let slice = storage.dropFirst(64)
    try #require(slice.startIndex == 64)

    let decoder = try MediaDecoder.open(slice, as: .fag)
    var samples = [Int16](repeating: 0, count: 56)
    let frames = try samples.withUnsafeMutableBufferPointer { try decoder.renderFrames(into: $0) }
    #expect(frames == 28)
    #expect(samples == Array(repeating: [Int16(1), 2], count: 28).flatMap { $0 })
    #expect(decoder.ended)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["MSW_FAG_ARCHIVE"] != nil))
func importsAndPlaysRealFAGArchive() async throws {
    let path = try #require(ProcessInfo.processInfo.environment["MSW_FAG_ARCHIVE"])
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = LibraryStore(root: root)
    let report = try await store.importCatalogArchive(
        URL(fileURLWithPath: path), id: "test:fag", title: "FAG", profile: .largeArchive
    )
    print("FAG import added=\(report.added) issues=\(report.issues)")
    #expect(report.added >= 23)
    let tracks = try await store.tracks()
    for track in tracks {
        let decoder = try MediaDecoder.open(await store.mediaURL(for: track), trackIndex: track.trackIndex)
        var samples = [Int16](repeating: 0, count: 4096)
        let count = try samples.withUnsafeMutableBufferPointer { try decoder.renderFrames(into: $0) }
        #expect(count > 0)
    }
}
