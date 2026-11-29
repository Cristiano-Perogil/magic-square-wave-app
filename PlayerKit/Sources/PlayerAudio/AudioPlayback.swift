import AVFoundation
import Foundation
import SPCDecoder

public actor AudioPlayback {
    public enum Event: Sendable {
        case ended(TimeInterval)
        case failed(String)
    }

    private static let frames = AVAudioFrameCount(2_048)
    private static let bufferCount = 4
    private lazy var engine = AVAudioEngine()
    private lazy var player = AVAudioPlayerNode()
    private var buffers: [AVAudioPCMBuffer] = []
    private var samples = [Int16](repeating: 0, count: Int(frames) * 2)
    private var decoder: SPCDecoder?
    private var event: (@Sendable (Event) -> Void)?
    private var generation = 0

    public init() {}

    public func start(file: URL, trackIndex: Int = 0, event: @escaping @Sendable (Event) -> Void) throws {
        stop()
        do {
            decoder = try SPCDecoder(data: Data(contentsOf: file), trackIndex: trackIndex)
            self.event = event
            try prepareIfNeeded()
            for index in buffers.indices {
                guard decoder?.ended == false else { break }
                try schedule(index, generation: generation)
            }
            try resume()
        } catch {
            stop()
            throw error
        }
    }

    public func pause() -> TimeInterval {
        let time = elapsed()
        player.pause()
        return time
    }

    public func resume() throws {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback)
        try session.setActive(true)
        #endif
        if !engine.isRunning { try engine.start() }
        player.play()
    }

    public func elapsed() -> TimeInterval {
        guard let rendered = player.lastRenderTime,
              let time = player.playerTime(forNodeTime: rendered),
              time.sampleRate > 0 else { return 0 }
        return max(0, Double(time.sampleTime) / time.sampleRate)
    }

    public func stop() {
        generation += 1
        player.stop()
        decoder = nil
        event = nil
    }

    private func prepareIfNeeded() throws {
        guard buffers.isEmpty else { return }
        guard let format = AVAudioFormat(
            standardFormatWithSampleRate: Double(SPCDecoder.sampleRate),
            channels: 2
        ) else { throw SPCError.decodeFailed }
        let pool = (0..<Self.bufferCount).compactMap { _ in
            AVAudioPCMBuffer(pcmFormat: format, frameCapacity: Self.frames)
        }
        guard pool.count == Self.bufferCount else { throw SPCError.decodeFailed }
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        engine.prepare()
        buffers = pool
    }

    private func schedule(_ index: Int, generation: Int) throws {
        guard let decoder, !decoder.ended else { return }
        let buffer = buffers[index]
        guard let planes = buffer.floatChannelData else { throw SPCError.decodeFailed }
        try samples.withUnsafeMutableBufferPointer { try decoder.render(into: $0) }
        let scale = Float(1.0 / 32_768.0)
        for frame in 0..<Int(Self.frames) {
            planes[0][frame] = Float(samples[2 * frame]) * scale
            planes[1][frame] = Float(samples[2 * frame + 1]) * scale
        }
        buffer.frameLength = Self.frames
        let ended = decoder.ended
        player.scheduleBuffer(buffer, completionCallbackType: ended ? .dataPlayedBack : .dataConsumed) { [weak self] _ in
            Task { await self?.bufferFinished(index, generation: generation, ended: ended) }
        }
    }

    private func bufferFinished(_ index: Int, generation: Int, ended: Bool) {
        guard generation == self.generation, let event else { return }
        if ended {
            let time = elapsed()
            stop()
            event(.ended(time))
            return
        }
        do {
            try schedule(index, generation: generation)
        } catch {
            stop()
            event(.failed(error.localizedDescription))
        }
    }
}
