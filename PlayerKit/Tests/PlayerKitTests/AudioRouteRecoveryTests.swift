import AVFAudio
import Foundation
@testable import PlayerAudio
import Synchronization
import Testing

@Test func resumeRestoresScheduledAudioAfterTheEngineStops() async throws {
    let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".ast")
    defer { try? FileManager.default.removeItem(at: file) }
    try wiiASTSample().write(to: file)

    let engine = TestAudioEngine()
    let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 32_000, channels: 2))
    try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 512)
    let output = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 512))
    let audio = AudioPlayback { engine }
    let updates = Mutex<[AudioPlayback.TransportUpdate]>([])
    let recordUpdate: @Sendable (AudioPlayback.Event) -> Void = { event in
        if case let .transport(update) = event {
            updates.withLock { $0.append(update) }
        }
    }
    try await audio.start(file: file, event: recordUpdate)

    func renderAudio() throws {
        #expect(try engine.renderOffline(512, to: output) == .success)
        let samples = try #require(output.floatChannelData?[0])
        #expect(UnsafeBufferPointer(start: samples, count: Int(output.frameLength)).contains { $0 != 0 })
    }

    try renderAudio()
    engine.stop()
    try await audio.resume()
    try renderAudio()
    let position = await audio.elapsed()
    try await audio.resume()
    #expect(await audio.elapsed() == position)
    try renderAudio()
    #expect(await audio.elapsed() > position)

    let pause = try #require(await audio.pause())
    #expect(!pause.isPlaying)
    #expect(!engine.isRunning)
    #expect(await audio.elapsed() == pause.elapsed)
    try await audio.resume()
    #expect(engine.isRunning)
    try renderAudio()
    #expect(await audio.elapsed() > pause.elapsed)

    let beforeReset = await audio.elapsed()
    engine.reset()
    let afterReset = await audio.elapsed()
    // AVAudioEngine can expose the next render boundary after resetting its manual clock.
    let renderInterval = Double(output.frameCapacity) / format.sampleRate
    #expect((beforeReset...(beforeReset + renderInterval)).contains(afterReset))

    let pausesBeforeSwitch = engine.pauses.withLock { $0 }
    try await audio.start(file: file, event: recordUpdate)
    #expect(engine.isRunning)
    #expect(engine.pauses.withLock { $0 } == pausesBeforeSwitch)
    try renderAudio()

    engine.stop()
    await audio.handleSystemChange(.configuration)
    #expect(updates.withLock { $0.map(\.isPlaying) } == [false])
    #expect(!engine.isRunning)
    await audio.handleSystemChange(.configuration)
    #expect(updates.withLock { $0.map(\.isPlaying) } == [false])
    await audio.handleSystemChange(.outputConnected, externalOutput: true)
    #expect(updates.withLock { $0.map(\.isPlaying) } == [false, true])
    try renderAudio()

    await audio.handleSystemChange(.interruptionBegan)
    await audio.handleSystemChange(.configuration, externalOutput: true)
    #expect(updates.withLock { $0.map(\.isPlaying) } == [false, true, false])
    await audio.handleSystemChange(.interruptionEnded(shouldResume: true))
    #expect(updates.withLock { $0.map(\.isPlaying) } == [false, true, false, true])
    try renderAudio()

    await audio.handleSystemChange(.interruptionBegan)
    let userPause = try #require(await audio.pause())
    await audio.handleSystemChange(.interruptionEnded(shouldResume: true))
    var published = updates.withLock { $0 }
    #expect(published.map(\.isPlaying) == [false, true, false, true, false])
    #expect(try #require(published.last).revision < userPause.revision)

    let play = try #require(await audio.resume())
    await audio.handleSystemChange(.outputRemoved)
    published = updates.withLock { $0 }
    let suspension = try #require(published.last)
    #expect(!suspension.isPlaying)
    #expect(suspension.revision > play.revision)
    await audio.handleSystemChange(.outputConnected, externalOutput: true)
    #expect(updates.withLock { $0.count } == published.count)

    try await audio.resume()
    await audio.handleSystemChange(.interruptionBegan)
    await audio.handleSystemChange(.interruptionEnded(shouldResume: false))
    #expect(updates.withLock { $0.map(\.isPlaying) } == [false, true, false, true, false, false, false])
    try await audio.resume()
    engine.stop()
    await audio.handleSystemChange(.configuration)
    let pendingRoutePause = try #require(updates.withLock { $0.last })
    let explicitPause = try #require(await audio.pause())
    #expect(!pendingRoutePause.isPlaying)
    #expect(explicitPause.revision > pendingRoutePause.revision)
    let countBeforeConnection = updates.withLock { $0.count }
    await audio.handleSystemChange(.outputConnected, externalOutput: true)
    #expect(updates.withLock { $0.count } == countBeforeConnection)
    #expect(!engine.isRunning)
    try await audio.resume()
    #expect(engine.isRunning)
    await audio.stop()
    #expect(!engine.isRunning)
}

// Tests configure and drive the engine between calls to the playback actor.
final class TestAudioEngine: AVAudioEngine, @unchecked Sendable {
    let pauses = Mutex(0)

    override func pause() {
        pauses.withLock { $0 += 1 }
        super.pause()
    }
}
