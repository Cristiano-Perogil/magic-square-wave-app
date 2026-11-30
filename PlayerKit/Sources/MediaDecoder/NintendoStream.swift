import CBRSTM
import Foundation
import PlayerDomain

final class NintendoStream: StereoDecoder {
    static let maximumFileSize = 16 * 1_024 * 1_024

    private let data: Data
    private let header: NintendoStreamHeader
    private var position = 0
    private var history: [NintendoStreamHeader.History]
    private var loopHistory: [NintendoStreamHeader.History]?

    var outputSampleRate: Int { header.sampleRate }
    let title: String? = nil
    let game: String? = nil
    let trackCount = 1
    var loopEnabled = true
    var willLoop: Bool { loopEnabled && header.loopStart != nil }
    var ended: Bool { !willLoop && position == header.sampleCount }

    init(data: Data, format: PlayableFormat) throws {
        self.data = data
        header = try data.withUnsafeBytes { bytes in
            switch format {
            case .brstm: try NintendoStreamHeader.brstm(bytes)
            case .bns: try NintendoStreamHeader.bns(bytes)
            case .spc, .nsf, .nsfe, .ast: throw MediaDecodeError.invalidFile
            }
        }
        history = header.channels.map(\.initialHistory)
    }

    func renderFrames(into samples: UnsafeMutableBufferPointer<Int16>) throws -> Int {
        guard samples.count.isMultiple(of: 2) else { throw MediaDecodeError.decodeFailed }
        let capacity = samples.count / 2
        guard capacity > 0, !ended, let output = samples.baseAddress else { return 0 }

        return data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            let input = bytes.bindMemory(to: UInt8.self)
            var written = 0
            while written < capacity, !ended {
                if position == header.sampleCount, let start = header.loopStart {
                    position = start
                    if let loopHistory { history = loopHistory }
                }

                // Save the exact state before the first loop sample, even inside a DSP packet.
                if position == header.loopStart, loopHistory == nil { loopHistory = history }
                let blockPosition = position % header.samplesPerBlock
                var count = min(capacity - written, header.sampleCount - position, header.samplesPerBlock - blockPosition)
                if let start = header.loopStart, position < start { count = min(count, start - position) }
                if header.codec == .dsp { count = min(count, 14 - blockPosition % 14) }

                for (side, channel) in header.channels.enumerated() {
                    let offset = header.channelOffset(channel, at: position)
                    let destination = output.advanced(by: written * 2 + side)
                    switch header.codec {
                    case .dsp:
                        var state = history[side]
                        channel.coefficients.withUnsafeBufferPointer { coefficients in
                            msw_decode_dsp_frame(
                                input.baseAddress?.advanced(by: offset + (blockPosition / 14) * 8), coefficients.baseAddress,
                                &state.previous, &state.older, Int32(blockPosition % 14), Int32(count), destination, 2
                            )
                        }
                        history[side] = state
                    case .pcm8:
                        for frame in 0..<count {
                            destination[frame * 2] = Int16(Int8(bitPattern: input[offset + blockPosition + frame])) * 256
                        }
                    case .pcm16:
                        for frame in 0..<count {
                            let index = offset + (blockPosition + frame) * 2
                            destination[frame * 2] = Int16(bitPattern: UInt16(input[index]) << 8 | UInt16(input[index + 1]))
                        }
                    }
                }
                if header.channels.count == 1 {
                    for frame in written..<(written + count) { output[frame * 2 + 1] = output[frame * 2] }
                }
                position += count
                written += count
            }
            return written
        }
    }
}
