import Foundation
import MediaDecoder
import PlayerAudio
@testable import PlayerCatalog
import PlayerDomain
import PlayerStorage
import Testing

@Test func xaDecodesStereoAcrossBuffersAndFinishesWithLoopEnabled() throws {
    var sector = xaSector(samples: 0x8f)
    sector[24 + 128 + 5] = 0x1c // Right-channel filter at the start of the second group.
    var riff = Data(repeating: 0, count: 44)
    riff.replaceSubrange(0..<4, with: "RIFF".utf8)
    riff.replaceSubrange(8..<16, with: "CDXAfmt ".utf8)
    riff[16] = 16
    riff.replaceSubrange(36..<40, with: "data".utf8)
    riff[43] = 1 // Stale RIFF lengths do not define the number of readable sectors.
    riff.append(sector)

    let decoder = try MediaDecoder.open(riff, as: .xa)
    #expect(decoder.trackCount == 1)
    #expect(decoder.outputSampleRate == 37_800)
    #expect(decoder.loopEnabled)
    #expect(!decoder.willLoop)
    #expect(Array(try xaRender(decoder, frames: 110).suffix(2)) == [-1, -8])
    #expect(try xaRender(decoder, frames: 3) == [-1, -8, -1, -8, -1, -15])
    #expect(try xaRender(decoder, frames: 2_016).count == (2_016 - 113) * 2)
    #expect(decoder.ended)
    #expect(try xaRender(decoder, frames: 1).isEmpty)
}

@Test func xaSeparatesInterleavedStreamsAndTreatsEOFAsABoundary() throws {
    var data = xaSector(channel: 0, samples: 0x11)
    data.append(xaSector(channel: 1, coding: 4, samples: 0x32))
    data.append(xaSector(channel: 0, submode: 0x08, samples: 0xff))
    data.append(xaSector(channel: 0, submode: 0xe5, samples: 0x44))
    data.append(xaSector(channel: 0, samples: 0x55))

    let first = try MediaDecoder.open(data, as: .xa)
    #expect(first.trackCount == 3)
    #expect(try xaRender(first, frames: 2_015).count == 4_030)
    #expect(try xaRender(first, frames: 2) == [1, 1, 4, 4])
    #expect(try xaRender(first, frames: 2_016).count == 4_030)
    #expect(first.ended)

    let second = try MediaDecoder.open(data, as: .xa, trackIndex: 1)
    #expect(second.outputSampleRate == 18_900)
    let mono = try xaRender(second, frames: 29)
    #expect(Array(mono.prefix(2)) == [2, 2])
    #expect(Array(mono.suffix(2)) == [3, 3])

    let third = try MediaDecoder.open(data, as: .xa, trackIndex: 2)
    #expect(try xaRender(third, frames: 1) == [5, 5])
    #expect(throws: MediaDecodeError.self) { try MediaDecoder.open(data, as: .xa, trackIndex: 3) }
}

@Test func xaSeparatesFileNumbersOnTheSameChannel() throws {
    var data = xaSector(fileNumber: 1, samples: 0x11)
    data.append(xaSector(fileNumber: 2, samples: 0x22))
    data.append(xaSector(fileNumber: 1, submode: 0xe5, samples: 0x33))
    data.append(xaSector(fileNumber: 2, submode: 0xe5, samples: 0x44))

    let first = try MediaDecoder.open(data, as: .xa)
    let second = try MediaDecoder.open(data, as: .xa, trackIndex: 1)
    #expect(first.trackCount == 2)
    #expect(try xaRender(first, frames: 4_033) == Array(repeating: 1, count: 4_032)
        + Array(repeating: 3, count: 4_032))
    #expect(try xaRender(second, frames: 4_033) == Array(repeating: 2, count: 4_032)
        + Array(repeating: 4, count: 4_032))
    #expect(first.ended && second.ended)
}

@Test func xaRejectsTruncatedAndNonAudioFiles() {
    let sector = xaSector()
    #expect(throws: MediaDecodeError.self) { try MediaDecoder.open(sector.dropLast(), as: .xa) }
    #expect(throws: MediaDecodeError.self) { try MediaDecoder.open(xaSector(submode: 0x08), as: .xa) }
    #expect(throws: MediaDecodeError.self) { try MediaDecoder.open(xaSector(coding: 3), as: .xa) }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["MSW_XA_ARCHIVE"] != nil))
func importsAndDecodesBombermanWorld() async throws {
    let env = ProcessInfo.processInfo.environment
    let path = try #require(env["MSW_XA_ARCHIVE"])
    let archives = [path] + [env["MSW_XA_7Z_ARCHIVE"]].compactMap { $0 }
    for archive in archives {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LibraryStore(root: root)
        let url = URL(fileURLWithPath: archive)
        let report: ImportReport
        if url.pathExtension == "zip" {
            report = try await store.importCatalogArchive(
                url, id: "test:xa", title: "Bomberman World", profile: CatalogConsole.playstation.transferPolicy.profile
            )
        } else {
            report = try await store.importFile(url)
        }
        #expect(report.added == 35)
        #expect(report.issues.isEmpty)

        let tracks = try await store.tracks()
        #expect(tracks.count == 35)
        for track in tracks {
            #expect(track.title == (track.sourceName as NSString).deletingPathExtension)
            let decoder = try MediaDecoder.open(await store.mediaURL(for: track), trackIndex: track.trackIndex)
            #expect(decoder.outputSampleRate == 37_800)
            #expect(!decoder.willLoop)
            var audible = false
            while !decoder.ended, !audible {
                let samples = try xaRender(decoder, frames: 8_192)
                try #require(!samples.isEmpty)
                audible = samples.contains { $0 != 0 }
            }
            #expect(audible)
        }
    }
}

func verifyXAPlayback(_ player: AudioPlayback, in root: URL) async throws {
    let file = root.appending(path: "finite.xa")
    try xaSector().write(to: file)
    let events = AsyncStream.makeStream(of: AudioPlayback.Event.self)
    try await player.start(file: file, durationLimit: .whenNotLooping(20)) { event in
        events.continuation.yield(event)
        events.continuation.finish()
    }
    guard case let .ended(elapsed) = await firstPlaybackEvent(in: events.stream) else {
        await player.stop()
        Issue.record("Expected CD-XA to finish through the audio graph")
        return
    }
    #expect(elapsed == 2_016.0 / 37_800)
}

private func xaRender(_ decoder: any StereoDecoder, frames: Int) throws -> [Int16] {
    var pcm = [Int16](repeating: 0, count: frames * 2)
    let rendered = try pcm.withUnsafeMutableBufferPointer { try decoder.renderFrames(into: $0) }
    return Array(pcm.prefix(rendered * 2))
}

private func xaSector(
    fileNumber: UInt8 = 1, channel: UInt8 = 0, coding: UInt8 = 1, submode: UInt8 = 0x64, samples: UInt8 = 0x11
) -> Data {
    var data = Data(repeating: 0, count: 2_352)
    data.replaceSubrange(1..<11, with: Array(repeating: UInt8(0xff), count: 10))
    data[15] = 2
    data.replaceSubrange(16..<20, with: [fileNumber, channel, submode, coding])
    // The original archive contains altered duplicate subheaders.
    for offset in stride(from: 24, to: 24 + 18 * 128, by: 128) {
        data.replaceSubrange(offset..<(offset + 16), with: Array(repeating: UInt8(12), count: 16))
        data.replaceSubrange((offset + 16)..<(offset + 128), with: Array(repeating: samples, count: 112))
    }
    return data
}
