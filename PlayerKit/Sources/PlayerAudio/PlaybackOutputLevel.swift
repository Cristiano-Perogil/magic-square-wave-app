import Foundation
import MediaDecoder
import PlayerDomain

/// Per occurrence, after decoding and before the AVAudioEngine mixer.
struct PlaybackOutputLevel {
    private let boost: Double
    private let decoderHeadroom: PlaybackPeakHeadroom?
    private var lastGain: Double
    private var gainLimits: [Double] = []

    init(format: PlayableFormat?, decoderHeadroom: PlaybackPeakHeadroom? = nil) {
        self.decoderHeadroom = decoderHeadroom
        switch format?.console {
        case .nintendoDS: boost = pow(10, 3.0 / 20)
        case .playstation: boost = pow(10, 2.0 / 20)
        default: boost = 1
        }
        lastGain = decoderHeadroom.map { $0.attenuation < 1 } == true ? 1 : boost
    }

    func lookaheadFrames(at sampleRate: Int) -> Int {
        lastGain > 1 ? attackFrames(at: sampleRate) : 0
    }

    mutating func write(
        _ samples: UnsafeBufferPointer<Int16>, frames: Int, sampleRate: Int,
        left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>
    ) {
        if lastGain > 1 {
            prepareGainLimits(samples, frames: frames, sampleRate: sampleRate)
        }

        let protected = decoderHeadroom.map { $0.attenuation < 1 } ?? false
        let step = gainStep(at: sampleRate)
        let ceilingReached = lastGain == 1
        for frame in 0..<frames {
            if !ceilingReached {
                if protected { lastGain = max(1, lastGain - step) }
                lastGain = min(lastGain, gainLimits[frame])
            }
            let scale = Float(lastGain) / 32_768
            left[frame] = Float(samples[2 * frame]) * scale
            right[frame] = Float(samples[2 * frame + 1]) * scale
        }
    }

    private func attackFrames(at sampleRate: Int) -> Int {
        max(1, sampleRate / 200)
    }

    private func gainStep(at sampleRate: Int) -> Double {
        (boost - 1) / Double(attackFrames(at: sampleRate))
    }

    private mutating func prepareGainLimits(_ samples: UnsafeBufferPointer<Int16>, frames: Int, sampleRate: Int) {
        if gainLimits.count < frames { gainLimits = Array(repeating: 1, count: frames) }
        let peakCeiling = Double(PlaybackPeakHeadroom.sampleCeiling)
        let step = gainStep(at: sampleRate)
        var limit = boost
        // Propagate each peak backwards into the available attack window, including across buffer boundaries.
        for frame in (0..<(samples.count / 2)).reversed() {
            let peak = Double(max(abs(Int(samples[2 * frame])), abs(Int(samples[2 * frame + 1]))))
            limit = min(limit + step, peak > 0 ? max(1, peakCeiling / peak) : boost)
            if frame < frames { gainLimits[frame] = limit }
        }
    }
}
