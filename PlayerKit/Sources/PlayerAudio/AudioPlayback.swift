import AVFoundation
import Foundation
import MediaDecoder
import PlayerDomain

public actor AudioPlayback {
    public enum Event: Sendable {
        case transport(TransportUpdate)
        case ended(TimeInterval)
        case durationLimitReached(TimeInterval)
        case failed(String)
    }

    public struct TransportUpdate: Sendable {
        public let revision: UInt64
        public let isPlaying: Bool
        public let elapsed: TimeInterval
    }

    enum SystemChange: Sendable {
        case configuration
        case outputConnected
        case outputRemoved
        case interruptionBegan
        case interruptionEnded(shouldResume: Bool)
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
    private let makeEngine: @Sendable () -> AVAudioEngine
    private lazy var engine = makeEngine()
    private lazy var player = AVAudioPlayerNode()
    private var buffers: [AVAudioPCMBuffer] = []
    private var samples = [Int16](repeating: 0, count: Int(frames) * 2)
    private var prefetchedFrames = 0
    private var decoder: (any StereoDecoder)?
    private var headroomHistory = PlaybackHeadroomHistory()
    private var outputLevel = PlaybackOutputLevel(format: nil)
    private var sampleRate: Int?
    private var scheduledFrames = 0
    private var scheduledEnd = false
    private var frameLimit: (count: Int, yieldsToLoop: Bool)?
    private var event: (@Sendable (Event) -> Void)?
    private var generation = 0

    private var pendingBuffers: [Int] = []
    private var timelineOffset = 0
    private var lastKnownElapsed: TimeInterval = 0
    private var hasStartedNode = false
    private var needsRescheduling = false
    private var pausedEnginePosition: TimeInterval?
    private var wantsPlayback = false
    private var resumeAfterInterruption: Bool?
    private var transportRevision: UInt64 = 0
    #if os(iOS)
    private var observation: AudioRouteObservation?
    private var sessionID = UUID()
    #endif

    public init() {
        makeEngine = { AVAudioEngine() }
    }

    init(makeEngine: @escaping @Sendable () -> AVAudioEngine) {
        self.makeEngine = makeEngine
    }

    public func start(
        file: URL, trackIndex: Int = 0, loopEnabled: Bool = true, durationLimit: DurationLimit? = nil,
        albumID: String? = nil,
        event: @escaping @Sendable (Event) -> Void
    ) throws {
        clearTrack()
        do {
            let decoder = try MediaDecoder.open(file, trackIndex: trackIndex)
            if let adjustable = decoder as? any PeakAdjustedDecoder, adjustable.playbackHeadroom != nil {
                adjustable.playbackHeadroom = headroomHistory.headroom(
                    albumID: albumID, file: file, trackIndex: trackIndex
                )
            }
            outputLevel = PlaybackOutputLevel(
                format: PlayableFormat(rawValue: file.pathExtension.lowercased()),
                decoderHeadroom: (decoder as? any PeakAdjustedDecoder)?.playbackHeadroom
            )
            decoder.loopEnabled = loopEnabled
            self.decoder = decoder
            if let durationLimit, (0...86_400).contains(durationLimit.seconds) {
                let count = max(1, Int(durationLimit.seconds * Double(decoder.outputSampleRate)))
                frameLimit = (count, durationLimit.yieldsToLoop)
                preserveActiveLoop()
            }
            self.event = event
            #if os(iOS)
            try activateSession()
            let id = sessionID
            observation = AudioRouteObservation(engine: engine) { [weak self] change in
                await self?.receiveSystemChange(change, sessionID: id)
            }
            #endif
            try prepareIfNeeded(at: decoder.outputSampleRate)
            for index in buffers.indices {
                guard !scheduledEnd else { break }
                try schedule(index, generation: generation)
            }
            try startNode()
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

    @discardableResult
    public func pause() -> TransportUpdate? {
        guard decoder != nil else { return nil }
        if resumeAfterInterruption != nil { resumeAfterInterruption = false }
        wantsPlayback = false
        return suspendNode()
    }

    @discardableResult
    public func resume() throws -> TransportUpdate? {
        guard decoder != nil else { return nil }
        if wantsPlayback, !needsRescheduling, engine.isRunning, player.isPlaying { return nil }
        #if os(iOS)
        try activateSession()
        #endif
        try startNode()
        resumeAfterInterruption = nil
        return makeTransportUpdate(isPlaying: true, elapsed: elapsed())
    }

    private func suspendNode() -> TransportUpdate {
        let position = elapsed()
        if hasStartedNode, !engine.isRunning, pausedEnginePosition == nil {
            needsRescheduling = true
        }
        player.pause()
        if engine.isRunning {
            // Pausing the node alone leaves the hardware rendering silence.
            pausedEnginePosition = position
            engine.pause()
        }
        return makeTransportUpdate(isPlaying: false, elapsed: position)
    }

    private func makeTransportUpdate(isPlaying: Bool, elapsed: TimeInterval) -> TransportUpdate {
        transportRevision += 1
        return TransportUpdate(revision: transportRevision, isPlaying: isPlaying, elapsed: elapsed)
    }

    #if os(iOS)
    private func activateSession() throws {
        let session = AVAudioSession.sharedInstance()
        if session.category != .playback { try session.setCategory(.playback) }
        try session.setActive(true)
    }

    private func receiveSystemChange(_ change: SystemChange, sessionID id: UUID) {
        guard id == sessionID else { return }
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        let externalOutput = !outputs.isEmpty && outputs.allSatisfy {
            $0.portType != .builtInSpeaker && $0.portType != .builtInReceiver
        }
        handleSystemChange(change, externalOutput: externalOutput)
    }
    #endif

    func handleSystemChange(_ change: SystemChange, externalOutput: Bool = false) {
        guard decoder != nil else { return }
        switch change {
        case .outputRemoved:
            if let update = pause() { event?(.transport(update)) }
        case .interruptionBegan:
            guard resumeAfterInterruption == nil else { return }
            resumeAfterInterruption = wantsPlayback
            guard wantsPlayback else { return }
            wantsPlayback = false
            event?(.transport(suspendNode()))
        case let .interruptionEnded(shouldResume):
            let shouldContinue = resumeAfterInterruption == true && shouldResume
            resumeAfterInterruption = nil
            if shouldContinue { recoverPlayback() }
        case .outputConnected, .configuration:
            if case .configuration = change, pausedEnginePosition != nil {
                needsRescheduling = true
            }
            guard wantsPlayback, resumeAfterInterruption == nil,
                  needsRescheduling || !engine.isRunning || !player.isPlaying else { return }
            if externalOutput {
                recoverPlayback()
            } else if !needsRescheduling {
                let update = suspendNode()
                needsRescheduling = true
                event?(.transport(update))
            }
        }
    }

    private func recoverPlayback() {
        do {
            if let update = try resume() { event?(.transport(update)) }
        } catch {
            // A subsequent route notification may arrive after the new output is ready.
            event?(.transport(suspendNode()))
        }
    }

    private func startNode() throws {
        let graphStoppedUnexpectedly = pausedEnginePosition == nil && (!engine.isRunning || (wantsPlayback && !player.isPlaying))
        if hasStartedNode, needsRescheduling || graphStoppedUnexpectedly {
            // Hardware renegotiation can flush the node, including its final buffer.
            // Replay only the pending PCM, keeping the decoder and duration budget intact.
            generation += 1
            player.stop()
            timelineOffset = pendingStartFrame
            lastKnownElapsed = Double(timelineOffset) / Double(sampleRate ?? 1)
            for index in pendingBuffers {
                enqueue(index, generation: generation, ended: scheduledEnd && index == pendingBuffers.last)
            }
        }
        if !engine.isRunning { try engine.start() }
        player.play()
        needsRescheduling = false
        pausedEnginePosition = nil
        wantsPlayback = true
        hasStartedNode = true
    }

    private var pendingStartFrame: Int {
        max(0, scheduledFrames - pendingBuffers.reduce(0) { $0 + Int(buffers[$1].frameLength) })
    }

    public func elapsed() -> TimeInterval {
        if let pausedEnginePosition { return pausedEnginePosition }
        if hasStartedNode, !engine.isRunning { return Double(pendingStartFrame) / Double(sampleRate ?? 1) }
        let offset = Double(timelineOffset) / Double(sampleRate ?? 1)
        guard let rendered = player.lastRenderTime,
              rendered.isSampleTimeValid || rendered.isHostTimeValid,
              let time = player.playerTime(forNodeTime: rendered),
              time.isSampleTimeValid, time.sampleRate > 0 else { return lastKnownElapsed }
        let position = offset + max(0, Double(time.sampleTime) / time.sampleRate)
        lastKnownElapsed = max(lastKnownElapsed, position)
        return lastKnownElapsed
    }

    public func stop() {
        clearTrack()
        if sampleRate != nil, engine.isRunning { engine.pause() }
    }

    private func clearTrack() {
        generation += 1
        wantsPlayback = false
        resumeAfterInterruption = nil
        hasStartedNode = false
        needsRescheduling = false
        pausedEnginePosition = nil
        timelineOffset = 0
        lastKnownElapsed = 0
        pendingBuffers.removeAll(keepingCapacity: true)
        #if os(iOS)
        observation = nil
        sessionID = UUID()
        #endif
        player.stop()
        decoder = nil
        outputLevel = PlaybackOutputLevel(format: nil)
        prefetchedFrames = 0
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
        let lookahead = outputLevel.lookaheadFrames(at: decoder.outputSampleRate)
        let requested = limit.map { min(capacity + lookahead, $0 - scheduledFrames) } ?? (capacity + lookahead)
        if requested * 2 > samples.count {
            samples.append(contentsOf: repeatElement(0, count: requested * 2 - samples.count))
        }
        var available = prefetchedFrames
        if available < requested, !decoder.ended {
            available += try samples.withUnsafeMutableBufferPointer {
                try decoder.renderFrames(into: UnsafeMutableBufferPointer(rebasing: $0[(prefetchedFrames * 2)..<(requested * 2)]))
            }
        }
        let frames = min(available, capacity)
        if frames == 0 {
            guard decoder.ended, scheduledFrames > 0 else { throw MediaDecodeError.decodeFailed }
            // An in-flight loop change can land exactly at the end of the audio already queued.
            // Drain that audio before publishing the end instead of stopping the node immediately.
            planes[0][0] = 0
            planes[1][0] = 0
        } else {
            samples.withUnsafeBufferPointer {
                outputLevel.write(UnsafeBufferPointer(rebasing: $0.prefix(available * 2)),
                                  frames: frames, sampleRate: decoder.outputSampleRate,
                                  left: planes[0], right: planes[1])
            }
        }
        prefetchedFrames = available - frames
        for sample in 0..<(prefetchedFrames * 2) {
            samples[sample] = samples[frames * 2 + sample]
        }
        buffer.frameLength = AVAudioFrameCount(max(1, frames))
        scheduledFrames += frames
        let ended = (decoder.ended && prefetchedFrames == 0) || scheduledFrames == limit
        scheduledEnd = ended
        pendingBuffers.append(index)
        enqueue(index, generation: generation, ended: ended)
    }

    private func enqueue(_ index: Int, generation: Int, ended: Bool) {
        player.scheduleBuffer(buffers[index], completionCallbackType: ended ? .dataPlayedBack : .dataConsumed) { [weak self] _ in
            Task { await self?.bufferFinished(index, generation: generation, ended: ended) }
        }
    }

    private func bufferFinished(_ index: Int, generation: Int, ended: Bool) {
        guard generation == self.generation, !needsRescheduling,
              engine.isRunning || pausedEnginePosition != nil, let event else { return }
        pendingBuffers.removeAll { $0 == index }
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
