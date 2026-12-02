import AVFAudio
import Foundation
import MediaDecoder
@testable import PlayerAudio
import PlayerDomain
import Testing

@Test func wiiBRSTMKeepsTheIntroAndRestoresDSPHistoryAtAnUnalignedLoop() throws {
    let decoder = try MediaDecoder.open(wiiBRSTMSample(), as: .brstm)
    #expect(decoder.outputSampleRate == 32_000)
    #expect(decoder.trackCount == 1)
    let expected = Array(1...28) + Array(6...28) + Array(6...8)
    let stereo = expected.flatMap { [Int16($0), Int16($0)] }
    #expect(try render(decoder, frames: 54) == stereo)
    #expect(!decoder.ended)
}

@Test func wiiBRSTMSelectsPrimaryTrackAndReadsPCMAtNativeSampleRate() throws {
    var fixture = wiiBRSTMSample()
    fixture[0x60] = 1
    fixture[0x61] = 0
    fixture[0x62] = 2
    fixture.put(22_050, at: 0x64, width: 2)
    fixture.put(2, at: 0x6c)
    fixture.put(1, at: 0x74)
    fixture.put(4, at: 0x78)
    fixture.put(2, at: 0x7c)
    fixture.put(4, at: 0x80)
    fixture.put(2, at: 0x84)
    fixture.put(4, at: 0x88)
    fixture[0xa0] = 2
    fixture[0xa1] = 1
    fixture[0xa2] = 0
    fixture.put(17, at: 0x108, width: 2)
    fixture.put(37, at: 0x10a, width: 2)
    fixture.put(12, at: 0x10c, width: 2)
    fixture.put(34, at: 0x10e, width: 2)

    let decoder = try MediaDecoder.open(fixture, as: .brstm)
    #expect(decoder.outputSampleRate == 22_050)
    #expect(try render(decoder, frames: 17) == [12, 17, 34, 37])
    #expect(decoder.ended)
    #expect(try render(decoder, frames: 1).isEmpty)
}

@Test func wiiBNSAllowsHeaderWrappingAndStopsAtDeclaredSampleCount() throws {
    let decoder = try MediaDecoder.open(wiiBNSSample(), as: .bns)
    #expect(decoder.outputSampleRate == 44_100)
    let mono = Array(6...19).map(Int16.init)
    #expect(try render(decoder, frames: 100) == mono.flatMap { [$0, $0] })
    #expect(decoder.ended)
}

@Test func wiiASTPlaysTheIntroLoopsAcrossBlocksAndCanFinishAfterTurningLoopOff() throws {
    let decoder = try MediaDecoder.open(wiiASTSample(), as: .ast)
    #expect(decoder.outputSampleRate == 32_000)
    let repeated: [Int16] = [1, 2, 3, 4, 5, 2, 3, 4]
    #expect(try render(decoder, frames: 8) == repeated.flatMap { [$0, -$0] })
    #expect(!decoder.ended)
    decoder.loopEnabled = false
    #expect(try render(decoder, frames: 8) == [5, -5, 6, -6, 7, -7])
    #expect(decoder.ended)
    #expect(try render(decoder, frames: 1).isEmpty)
}

@Test func wiiASTFinishesWithLoopOnWhenTheFileHasNoLoopAndMixesSurround() throws {
    let decoder = try MediaDecoder.open(wiiASTSample(channels: 4, loop: nil), as: .ast)
    #expect(decoder.loopEnabled)
    let stereo = (1...7).map { Int16($0 + 181) }.flatMap { [$0, -$0] }
    #expect(try render(decoder, frames: 10) == stereo)
    #expect(decoder.ended)
}

@Test func wiiASTRejectsMalformedBlocksAndLoopPoints() throws {
    let valid = wiiASTSample()
    for (offset, value) in [(8, 0x10), (20, 9), (24, 5), (28, 8), (64, 0), (68, 0xffff_ffff), (68, 3)] {
        var malformed = valid
        malformed.put(value, at: offset)
        #expect(throws: MediaDecodeError.self) { try MediaDecoder.open(malformed, as: .ast) }
    }
    #expect(throws: MediaDecodeError.self) { try MediaDecoder.open(valid.dropLast(), as: .ast) }
    #expect(throws: MediaDecodeError.self) { try MediaDecoder.open(valid, as: .ast, trackIndex: 1) }
}

