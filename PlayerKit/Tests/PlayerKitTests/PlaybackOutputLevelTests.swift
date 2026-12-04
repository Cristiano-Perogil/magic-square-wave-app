import MediaDecoder
@testable import PlayerAudio
import PlayerDomain
import Testing

private func render(_ level: inout PlaybackOutputLevel, _ input: [Int16]) -> [Float] {
    var samples = input
    let frames = samples.count / 2
    var left = [Float](repeating: 0, count: frames)
    var right = left
    samples.withUnsafeMutableBufferPointer {
        level.write($0, frames: frames, sampleRate: 44_100, left: &left, right: &right)
    }
    return zip(left, right).flatMap { [$0, $1] }
}

@Test func outputGainPreservesStereoAndDynamicsAcrossFormats() {
    for format in PlayableFormat.allCases {
        var level = PlaybackOutputLevel(format: format)
        let scale: Float
        switch format.console {
        case .nintendoDS: scale = 1.412538
        case .playstation: scale = 1.258925
        default: scale = 1
        }
        let samples: [Int16] = [0, -1024, 4000, 8000]
        for (output, sample) in zip(render(&level, samples), samples) {
            #expect(abs(output - Float(sample) / 32768 * scale) < 0.000001)
        }
    }
}

@Test func loudTransientWithdrawsBoostAcrossBlocksWithoutPumpingOrClipping() {
    var level = PlaybackOutputLevel(format: .twoSF)
    let peak = Float(PlaybackPeakHeadroom.sampleCeiling) / 32768
    let first = render(&level, [2000, 1000, -26000, 13000])
    #expect(abs(first[2] + peak) < 0.000001)
    let quiet = render(&level, [2600, -1300])
    #expect(abs(quiet[0] * 10 + first[2]) < 0.000001)
    #expect(render(&level, [.min, .max]) == [-1, Float(Int16.max) / 32768])
    #expect(render(&level, [100, -100]) == [100.0 / 32768, -100.0 / 32768])
}

@Test func psfLearnedAlbumMarginTakesPriorityOverOutputBoost() {
    let headroom = PlaybackPeakHeadroom()
    var level = PlaybackOutputLevel(format: .psf, decoderHeadroom: headroom)
    let quiet: [Int16] = [1024, -1024]
    #expect(render(&level, quiet)[0] > 1.0 / 32)
    var peak: [Int16] = [.max, .min]
    _ = peak.withUnsafeMutableBufferPointer { headroom.gain(for: $0, frames: 1, nominal: 2, sampleRate: 44_100) }
    let transition = render(&level, Array(repeating: quiet, count: 256).flatMap { $0 })
    #expect(transition[0] > 1.0 / 32)
    #expect(transition.last == -1.0 / 32)
    var next = PlaybackOutputLevel(format: .minipsf, decoderHeadroom: headroom)
    #expect(render(&next, quiet) == [1.0 / 32, -1.0 / 32])
}
