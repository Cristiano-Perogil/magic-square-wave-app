import CNintendoDSAudio
import CPlayStationAudio
import Foundation

final class PortableSoundDecoder: PeakAdjustedDecoder {
    private enum Core {
        case playStation(OpaquePointer)
        case nintendoDS(OpaquePointer)
    }

    private static let rate = 44_100
    private static let openBIOS = Bundle.module.url(
        forResource: "openbios", withExtension: "bin", subdirectory: "Resources"
    ).flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) }

    private let core: Core
    private let lengthFrames: Int
    private let earliestNaturalEnd: Int
    private let fadeFrames: Int
    private let volume: Double
    private var renderedFrames = 0
    private var endFrame: Int?
    private var trailingSilence = 0
    private var heardAudio = false
    private var naturalEnd = false

    let title: String?
    let game: String?
    let trackCount: Int
    var playbackHeadroom: PlaybackPeakHeadroom?
    var outputSampleRate: Int { Self.rate }

    var loopEnabled: Bool {
        get { endFrame == nil }
        set {
            if newValue {
                endFrame = nil
            } else if endFrame == nil {
                let taggedEnd = lengthFrames + fadeFrames
                endFrame = renderedFrames < taggedEnd ? taggedEnd : renderedFrames + max(1, fadeFrames)
            }
        }
    }

    var willLoop: Bool { loopEnabled && !ended }
    var ended: Bool { naturalEnd || endFrame.map { renderedFrames >= $0 } == true }

    convenience init(_ data: Data, version: UInt8, trackIndex: Int) throws {
        if PortableSoundSet.isEncoded(data) {
            try self.init(PortableSoundSet(encoded: data, version: version), version: version, trackIndex: trackIndex)
        } else {
            guard trackIndex == 0 else { throw MediaDecodeError.invalidFile }
            let file = try PortableSoundFile(data, version: version)
            guard !file.requiresLibrary else {
                throw MediaDecodeError.missingSoundLibrary
            }
            try self.init(file: file, ordered: [file], version: version, trackCount: 1)
        }
    }

    convenience init(_ set: PortableSoundSet, version: UInt8, trackIndex: Int) throws {
        let files = try set.components(for: trackIndex)
        try self.init(file: files.main, ordered: files.ordered, version: version, trackCount: set.trackPaths.count)
    }

    private init(file: PortableSoundFile, ordered: [PortableSoundFile], version: UInt8, trackCount: Int) throws {
        guard ordered.allSatisfy({ $0.reserved.isEmpty }) else { throw MediaDecodeError.invalidFile }
        switch version {
        case 1: core = .playStation(try Self.playStation(ordered, main: file))
        case 0x24: core = .nintendoDS(try Self.nintendoDS(ordered))
        default: throw MediaDecodeError.invalidFile
        }
        title = Self.metadata(file.tags["title"])
        game = Self.metadata(file.tags["game"])
        self.trackCount = trackCount
        let taggedLength = Self.frames(file.tags["length"], maxSeconds: 86_400)
        lengthFrames = max(1, taggedLength ?? 150 * Self.rate)
        earliestNaturalEnd = taggedLength ?? 0
        fadeFrames = Self.frames(file.tags["fade"], maxSeconds: 60) ?? 0
        let gain = Double(file.tags["volume"] ?? "") ?? 1
        volume = gain.isFinite ? min(max(gain, 0), 16) : 1
        playbackHeadroom = version == 1 ? PlaybackPeakHeadroom() : nil
    }

    deinit {
        switch core {
        case let .playStation(machine): msw_ps1_destroy(machine)
        case let .nintendoDS(machine): msw_ds_destroy(machine)
        }
    }

    func renderFrames(into samples: UnsafeMutableBufferPointer<Int16>) throws -> Int {
        guard samples.count.isMultiple(of: 2) else { throw MediaDecodeError.decodeFailed }
        guard !ended, let base = samples.baseAddress else { return 0 }
        let capacity = samples.count / 2
        let requested = endFrame.map { min(capacity, $0 - renderedFrames) } ?? capacity
        guard requested > 0 else { return 0 }
        let produced: Int
        switch core {
        case let .playStation(machine):
            msw_ps1_render(machine, base, requested)
            produced = requested
        case let .nintendoDS(machine):
            produced = msw_ds_render(machine, base, requested)
        }
        if produced < requested { naturalEnd = true }
        let audibleFrames = applyPlaybackLimit(to: samples, frames: produced)
        renderedFrames += audibleFrames
        return audibleFrames
    }

    private func applyPlaybackLimit(to samples: UnsafeMutableBufferPointer<Int16>, frames: Int) -> Int {
        let gainRamp = playbackHeadroom?.gain(for: samples, frames: frames, nominal: volume, sampleRate: Self.rate)
        for frame in 0..<frames {
            let index = frame * 2
            let signal = max(abs(Int(samples[index])), abs(Int(samples[index + 1])))
            if signal > 2 {
                heardAudio = true
                trailingSilence = 0
            } else {
                trailingSilence += 1
            }

            let position = renderedFrames + frame
            var gain = gainRamp?.gain(at: frame) ?? volume
            if let endFrame, fadeFrames > 0, position >= endFrame - fadeFrames {
                gain = gain * Double(endFrame - position) / Double(fadeFrames)
            }
            if gain != 1 {
                samples[index] = Int16(clamping: Int(Double(samples[index]) * gain))
                samples[index + 1] = Int16(clamping: Int(Double(samples[index + 1]) * gain))
            }

            let silentEnd = heardAudio && position >= earliestNaturalEnd && trailingSilence >= Self.rate * 3
            if silentEnd || (!heardAudio && trailingSilence >= Self.rate * 8) {
                naturalEnd = true
                return frame + 1
            }
        }
        return frames
    }

    private static func playStation(_ files: [PortableSoundFile], main: PortableSoundFile) throws -> OpaquePointer {
        let machine = openBIOS?.withUnsafeBytes { bytes in
            msw_ps1_create(bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count)
        }
        guard let machine else {
            throw MediaDecodeError.decodeFailed
        }
        do {
            var timing = PlayStationVideoTiming.taggedTrack(main, loadOrder: files)
            var uploaded = false
            for file in files where !file.program.isEmpty {
                let exe = try file.expandedProgram(maximum: PortableSoundSet.maximumExecutableSize)
                let accepted = exe.withUnsafeBytes {
                    msw_ps1_upload(machine, $0.bindMemory(to: UInt8.self).baseAddress, $0.count)
                }
                guard accepted else { throw MediaDecodeError.invalidFile }
                if timing == nil { timing = PlayStationVideoTiming(executable: exe) }
                uploaded = true
            }
            guard uploaded else { throw MediaDecodeError.invalidFile }
            msw_ps1_set_pal_timing(machine, timing == .pal)
            return machine
        } catch {
            msw_ps1_destroy(machine)
            throw error
        }
    }

    private static func nintendoDS(_ files: [PortableSoundFile]) throws -> OpaquePointer {
        let maximum = PortableSoundSet.maximumROMSize
        var rom = Data()
        for file in files where !file.program.isEmpty {
            let patch = try file.expandedProgram(maximum: maximum + 8)
            guard patch.count >= 8 else { throw MediaDecodeError.invalidFile }
            let offset = Int(patch.psfUInt32(at: 0))
            let size = Int(patch.psfUInt32(at: 4))
            guard size == patch.count - 8, offset + size <= maximum else { throw MediaDecodeError.invalidFile }
            let end = offset + size
            if end > rom.count { rom.count = end }
            rom.replaceSubrange(offset..<end, with: patch.dropFirst(8))
        }
        let machine = rom.withUnsafeBytes { bytes in
            msw_ds_create(bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count)
        }
        guard let machine else {
            throw MediaDecodeError.invalidFile
        }
        return machine
    }

    private static func frames(_ value: String?, maxSeconds: Double) -> Int? {
        guard let value else { return nil }
        let parts = value.replacingOccurrences(of: ",", with: ".")
            .split(separator: ":", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var seconds: Double = 0
        for part in parts {
            guard let number = Double(part), number.isFinite, number >= 0 else { return nil }
            seconds = seconds * 60 + number
        }
        return seconds <= maxSeconds ? Int(seconds * Double(rate)) : nil
    }

    static func embeddedTitle(in data: Data, version: UInt8, trackIndex: Int) throws -> String? {
        if PortableSoundSet.isEncoded(data) {
            let set = try PortableSoundSet(encoded: data, version: version)
            return metadata(try set.metadata(at: trackIndex)["title"])
        }
        guard trackIndex == 0 else { throw MediaDecodeError.invalidFile }
        return metadata(try PortableSoundFile(data, version: version).tags["title"])
    }

    private static func metadata(_ value: String?) -> String? {
        guard let value else { return nil }
        let title = value.components(separatedBy: .controlCharacters).joined().trimmingCharacters(in: .whitespaces)
        return title.isEmpty ? nil : String(title.prefix(160))
    }
}
