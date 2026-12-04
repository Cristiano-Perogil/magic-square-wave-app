import Foundation
import MediaDecoder
import PlayerDomain

/// Per occurrence, after decoding and before the AVAudioEngine mixer.
struct PlaybackOutputLevel {
    private let boost: Double
    private let margin: PlaybackPeakHeadroom?
    private let decoderHeadroom: PlaybackPeakHeadroom?

    private var lastGain: Double

    init(format: PlayableFormat?, decoderHeadroom: PlaybackPeakHeadroom? = nil) {
        self.decoderHeadroom = decoderHeadroom
        switch format?.console {
        case .nintendoDS: boost = pow(10, 3.0 / 20)
        case .playstation: boost = pow(10, 2.0 / 20)
        default: boost = 1
        }
        lastGain = decoderHeadroom.map { $0.attenuation < 1 } == true ? 1 : boost
        margin = boost > 1 ? PlaybackPeakHeadroom() : nil
    }

    mutating func write(
        _ samples: UnsafeMutableBufferPointer<Int16>, frames: Int, sampleRate: Int,
        left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>
    ) {
        guard lastGain > 1, let margin else {
            for frame in 0..<frames {
                left[frame] = Float(samples[2 * frame]) / 32_768
                right[frame] = Float(samples[2 * frame + 1]) / 32_768
            }
            return
        }
        // The PSF decoder can already have spent the album's peak margin on a previous track.
        let protected = decoderHeadroom.map { $0.attenuation < 1 } ?? false
        let ramp = margin.gain(for: samples, frames: frames, nominal: boost, sampleRate: sampleRate)
        let initialGain = lastGain
        let attack = max(1, sampleRate / 200)
        for frame in 0..<frames {
            // Only withdraw our own boost. A loud original remains at its decoded level.
            var gain = max(1, ramp.gain(at: frame))
            if protected {
                let remaining = Double(max(0, attack - frame - 1)) / Double(attack)
                gain = min(gain, 1 + (initialGain - 1) * remaining)
            }
            lastGain = gain
            let scale = Float(gain) / 32_768
            left[frame] = Float(samples[2 * frame]) * scale
            right[frame] = Float(samples[2 * frame + 1]) * scale
        }
    }
}
