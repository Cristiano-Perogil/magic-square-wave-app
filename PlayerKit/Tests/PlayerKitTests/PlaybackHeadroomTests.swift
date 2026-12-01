import Foundation
@testable import MediaDecoder
@testable import PlayerAudio
import Testing

@Test func playbackHeadroomAttenuatesBothChannelsBeforeAnOvershoot() {
    let headroom = PlaybackPeakHeadroom()
    let nominal = 14.0
    var samples: [Int16] = [-1000, 1000, -1000, 1000, -3000, 2500, -2000, 5000]
    let ramp = samples.withUnsafeMutableBufferPointer {
        headroom.gain(for: $0, frames: 4, nominal: nominal, sampleRate: 44_100)
    }
    let ceiling = Double(PlaybackPeakHeadroom.sampleCeiling)
    let limitedGain = ceiling / 5000
    #expect(ramp.gain(at: 0) == nominal)
    #expect(ramp.gain(at: 1) < nominal)
    #expect(ramp.gain(at: 1) > limitedGain)
    #expect(abs(ramp.gain(at: 2) - limitedGain) < 0.000_001)
    #expect(ramp.gain(at: 3) == ramp.gain(at: 2))
    for (index, sample) in samples.enumerated() {
        #expect(abs(Int(Double(sample) * ramp.gain(at: index / 2))) <= Int(ceiling))
    }
}

@Test func playbackHeadroomProtectsOvershootOnFirstFrameAndKeepsMarginInQuietBlocks() {
    let headroom = PlaybackPeakHeadroom()
    var loud: [Int16] = [.min, 1000]
    let ramp = loud.withUnsafeMutableBufferPointer {
        headroom.gain(for: $0, frames: 1, nominal: 1, sampleRate: 44_100)
    }
    let limited = Double(PlaybackPeakHeadroom.sampleCeiling) / 32_768
    #expect(ramp.gain(at: 0) == limited)
    var quiet: [Int16] = [200, -3]
    let next = quiet.withUnsafeMutableBufferPointer {
        headroom.gain(for: $0, frames: 1, nominal: 0.5, sampleRate: 44_100)
    }
    #expect(next.gain(at: 0) == limited * 0.5)
}

@Test func playbackHeadroomHistoryUsesSourceAlbumOrTrackScope() {
    let first = URL(fileURLWithPath: "/music/01.psf")
    let second = URL(fileURLWithPath: "/music/02.psf")
    var history = PlaybackHeadroomHistory()
    let album = history.headroom(albumID: "album-1", file: first, trackIndex: 0)
    let anotherTrack = history.headroom(albumID: "album-1", file: second, trackIndex: 1)
    let unrelatedAlbum = history.headroom(albumID: "album-2", file: first, trackIndex: 0)
    let track = history.headroom(albumID: nil, file: first, trackIndex: 0)
    let reopened = history.headroom(albumID: nil, file: first, trackIndex: 0)
    let anotherIndex = history.headroom(albumID: nil, file: first, trackIndex: 1)

    #expect(album === anotherTrack)
    #expect(album !== unrelatedAlbum)
    #expect(album !== track)
    #expect(track === reopened)
    #expect(track !== anotherIndex)
}
