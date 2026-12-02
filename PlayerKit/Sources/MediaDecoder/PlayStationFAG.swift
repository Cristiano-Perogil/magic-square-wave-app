import Foundation

/// Radical Entertainment FAG streams contain interleaved PlayStation ADPCM.
final class PlayStationFAG: StereoDecoder {
    static let maximumFileSize = 32 << 20
    private let data: Data
    private let start: Int
    private let frameCount: Int
    private let streamSize: Int
    private var position = 0
    private var history1 = [Int64](repeating: 0, count: 2)
    private var history2 = [Int64](repeating: 0, count: 2)
    private var decoded = [[Int16]](repeating: [Int16](repeating: 0, count: 28), count: 2)
    private var cachedBlock = -1

    let outputSampleRate = 22_050
    let title: String? = nil
    let game: String? = nil
    let trackCount: Int
    var loopEnabled = true
    var willLoop: Bool { false }
    var ended: Bool { position >= frameCount }

    init(data: Data, trackIndex: Int) throws {
        guard data.count >= 12 else { throw MediaDecodeError.invalidFile }
        func word(_ offset: Int) -> Int {
            Int(data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self).littleEndian })
        }
        let count = word(0)
        guard (1...2).contains(count), trackIndex >= 0, trackIndex < count,
              data.count >= 4 + 8 * count else { throw MediaDecodeError.invalidFile }
        let offset = word(4 + 4 * trackIndex)
        let end = word(4 + 4 * count + 4 * trackIndex)
        guard offset >= 4 + 8 * count, end > offset, end <= data.count,
              (end - offset).isMultiple(of: 32) else { throw MediaDecodeError.invalidFile }
        self.data = data
        self.start = data.startIndex + offset
        self.streamSize = end - offset
        self.trackCount = count
        self.frameCount = (end - offset) / 32 * 28
    }

    func renderFrames(into samples: UnsafeMutableBufferPointer<Int16>) throws -> Int {
        guard samples.count.isMultiple(of: 2) else { throw MediaDecodeError.decodeFailed }
        let frames = min(samples.count / 2, frameCount - position)
        let coefficients: [(Int64, Int64)] = [(0, 0), (60, 0), (115, -52), (98, -55), (122, -60)]
        for frame in 0..<frames {
            let block = position / 28
            if block != cachedBlock {
                for channel in 0..<2 {
                    let group = (block / 2048) * 0x10000
                    let channelSize = min(0x8000, (streamSize - group) / 2)
                    let offset = start + group + channel * channelSize + (block % 2048) * 16
                    let header = data[offset]
                    let filter = min(Int(header >> 4), 4)
                    let shift = Int(header & 15) <= 12 ? Int(header & 15) : 9
                    let silent = data[offset + 1] >= 7
                    for index in 0..<28 {
                        let byte = data[offset + 2 + index / 2]
                        let nibble = index.isMultiple(of: 2) ? Int64(byte & 15) : Int64(byte >> 4)
                        let signed = nibble >= 8 ? nibble - 16 : nibble
                        let predicted = (history1[channel] * coefficients[filter].0
                                         + history2[channel] * coefficients[filter].1) / 64
                        let sample = silent ? 0 : ((signed << 12) >> shift) + predicted
                        decoded[channel][index] = Int16(clamping: sample)
                        history2[channel] = history1[channel]
                        history1[channel] = Int64(decoded[channel][index])
                    }
                }
                cachedBlock = block
            }
            samples[frame * 2] = decoded[0][position % 28]
            samples[frame * 2 + 1] = decoded[1][position % 28]
            position += 1
        }
        return frames
    }
}
