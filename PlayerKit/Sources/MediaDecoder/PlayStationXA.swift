import Foundation

/// PlayStation CD-XA, with raw Mode 2 Form 2 sectors or a RIFF/CDXA header.
final class PlayStationXA: StereoDecoder {
    static let maximumFileSize = 32 << 20
    private static let sectorSize = 2_352
    private static let groupSize = 128
    private static let groupsPerSector = 18
    private static let samplesPerUnit = 28
    private static let unitsPerGroup = 8
    private static let maxStreams = 128
    private static let sync: [UInt8] = [0] + Array(repeating: 0xff, count: 10) + [0]
    private static let filters = [(0, 0), (60, 0), (115, -52), (98, -55)]

    private struct StreamKey: Hashable {
        let fileNumber: UInt8
        let channel: UInt8
    }

    private struct Stream {
        let coding: UInt8
        var sectors: [Int] = []

        var channels: Int { coding & 1 == 0 ? 1 : 2 }
        var sampleRate: Int { coding & 4 == 0 ? 37_800 : 18_900 }
    }

    private let data: Data
    private let stream: Stream
    private let framesPerGroup: Int
    private let frameCount: Int
    private var position = 0
    private var cachedGroup = -1
    private var pcm: [Int16]
    private var previous = [0, 0]
    private var older = [0, 0]

    var outputSampleRate: Int { stream.sampleRate }
    let title: String? = nil
    let game: String? = nil
    let trackCount: Int
    var loopEnabled = true
    // CD-XA carries audio coding and sector boundaries. Replay is directed by the game.
    var willLoop: Bool { false }
    var ended: Bool { position == frameCount }

    init(data: Data, trackIndex: Int) throws {
        let streams = try data.withUnsafeBytes(Self.readStreams)
        guard streams.indices.contains(trackIndex) else { throw MediaDecodeError.invalidFile }
        let stream = streams[trackIndex]
        let framesPerGroup = Self.samplesPerUnit * Self.unitsPerGroup / stream.channels
        self.data = data
        self.stream = stream
        self.framesPerGroup = framesPerGroup
        self.frameCount = framesPerGroup * Self.groupsPerSector * stream.sectors.count
        self.pcm = [Int16](repeating: 0, count: framesPerGroup * 2)
        self.trackCount = streams.count
    }

    private static func readStreams(_ bytes: UnsafeRawBufferPointer) throws -> [Stream] {
        let start: Int
        if bytes.prefix(4).elementsEqual("RIFF".utf8) {
            guard bytes.count >= 44,
                  bytes[8..<16].elementsEqual("CDXAfmt ".utf8),
                  bytes.loadUnaligned(fromByteOffset: 16, as: UInt32.self).littleEndian == 16,
                  bytes[36..<40].elementsEqual("data".utf8) else { throw MediaDecodeError.invalidFile }
            // Some CD-XA rips retain the original size after their sectors have been deinterleaved.
            start = 44
        } else {
            start = 0
        }
        let sectorBytes = bytes.count - start
        guard sectorBytes > 0, sectorBytes.isMultiple(of: sectorSize) else { throw MediaDecodeError.invalidFile }

        var streams: [Stream] = []
        var activeStreams: [StreamKey: Int] = [:]
        for offset in stride(from: start, to: bytes.count, by: sectorSize) {
            guard bytes[offset..<(offset + sync.count)].elementsEqual(sync), bytes[offset + 15] == 2 else {
                throw MediaDecodeError.invalidFile
            }
            // Use the first subheader. Some extraction tools change its duplicate.
            let fileNumber = bytes[offset + 16]
            let channel = bytes[offset + 17]
            let submode = bytes[offset + 18]
            guard submode & 0x2e == 0x24, channel != 0xff else { continue }
            let coding = bytes[offset + 19]
            guard coding & 0xfa == 0 else { throw MediaDecodeError.invalidFile }

            let key = StreamKey(fileNumber: fileNumber, channel: channel)
            let index: Int
            if let current = activeStreams[key], streams[current].coding == coding {
                index = current
            } else {
                guard streams.count < maxStreams else { throw MediaDecodeError.invalidFile }
                index = streams.count
                streams.append(Stream(coding: coding))
                activeStreams[key] = index
            }
            streams[index].sectors.append(offset)
            if submode & 0x80 != 0 { activeStreams.removeValue(forKey: key) }
        }
        return streams
    }

    func renderFrames(into samples: UnsafeMutableBufferPointer<Int16>) throws -> Int {
        guard samples.count.isMultiple(of: 2) else { throw MediaDecodeError.decodeFailed }
        let count = min(samples.count / 2, frameCount - position)
        var written = 0
        data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            while written < count {
                let group = position / framesPerGroup
                if group != cachedGroup {
                    let offset = stream.sectors[group / Self.groupsPerSector] + 24
                        + (group % Self.groupsPerSector) * Self.groupSize
                    decodeGroup(bytes, at: offset)
                    cachedGroup = group
                }
                let start = position % framesPerGroup
                let frames = min(framesPerGroup - start, count - written)
                for index in 0..<(frames * 2) {
                    samples[written * 2 + index] = pcm[start * 2 + index]
                }
                position += frames
                written += frames
            }
        }
        return count
    }

    private func decodeGroup(_ bytes: UnsafeRawBufferPointer, at offset: Int) {
        let channels = stream.channels
        for unit in 0..<Self.unitsPerGroup {
            let channel = unit % channels
            let parameter = bytes[offset + 4 + unit]
            let filter = Self.filters[Int((parameter >> 4) & 3)]
            let range = Int(parameter & 15)
            let shift = range <= 12 ? range : 9
            let shiftNibble = (unit % 2) * 4
            let firstFrame = (unit / channels) * Self.samplesPerUnit
            var last = previous[channel]
            var beforeLast = older[channel]
            for index in 0..<Self.samplesPerUnit {
                let byte = bytes[offset + 16 + 4 * index + unit / 2]
                let nibble = Int((byte >> shiftNibble) & 15)
                let signed = nibble >= 8 ? nibble - 16 : nibble
                let prediction = (last * filter.0 + beforeLast * filter.1 + 32) >> 6
                let sample = Int16(clamping: ((signed << 12) >> shift) + prediction)
                let frame = (firstFrame + index) * 2
                pcm[frame + channel] = sample
                if channels == 1 { pcm[frame + 1] = sample }
                beforeLast = last
                last = Int(sample)
            }
            previous[channel] = last
            older[channel] = beforeLast
        }
    }
}
