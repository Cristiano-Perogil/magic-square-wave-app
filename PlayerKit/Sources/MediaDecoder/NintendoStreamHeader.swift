import Foundation

struct NintendoStreamHeader {
    enum Codec: UInt8 {
        case pcm8, pcm16, dsp

        func byteCount(for samples: Int) -> Int {
            switch self {
            case .pcm8: return samples
            case .pcm16: return samples * 2
            case .dsp:
                let partial = samples % 14
                return (samples / 14) * 8 + (partial == 0 ? 0 : 1 + (partial + 1) / 2)
            }
        }
    }

    struct History {
        var previous: Int32
        var older: Int32
    }

    struct Channel {
        let offset: Int
        let index: Int
        let coefficients: [Int16]
        let initialHistory: History
    }

    let codec: Codec
    let sampleRate: Int
    let sampleCount: Int
    let loopStart: Int?
    let channels: [Channel]
    let samplesPerBlock: Int
    let fullBlockStride: Int
    let channelBytes: Int
    let lastChannelBytes: Int

    func channelOffset(_ channel: Channel, at position: Int) -> Int {
        let block = position / samplesPerBlock
        let stride = block == (sampleCount - 1) / samplesPerBlock ? lastChannelBytes : channelBytes
        return channel.offset + block * fullBlockStride + channel.index * stride
    }

    static func brstm(_ input: UnsafeRawBufferPointer) throws -> Self {
        let file = NintendoBytes(input)
        guard file.contains(0, length: 0x28), file.id(at: 0) == 0x5253544d, file.u32(4) == 0xfeff0100,
              file.u32(8) == input.count else { throw MediaDecodeError.invalidFile }
        let headerSize = file.u16(0x0c)
        let head = try file.chunk(offset: file.u32(0x10), size: file.u32(0x14), id: 0x48454144, after: headerSize)
        let data = try file.chunk(offset: file.u32(0x20), size: file.u32(0x24), id: 0x44415441, after: head.upperBound)
        guard headerSize >= 0x28, file.contains(head.lowerBound, length: 0x20, within: head) else {
            throw MediaDecodeError.invalidFile
        }
        let base = head.lowerBound + 8
        let info = base + file.u32(base + 4)
        guard file.contains(info, length: 0x2c, within: head), let codec = Codec(rawValue: input[info]) else {
            throw MediaDecodeError.invalidFile
        }
        let stream = try file.streamInfo(at: info, channels: 1...16)
        let audioStart = file.u32(info + 0x10)
        let blocks = file.u32(info + 0x14)
        let blockBytes = file.u32(info + 0x18)
        let blockSamples = file.u32(info + 0x1c)
        let lastBytes = file.u32(info + 0x20)
        let lastSamples = file.u32(info + 0x24)
        let lastPadded = file.u32(info + 0x28)
        guard (1...data.count).contains(blocks), blockBytes > 0,
              blocks == 1 || blockBytes <= data.count,
              blockSamples > 0, (1...blockSamples).contains(lastSamples),
              lastBytes <= lastPadded, lastPadded <= data.count, lastBytes > 0,
              (blocks - 1) * blockSamples + lastSamples == stream.samples,
              codec.byteCount(for: blockSamples) <= blockBytes,
              codec.byteCount(for: lastSamples) <= lastBytes,
              codec != .dsp || blocks == 1 || blockSamples.isMultiple(of: 14) else {
            throw MediaDecodeError.invalidFile
        }
        let audioLength = ((blocks - 1) * blockBytes + lastPadded) * stream.channels
        guard audioStart >= data.lowerBound + 8, file.contains(audioStart, length: audioLength, within: data) else {
            throw MediaDecodeError.invalidFile
        }

        let trackTable = base + file.u32(base + 12)
        let selection = try file.primaryChannels(at: trackTable, relativeTo: base, within: head, count: stream.channels)
        let channelTable = base + file.u32(base + 20)
        if codec == .dsp {
            guard file.contains(channelTable, length: 4 + stream.channels * 8, within: head),
                  input[channelTable] == stream.channels else { throw MediaDecodeError.invalidFile }
        }
        let channels = try selection.map { index in
            guard codec == .dsp else { return Channel(offset: audioStart, index: index) }
            let descriptor = base + file.u32(channelTable + 8 + index * 8)
            guard file.contains(descriptor, length: 8, within: head) else { throw MediaDecodeError.invalidFile }
            return try file.dspChannel(
                at: base + file.u32(descriptor + 4), within: head, offset: audioStart, index: index
            )
        }
        return Self(codec: codec, sampleRate: stream.rate, sampleCount: stream.samples, loopStart: stream.loop,
                    channels: channels, samplesPerBlock: blockSamples, fullBlockStride: blockBytes * stream.channels,
                    channelBytes: blockBytes, lastChannelBytes: lastPadded)
    }

