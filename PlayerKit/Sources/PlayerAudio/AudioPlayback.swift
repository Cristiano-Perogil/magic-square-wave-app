import AVFoundation
import Foundation
import MediaDecoder

public actor AudioPlayback {
    public enum Event: Sendable {
        case ended(TimeInterval)
        case durationLimitReached(TimeInterval)
        case failed(String)
    }

    public enum DurationLimit: Sendable {
        case fixed(TimeInterval)
        case whenNotLooping(TimeInterval)

        fileprivate var seconds: TimeInterval {
            switch self {
            case let .fixed(seconds), let .whenNotLooping(seconds): seconds
            }
        }

        fileprivate var yieldsToLoop: Bool {
            if case .whenNotLooping = self { return true }
            return false
        }
    }

    private static let frames = AVAudioFrameCount(2_048)
    private static let bufferCount = 4
    private lazy var engine = AVAudioEngine()
    private lazy var player = AVAudioPlayerNode()
    private var buffers: [AVAudioPCMBuffer] = []
    private var samples = [Int16](repeating: 0, count: Int(frames) * 2)
    private var decoder: (any StereoDecoder)?
    private var headroomHistory = PlaybackHeadroomHistory()
    private var sampleRate: Int?
    private var scheduledFrames = 0
    private var scheduledEnd = false
    private var frameLimit: (count: Int, yieldsToLoop: Bool)?
    private var event: (@Sendable (Event) -> Void)?
    private var generation = 0

    public init() {}

    public func start(
        file: URL, trackIndex: Int = 0, loopEnabled: Bool = true, durationLimit: DurationLimit? = nil,
        albumID: String? = nil,
        event: @escaping @Sendable (Event) -> Void
    ) throws {
        stop()
        do {
            let decoder = try MediaDecoder.open(file, trackIndex: trackIndex)
            if let adjustable = decoder as? any PeakAdjustedDecoder, adjustable.playbackHeadroom != nil {
                adjustable.playbackHeadroom = headroomHistory.headroom(
                    albumID: albumID, file: file, trackIndex: trackIndex
                )
            }
            decoder.loopEnabled = loopEnabled
            self.decoder = decoder
            if let durationLimit, (0...86_400).contains(durationLimit.seconds) {
                let count = max(1, Int(durationLimit.seconds * Double(decoder.outputSampleRate)))
                frameLimit = (count, durationLimit.yieldsToLoop)
                preserveActiveLoop()
            }
            self.event = event
            try prepareIfNeeded(at: decoder.outputSampleRate)
            for index in buffers.indices {
                guard !scheduledEnd else { break }
                try schedule(index, generation: generation)
            }
            try resume()
        } catch {
            stop()
            throw error
        }
    }

    public func setLoopEnabled(_ enabled: Bool) {
        // Let a final buffer already queued for playback drain.
        guard !scheduledEnd else { return }
        decoder?.loopEnabled = enabled
        preserveActiveLoop()
    }

    private func preserveActiveLoop() {
        if decoder?.willLoop == true, frameLimit?.yieldsToLoop == true {
            // Once looping, keep this occurrence free of its cue limit even if the loop is later switched off.
            frameLimit = nil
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
        scheduledFrames = 0
        scheduledEnd = false
        frameLimit = nil
    }

    private func prepareIfNeeded(at rate: Int) throws {
        guard rate != sampleRate else { return }
        guard let format = AVAudioFormat(
            standardFormatWithSampleRate: Double(rate),
            channels: 2
        ) else { throw MediaDecodeError.decodeFailed }
        let pool = (0..<Self.bufferCount).compactMap { _ in
            AVAudioPCMBuffer(pcmFormat: format, frameCapacity: Self.frames)
        }
        guard pool.count == Self.bufferCount else { throw MediaDecodeError.decodeFailed }
        if sampleRate == nil {
            engine.attach(player)
        } else {
            engine.stop()
            engine.disconnectNodeOutput(player)
        }
        engine.connect(player, to: engine.mainMixerNode, format: format)
        engine.prepare()
        buffers = pool
        sampleRate = rate
    }

    private func schedule(_ index: Int, generation: Int) throws {
        guard let decoder, !scheduledEnd else { return }
        let buffer = buffers[index]
        guard let planes = buffer.floatChannelData else { throw MediaDecodeError.decodeFailed }
        let limit = frameLimit?.count
        let capacity = limit.map { min(Int(Self.frames), $0 - scheduledFrames) } ?? Int(Self.frames)
        let frames = try samples.withUnsafeMutableBufferPointer { samples in
            try decoder.renderFrames(into: UnsafeMutableBufferPointer(rebasing: samples.prefix(capacity * 2)))
        }
        if frames == 0 {
            guard decoder.ended, scheduledFrames > 0 else { throw MediaDecodeError.decodeFailed }
            // An in-flight loop change can land exactly at the end of the audio already queued.
            // Drain that audio before publishing the end instead of stopping the node immediately.
            planes[0][0] = 0
            planes[1][0] = 0
        } else {
            let scale = Float(1.0 / 32_768.0)
            for frame in 0..<frames {
                planes[0][frame] = Float(samples[2 * frame]) * scale
                planes[1][frame] = Float(samples[2 * frame + 1]) * scale
            }
        }
        buffer.frameLength = AVAudioFrameCount(max(1, frames))
        scheduledFrames += frames
        let ended = decoder.ended || scheduledFrames == limit
        scheduledEnd = ended
        player.scheduleBuffer(buffer, completionCallbackType: ended ? .dataPlayedBack : .dataConsumed) { [weak self] _ in
            Task { await self?.bufferFinished(index, generation: generation, ended: ended) }
        }
    }

    private func bufferFinished(_ index: Int, generation: Int, ended: Bool) {
        guard generation == self.generation, let event else { return }
        if ended {
            let time = Double(scheduledFrames) / Double(decoder?.outputSampleRate ?? 1)
            let completion: Event = scheduledFrames == frameLimit?.count ? .durationLimitReached(time) : .ended(time)
            stop()
            event(completion)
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