@Test func wiiASTAcceptsTheMissingFinalAlignmentUnitWithoutReadingPastTheFile() throws {
    var data = Data(wiiASTSample(loop: nil).prefix(64))
    var block = Data(count: 128)
    block.put("BLCK", at: 0)
    block.put(64, at: 4)
    for frame in 0..<32 { block.put(1, at: 32 + frame * 2, width: 2) }
    for frame in 0..<16 { block.put(-2, at: 96 + frame * 2, width: 2) }
    data.append(block)
    data.put(block.count, at: 4)
    data.put(32, at: 20)
    let decoder = try MediaDecoder.open(data, as: .ast)
    let expected = Array(repeating: [Int16(1), -2], count: 16) + Array(repeating: [Int16(1), 0], count: 16)
    #expect(try render(decoder, frames: 33) == expected.flatMap { $0 })
    #expect(decoder.ended)
}

// Two differently sized PCM16 blocks. The eighth frame is padding.
func wiiASTSample(channels: Int = 2, loop: Range<Int>? = 1..<5) -> Data {
    var data = Data(count: 64)
    data.put("STRM", at: 0)
    data.put(0x00010010, at: 8)
    data.put(channels, at: 12, width: 2)
    data.put(loop == nil ? 0 : 0xffff, at: 14, width: 2)
    data.put(32_000, at: 16)
    data.put(7, at: 20)
    data.put(loop?.lowerBound ?? 0, at: 24)
    data.put(loop?.upperBound ?? 0, at: 28)
    for frames in [1...3, 4...8] {
        let stride = frames.count * 2
        var block = Data(count: 32 + channels * stride)
        block.put("BLCK", at: 0)
        block.put(stride, at: 4)
        for (index, frame) in frames.enumerated() {
            for channel in 0..<channels {
                let value = channel < 2 ? frame : 256
                block.put(channel.isMultiple(of: 2) ? value : -value, at: 32 + channel * stride + index * 2, width: 2)
            }
        }
        data.append(block)
    }
    data.put(data.count - 64, at: 4)
    return data
}

@Test func wiiDecoderRejectsInvalidOffsetsGeometryAndExtensions() throws {
    let valid = wiiBRSTMSample()
    for (offset, value) in [(0x10, 0xffff_ffff), (0x68, 28), (0x70, 0xffff_ffff), (0x78, 0xffff_ffff), (0x88, 0)] {
        var invalid = valid
        invalid.put(value, at: offset)
        #expect(throws: MediaDecodeError.self) { try MediaDecoder.open(invalid, as: .brstm) }
    }
    #expect(throws: MediaDecodeError.self) { try MediaDecoder.open(valid, as: .bns) }
    #expect(throws: MediaDecodeError.self) { try MediaDecoder.open(valid.dropLast(), as: .brstm) }
    #expect(throws: MediaDecodeError.self) { try MediaDecoder.open(valid, as: .brstm, trackIndex: 1) }
    var invalidBanner = wiiBNSSample()
    invalidBanner.put(0xffff_ffff, at: 0x64)
    #expect(throws: MediaDecodeError.self) { try MediaDecoder.open(invalidBanner, as: .bns) }
}

// Synthetic one-channel BRSTM. Each 8-byte packet holds fourteen +1 deltas with unity history feedback.
func wiiBRSTMSample() -> Data {
    var data = Data(count: 0x118)
    data.put("RSTM", at: 0)
    data.put(0xfeff0100, at: 4)
    data.put(data.count, at: 8)
    data.put(0x40, at: 0x0c, width: 2)
    data.put(0x40, at: 0x10)
    data.put(0xc0, at: 0x14)
    data.put(0x100, at: 0x20)
    data.put(0x18, at: 0x24)
    data.put("HEAD", at: 0x40)
    data.put(0xc0, at: 0x44)
    data.put(0x18, at: 0x4c)
    data.put(0x48, at: 0x54)
    data.put(0x60, at: 0x5c)
    data[0x60] = 2
    data[0x61] = 1
    data[0x62] = 1
    data.put(32_000, at: 0x64, width: 2)
    data.put(5, at: 0x68)
    data.put(28, at: 0x6c)
    data.put(0x108, at: 0x70)
    for (offset, value) in [(0x74, 2), (0x78, 8), (0x7c, 14), (0x80, 8), (0x84, 14), (0x88, 8)] {
        data.put(value, at: offset)
    }
    data[0x90] = 1
    data.put(0x58, at: 0x98)
    data[0xa0] = 1
    data[0xa8] = 1
    data.put(0x70, at: 0xb0)
    data.put(0x78, at: 0xbc)
    data.put(2048, at: 0xc0, width: 2)
    data.put("DATA", at: 0x100)
    data.put(0x18, at: 0x104)
    data.replaceSubrange(0x108..<0x118, with: [0] + Array(repeating: 0x11, count: 7) + [0] + Array(repeating: 0x11, count: 7))
    return data
}