    static func bns(_ input: UnsafeRawBufferPointer) throws -> Self {
        let file = NintendoBytes(input)
        guard file.contains(0, length: 0x20) else { throw MediaDecodeError.invalidFile }
        let base = file.id(at: 0) == 0x494d4435 ? 0x20 : 0
        guard file.contains(base, length: 0x20), file.id(at: base) == 0x424e5320,
              file.u32(base + 4) == 0xfeff0100, file.u32(base + 8) == input.count - base,
              (base == 0 || file.u32(4) == input.count - base),
              file.u16(base + 0x0e) == 2 else { throw MediaDecodeError.invalidFile }
        let headerEnd = base + file.u16(base + 0x0c)
        guard headerEnd >= base + 0x20 else { throw MediaDecodeError.invalidFile }
        let infoChunk = try file.chunk(
            offset: base + file.u32(base + 0x10), size: file.u32(base + 0x14), id: 0x494e464f, after: headerEnd
        )
        let data = try file.chunk(
            offset: base + file.u32(base + 0x18), size: file.u32(base + 0x1c), id: 0x44415441,
            after: infoChunk.upperBound, allowsPayloadSize: true
        )
        let info = infoChunk.lowerBound + 8
        guard file.contains(info, length: 0x18, within: infoChunk), input[info] == 0 else {
            throw MediaDecodeError.invalidFile
        }
        let stream = try file.streamInfo(at: info, channels: 1...2)
        let table = info + file.u32(info + 0x10)
        guard file.contains(table, length: stream.channels * 4, within: infoChunk) else {
            throw MediaDecodeError.invalidFile
        }
        let channelBytes = Codec.dsp.byteCount(for: stream.samples)
        var lastEnd = data.lowerBound + 8
        let channels = try (0..<stream.channels).map { index in
            let descriptor = info + file.u32(table + index * 4)
            guard file.contains(descriptor, length: 8, within: infoChunk) else { throw MediaDecodeError.invalidFile }
            let offset = data.lowerBound + 8 + file.u32(descriptor)
            guard offset >= lastEnd, file.contains(offset, length: channelBytes, within: data) else {
                throw MediaDecodeError.invalidFile
            }
            lastEnd = offset + channelBytes
            return try file.dspChannel(
                at: info + file.u32(descriptor + 4), within: infoChunk, offset: offset, index: 0
            )
        }
        return Self(codec: .dsp, sampleRate: stream.rate, sampleCount: stream.samples, loopStart: stream.loop,
                    channels: channels, samplesPerBlock: stream.samples, fullBlockStride: 0,
                    channelBytes: 0, lastChannelBytes: 0)
    }
}

private extension NintendoStreamHeader.Channel {
    init(offset: Int, index: Int) {
        self.init(offset: offset, index: index, coefficients: [], initialHistory: .init(previous: 0, older: 0))
    }
}

private struct NintendoBytes {
    let input: UnsafeRawBufferPointer

    init(_ input: UnsafeRawBufferPointer) { self.input = input }

    func contains(_ offset: Int, length: Int, within range: Range<Int>? = nil) -> Bool {
        let range = range ?? input.indices
        return offset >= range.lowerBound && offset <= range.upperBound && length >= 0 && length <= range.upperBound - offset
    }

    func u16(_ offset: Int) -> Int { Int(input[offset]) << 8 | Int(input[offset + 1]) }
    func u32(_ offset: Int) -> Int { u16(offset) << 16 | u16(offset + 2) }
    func id(at offset: Int) -> Int { u32(offset) }

    func chunk(offset: Int, size: Int, id: Int, after: Int, allowsPayloadSize: Bool = false) throws -> Range<Int> {
        guard offset >= after, size >= 8, contains(offset, length: size), self.id(at: offset) == id else {
            throw MediaDecodeError.invalidFile
        }
        let declared = u32(offset + 4)
        guard declared == size || allowsPayloadSize && declared == size - 8 else { throw MediaDecodeError.invalidFile }
        return offset..<(offset + size)
    }

    func streamInfo(at offset: Int, channels: ClosedRange<Int>) throws -> (rate: Int, samples: Int, loop: Int?, channels: Int) {
        let channelCount = Int(input[offset + 2])
        let rate = u16(offset + 4)
        let samples = u32(offset + 12)
        let loop = u32(offset + 8)
        let flag = input[offset + 1]
        guard channels.contains(channelCount), (8_000...65_535).contains(rate), samples > 0, flag <= 1,
              flag == 0 || loop < samples else { throw MediaDecodeError.invalidFile }
        return (rate, samples, flag == 0 ? nil : loop, channelCount)
    }

    func primaryChannels(at table: Int, relativeTo base: Int, within head: Range<Int>, count: Int) throws -> [Int] {
        guard contains(table, length: 12, within: head), input[table] > 0 else { throw MediaDecodeError.invalidFile }
        let type = input[table + 1]
        guard type <= 1 else { throw MediaDecodeError.invalidFile }
        let descriptor = base + u32(table + 8) + (type == 1 ? 8 : 0)
        guard contains(descriptor, length: 1, within: head) else { throw MediaDecodeError.invalidFile }
        let channels = Int(input[descriptor])
        guard (1...2).contains(channels), contains(descriptor + 1, length: channels, within: head) else {
            throw MediaDecodeError.invalidFile
        }
        let selection = (1...channels).map { Int(input[descriptor + $0]) }
        guard selection.allSatisfy({ $0 < count }), Set(selection).count == selection.count else {
            throw MediaDecodeError.invalidFile
        }
        return selection
    }

    func dspChannel(at descriptor: Int, within chunk: Range<Int>, offset: Int, index: Int) throws -> NintendoStreamHeader.Channel {
        guard contains(descriptor, length: 0x28, within: chunk) else { throw MediaDecodeError.invalidFile }
        let coefficients = (0..<16).map { Int16(bitPattern: UInt16(u16(descriptor + 2 * $0))) }
        let previous = Int32(Int16(bitPattern: UInt16(u16(descriptor + 0x24))))
        let older = Int32(Int16(bitPattern: UInt16(u16(descriptor + 0x26))))
        return .init(offset: offset, index: index, coefficients: coefficients, initialHistory: .init(previous: previous, older: older))
    }
}
