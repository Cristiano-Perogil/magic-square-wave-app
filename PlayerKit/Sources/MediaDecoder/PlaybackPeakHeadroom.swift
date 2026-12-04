import Foundation

/// Decoder capability. Playback may reuse its peak history across tracks in an album.
package protocol PeakAdjustedDecoder: StereoDecoder {
    var playbackHeadroom: PlaybackPeakHeadroom? { get set }
}

/// Owned by one playback actor, or by an isolated decoder when no album context is supplied.
package final class PlaybackPeakHeadroom {
    package static let sampleCeiling = Int(Double(Int16.max) * pow(10, -1.0 / 20))
    package private(set) var attenuation = 1.0

    package init() {}

    package struct GainRamp {
        let initialGain: Double
        let finalGain: Double
        let start: Int
        let end: Int

        package func gain(at frame: Int) -> Double {
            if frame >= end { return finalGain }
            if frame <= start { return initialGain }
            let progress = Double(frame - start) / Double(end - start)
            return initialGain + (finalGain - initialGain) * progress
        }
    }

    package func gain(
        for samples: UnsafeMutableBufferPointer<Int16>, frames: Int, nominal: Double, sampleRate: Int
    ) -> GainRamp {
        let initial = nominal * attenuation
        guard initial > 0 else { return GainRamp(initialGain: 0, finalGain: 0, start: 0, end: 0) }

        let ceiling = Double(Self.sampleCeiling)
        var peak = 0
        var firstOvershoot: Int?
        for frame in 0..<frames {
            let offset = frame * 2
            let magnitude = max(abs(Int(samples[offset])), abs(Int(samples[offset + 1])))
            peak = max(peak, magnitude)
            if firstOvershoot == nil, Double(magnitude) * initial > ceiling { firstOvershoot = frame }
        }
        guard let firstOvershoot else {
            return GainRamp(initialGain: initial, finalGain: initial, start: 0, end: 0)
        }

        // Learn only downward. A quiet block or track cannot undo an album's peak margin.
        attenuation = ceiling / (Double(peak) * nominal)
        let attackFrames = max(1, sampleRate / 200)
        return GainRamp(
            initialGain: initial, finalGain: nominal * attenuation,
            start: max(0, firstOvershoot - attackFrames), end: firstOvershoot
        )
    }
}