// Synthetic IMD5-wrapped mono BNS. The DSP state starts at 5 and the packet adds +1 to each sample.
func wiiBNSSample() -> Data {
    var data = Data(count: 0xb0)
    data.put("IMD5", at: 0)
    data.put(0x90, at: 4)
    data.put("BNS ", at: 0x20)
    data.put(0xfeff0100, at: 0x24)
    data.put(0x90, at: 0x28)
    data.put(0x20, at: 0x2c, width: 2)
    data.put(2, at: 0x2e, width: 2)
    data.put(0x20, at: 0x30)
    data.put(0x60, at: 0x34)
    data.put(0x80, at: 0x38)
    data.put(0x10, at: 0x3c)
    data.put("INFO", at: 0x40)
    data.put(0x60, at: 0x44)
    data[0x4a] = 1
    data.put(44_100, at: 0x4c, width: 2)
    data.put(14, at: 0x54)
    data.put(0x18, at: 0x58)
    data.put(0x1c, at: 0x60)
    data.put(0x28, at: 0x68)
    data.put(2048, at: 0x70, width: 2)
    data.put(5, at: 0x94, width: 2)
    data.put("DATA", at: 0xa0)
    data.put(0x10, at: 0xa4)
    data.replaceSubrange(0xa8..<0xb0, with: [0] + Array(repeating: 0x11, count: 7))
    return data
}

func render(_ decoder: any StereoDecoder, frames: Int) throws -> [Int16] {
    var samples = [Int16](repeating: 0, count: frames * 2)
    let count = try samples.withUnsafeMutableBufferPointer { try decoder.renderFrames(into: $0) }
    return Array(samples.prefix(count * 2))
}

private extension Data {
    mutating func put(_ value: Int, at offset: Int, width: Int = 4) {
        for byte in 0..<width {
            self[offset + byte] = UInt8(truncatingIfNeeded: value >> (8 * (width - byte - 1)))
        }
    }

    mutating func put(_ marker: String, at offset: Int) {
        replaceSubrange(offset..<(offset + marker.utf8.count), with: marker.utf8)
    }
}

@Test func wiiBRSTMSingleBlockMayBeShorterThanItsNominalInterleave() throws {
    var fixture = wiiBRSTMSample()
    fixture[0x61] = 0
    fixture.put(8, at: 0x6c)
    fixture.put(1, at: 0x74)
    fixture.put(8_192, at: 0x78)
    fixture.put(14_336, at: 0x7c)
    fixture.put(5, at: 0x80)
    fixture.put(8, at: 0x84)

    let decoder = try MediaDecoder.open(fixture, as: .brstm)
    #expect(try render(decoder, frames: 24) == Array(1...8).flatMap { [Int16($0), Int16($0)] })
    #expect(decoder.ended)
}


@Test(.enabled(if: ProcessInfo.processInfo.environment["MSW_WII_TEST_AUDIO_GRAPH"] == "1"))
func wiiAudioGraphChangesSampleRateAndDeliversFiniteEnd() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let loop = root.appending(path: "loop.brstm")
    let banner = root.appending(path: "banner.bns")
    let blockSize = 2_048
    var streamData = Data(wiiBRSTMSample().prefix(0x108))
    streamData.append(Data(count: blockSize))
    streamData[0x60] = 0 // PCM8. A complete loop fills one output buffer.
    streamData.put(streamData.count, at: 8)
    streamData.put(0, at: 0x68)
    streamData.put(1, at: 0x74)
    for offset in [0x6c, 0x78, 0x7c, 0x80, 0x84, 0x88] {
        streamData.put(blockSize, at: offset)
    }
    streamData.put(blockSize + 8, at: 0x24)
    streamData.put(blockSize + 8, at: 0x104)
    try streamData.write(to: loop)
    try wiiBNSSample().write(to: banner)
    let engine = AVAudioEngine()
    let player = AudioPlayback(engine: engine)
    try await player.start(file: loop) { _ in }

    let stream = AsyncStream.makeStream(of: AudioPlayback.Event.self)
    try await player.start(file: banner, durationLimit: .whenNotLooping(20)) { event in
        stream.continuation.yield(event)
        stream.continuation.finish()
    }
    guard case let .ended(elapsed) = await firstPlaybackEvent(in: stream.stream) else {
        await player.stop()
        Issue.record("Expected the finite BNS to finish after switching the graph sample rate")
        return
    }
    #expect(elapsed == 14.0 / 44_100)

    let loopEvents = AsyncStream.makeStream(of: AudioPlayback.Event.self)
    try await player.start(file: loop, durationLimit: .whenNotLooping(0.05)) { event in
        loopEvents.continuation.yield(event)
        loopEvents.continuation.finish()
    }
    await player.setLoopEnabled(false)
    guard case let .ended(loopElapsed) = await firstPlaybackEvent(in: loopEvents.stream) else {
        await player.stop()
        Issue.record("Expected the current loop to finish at the already queued buffer boundary")
        return
    }
    #expect(loopElapsed >= Double(4 * blockSize) / 32_000)

    let timedEvents = AsyncStream.makeStream(of: AudioPlayback.Event.self)
    let limit = 2_500.0 / 32_000
    try await player.start(file: loop, durationLimit: .fixed(limit)) { event in
        timedEvents.continuation.yield(event)
        timedEvents.continuation.finish()
    }
    engine.stop()
    try await player.resume()
    guard case let .durationLimitReached(timedElapsed) = await firstPlaybackEvent(in: timedEvents.stream) else {
        await player.stop()
        Issue.record("Expected a fixed preview limit to stop a looping track")
        return
    }
    #expect(timedElapsed == limit)
    try await verifyPlaylistLoopAcrossFormats(player, in: root)
    try await verifyXAPlayback(player, in: root)
}

