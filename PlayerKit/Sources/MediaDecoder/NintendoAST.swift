import Foundation

/// Nintendo Wii STRM with big-endian, planar PCM16 inside BLCK chunks.
final class NintendoAST: StereoDecoder {
    static let maximumFileSize = 32 << 20

    private struct Block {
        let dataOffset: Int
        let bytesPerChannel: Int
        let firstFrame: Int
        let nextOffset: Int

        var endFrame: Int { firstFrame + bytesPerChannel / 2 }

        init(_ input: UnsafeRawBufferPointer, at offset: Int, firstFrame: Int, channels: Int) throws {
            guard offset <= input.count - 32, Self.readUInt32(input, at: offset) == 0x424c434b else {
                throw MediaDecodeError.invalidFile
            }
            dataOffset = offset + 32
            self.firstFrame = firstFrame
            bytesPerChannel = Int(Self.readUInt32(input, at: offset + 4))
            let end = dataOffset + bytesPerChannel * channels
            // Some Wii originals omit one or two alignment units from the last channel.
            let missing = end - input.count
            let shortFinalBlock = channels > 1 && bytesPerChannel.isMultiple(of: 32) && missing < bytesPerChannel
                && (missing == 32 || channels == 4 && missing == 64)
            guard bytesPerChannel > 0, bytesPerChannel.isMultiple(of: 2), end <= input.count || shortFinalBlock else {
                throw MediaDecodeError.invalidFile
            }
            nextOffset = min(end, input.count)
        }

        static func readUInt32(_ input: UnsafeRawBufferPointer, at offset: Int) -> UInt32 {
            input.loadUnaligned(fromByteOffset: offset, as: UInt32.self).bigEndian
        }
    }

    private struct Loop {
        let frames: Range<Int>
        let startBlock: Block
    }

    private struct Stream {
        let sampleRate: Int
        let channels: Int
        let frameCount: Int
        let loop: Loop?
        let firstBlock: Block

        init(_ input: UnsafeRawBufferPointer) throws {
            guard input.count >= 64, Block.readUInt32(input, at: 0) == 0x5354524d,
                  Int(Block.readUInt32(input, at: 4)) == input.count - 64,
                  Block.readUInt32(input, at: 8) == 0x00010010 else {
                throw MediaDecodeError.invalidFile
            }
            channels = Int(input.loadUnaligned(fromByteOffset: 12, as: UInt16.self).bigEndian)
            sampleRate = Int(Block.readUInt32(input, at: 16))
            frameCount = Int(Block.readUInt32(input, at: 20))
            guard [1, 2, 4].contains(channels), (8_000...96_000).contains(sampleRate), frameCount > 0 else {
                throw MediaDecodeError.invalidFile
            }
            let hasLoop = input.loadUnaligned(fromByteOffset: 14, as: UInt16.self).bigEndian != 0
            let loopFrames: Range<Int>?
            if hasLoop {
                let start = Int(Block.readUInt32(input, at: 24))
                let end = Int(Block.readUInt32(input, at: 28))
                guard start < end, end <= frameCount else { throw MediaDecodeError.invalidFile }
                loopFrames = start..<end
            } else {
                loopFrames = nil
            }

            firstBlock = try Block(input, at: 64, firstFrame: 0, channels: channels)
            var block = firstBlock
            var repeatBlock: Block?
            while true {
                if let loopFrames, (block.firstFrame..<block.endFrame).contains(loopFrames.lowerBound) { repeatBlock = block }
                let next = block.nextOffset
                if next == input.count { break }
                block = try Block(input, at: next, firstFrame: block.endFrame, channels: channels)
            }
            guard block.endFrame >= frameCount else { throw MediaDecodeError.invalidFile }
            if let loopFrames {
                guard let repeatBlock else { throw MediaDecodeError.invalidFile }
                loop = Loop(frames: loopFrames, startBlock: repeatBlock)
            } else {
                loop = nil
            }
        }
    }

    private let data: Data
    private let stream: Stream
    private var position = 0
    private var block: Block

    var outputSampleRate: Int { stream.sampleRate }
    let title: String? = nil
    let game: String? = nil
    let trackCount = 1
    var loopEnabled = true
    var willLoop: Bool { loopEnabled && stream.loop != nil }
    var ended: Bool { !willLoop && position == stream.frameCount }

    init(data: Data) throws {
        self.data = data
        stream = try data.withUnsafeBytes { try Stream($0) }
        block = stream.firstBlock
    }

    func renderFrames(into samples: UnsafeMutableBufferPointer<Int16>) throws -> Int {
        guard samples.count.isMultiple(of: 2) else { throw MediaDecodeError.decodeFailed }
        let capacity = samples.count / 2
        let loop = loopEnabled ? stream.loop : nil
        let end = loop?.frames.upperBound ?? stream.frameCount
        return try data.withUnsafeBytes { (input: UnsafeRawBufferPointer) in
            var written = 0
            while written < capacity, !ended {
                if position >= end, let loop {
                    position = loop.frames.lowerBound
                    block = loop.startBlock
                }
                if position == block.endFrame {
                    block = try Block(input, at: block.nextOffset,
                                      firstFrame: position, channels: stream.channels)
                }
                let count = min(capacity - written, end - position, block.endFrame - position)
                render(input, into: samples, at: written, frames: count)
                written += count
                position += count
            }
            return written
        }
    }

    private func render(_ input: UnsafeRawBufferPointer, into output: UnsafeMutableBufferPointer<Int16>,
                        at destination: Int, frames: Int) {
        let start = block.dataOffset + (position - block.firstFrame) * 2
        let stride = block.bytesPerChannel
        func sample(_ offset: Int) -> Int16 {
            guard offset <= block.nextOffset - 2 else { return 0 }
            return input.loadUnaligned(fromByteOffset: offset, as: Int16.self).bigEndian
        }
        func mix(_ front: Int16, _ rear: Int16) -> Int16 {
            // Keep the rear channel 3 dB below the front in the stereo output.
            Int16(clamping: Int(front) + Int(rear) * 181 / 256)
        }

        for frame in 0..<frames {
            let offset = start + frame * 2
            let left = sample(offset)
            let right = stream.channels == 1 ? left : sample(offset + stride)
            let index = (destination + frame) * 2
            output[index] = stream.channels == 4 ? mix(left, sample(offset + stride * 2)) : left
            output[index + 1] = stream.channels == 4 ? mix(right, sample(offset + stride * 3)) : right
        }
    }
}
