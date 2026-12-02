import Foundation
import MediaDecoder
import PlayerStorage
import Testing

@Test(.enabled(if: ProcessInfo.processInfo.environment["MSW_CTR_ARCHIVE"] != nil))
func crashTeamRacingPSFDecodesFromInstalledLibrary() async throws {
    let path = try #require(ProcessInfo.processInfo.environment["MSW_CTR_ARCHIVE"])
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = LibraryStore(root: root)
    let report = try await store.importCatalogArchive(
        URL(fileURLWithPath: path), id: "test:ctr", title: "Crash Team Racing", profile: .largeArchive
    )
    #expect(report.issues.isEmpty)
    let reopened = LibraryStore(root: root)
    let tracks = try await reopened.tracks().filter { $0.format == .psf || $0.format == .minipsf }
    #expect(tracks.count == 39)

    for track in tracks {
        let decoder = try MediaDecoder.open(await reopened.mediaURL(for: track), trackIndex: track.trackIndex)
        var samples = [Int16](repeating: 0, count: 4_096)
        // A driver can produce signal briefly before getting stuck on an unset callback.
        for second in 1...2 {
            var remaining = decoder.outputSampleRate
            var audible = false
            while remaining > 0 {
                let capacity = min(remaining, samples.count / 2)
                let frames = try samples.withUnsafeMutableBufferPointer { buffer in
                    try decoder.renderFrames(into: .init(start: buffer.baseAddress, count: capacity * 2))
                }
                try #require(frames > 0)
                remaining -= frames
                audible = audible || samples.prefix(frames * 2).contains { abs(Int($0)) > 128 }
            }
            #expect(audible, "\(track.sourceName) deve gerar áudio no segundo \(second)")
        }
    }
}