private func verifyPlaylistLoopAcrossFormats(_ player: AudioPlayback, in root: URL) async throws {
    for format in PlayableFormat.allCases {
        let file = root.appending(path: "timed.\(format.rawValue)")
        let data: Data
        switch format {
        case .spc, .nsf, .nsfe: data = try emulatedPlaybackFixture(for: format).data
        case .brstm: data = wiiBRSTMSample()
        case .bns:
            var banner = wiiBNSSample()
            banner[0x49] = 1 // Enable the BNS header loop at sample zero.
            data = banner
        case .ast: data = wiiASTSample()
        case .psf, .minipsf, .twoSF, .mini2sf, .fag, .xa: continue // Covered in format-specific tests.
        }
        try data.write(to: file)
        let events = AsyncStream.makeStream(of: AudioPlayback.Event.self)
        let limit = 0.05
        try await player.start(file: file, durationLimit: .whenNotLooping(limit)) { event in
            events.continuation.yield(event)
            events.continuation.finish()
        }
        let prematureEnd = await firstPlaybackEvent(in: events.stream, timeout: .milliseconds(400))
        #expect(prematureEnd == nil, "The \(format.rawValue) loop ended at the playlist cue limit")
        #expect(await player.elapsed() > limit)
        await player.stop()
    }
}

func firstPlaybackEvent(
    in stream: AsyncStream<AudioPlayback.Event>, timeout: Duration = .seconds(5)
) async -> AudioPlayback.Event? {
    await withTaskGroup(of: AudioPlayback.Event?.self) { group in
        group.addTask {
            var iterator = stream.makeAsyncIterator()
            return await iterator.next()
        }
        group.addTask {
            try? await Task.sleep(for: timeout)
            return nil
        }
        let first = await group.next() ?? nil
        group.cancelAll()
        return first
    }
}

@Test func wiiBRSTMReadsSignedPCM8() throws {
    var fixture = wiiBRSTMSample()
    fixture[0x60] = 0
    fixture[0x61] = 0
    fixture.put(2, at: 0x6c)
    fixture.put(1, at: 0x74)
    fixture.put(2, at: 0x78)
    fixture.put(2, at: 0x7c)
    fixture.put(2, at: 0x80)
    fixture.put(2, at: 0x84)
    fixture[0x108] = 0x7f
    fixture[0x109] = 0x80
    let decoder = try MediaDecoder.open(fixture, as: .brstm)
    #expect(try render(decoder, frames: 3) == [32_512, 32_512, -32_768, -32_768])
    #expect(decoder.ended)
}

@Test func wiiLoopCanBeDisabledAfterRepetitionWithoutChangingTheRemainingPCM() throws {
    let decoder = try MediaDecoder.open(wiiBRSTMSample(), as: .brstm)
    #expect(try render(decoder, frames: 31).count == 62)
    decoder.loopEnabled = false
    let tail = Array(9...28).flatMap { [Int16($0), Int16($0)] }
    #expect(try render(decoder, frames: 40) == tail)
    #expect(decoder.ended)
}

@Test func wiiLoopOffPlaysOnePassAndStillAllowsFilesWithNoLoopToFinish() throws {
    let loop = try MediaDecoder.open(wiiBRSTMSample(), as: .brstm)
    loop.loopEnabled = false
    #expect(try render(loop, frames: 42) == Array(1...28).flatMap { [Int16($0), Int16($0)] })
    #expect(loop.ended)

    let banner = try MediaDecoder.open(wiiBNSSample(), as: .bns)
    #expect(banner.loopEnabled)
    #expect(try render(banner, frames: 42).count == 28)
    #expect(banner.ended)
}
