import CGME
import Foundation

public enum SPCError: LocalizedError {
    case invalidFile
    case decodeFailed

    public var errorDescription: String? {
        switch self {
        case .invalidFile: "O arquivo não contém um SPC válido."
        case .decodeFailed: "O emulador encontrou um erro ao gerar o áudio."
        }
    }
}

/// Owns one emulator. Its caller serializes all operations on this instance.
public final class SPCDecoder {
    public static let sampleRate = 32_000
    public static let maximumFileSize = 4 * 1_024 * 1_024
    private static let signature = Data("SNES-SPC700 Sound File Data".utf8)

    private let emulator: OpaquePointer
    private let firstPassFrames: Int
    private let loopFrames: Int?
    private var renderedFrames = 0
    private var endFrame: Int?
    public let title: String?
    public let game: String?
    public let trackCount: Int

    public var loopEnabled: Bool {
        get { endFrame == nil }
        set {
            if newValue {
                endFrame = nil
            } else if endFrame == nil {
                if let loopFrames, renderedFrames > firstPassFrames {
                    let offset = (renderedFrames - firstPassFrames) % loopFrames
                    endFrame = renderedFrames + (loopFrames - offset) % loopFrames
                } else {
                    endFrame = firstPassFrames
                }
            }
        }
    }

    public var ended: Bool {
        if let endFrame, renderedFrames >= endFrame { return true }
        return gme_track_ended(emulator) != 0
    }

    public init(data: Data, trackIndex: Int = 0) throws {
        let spc = data.starts(with: Self.signature) && data.count >= 0x10180
        let nsf = data.starts(with: [0x4e, 0x45, 0x53, 0x4d, 0x1a])
        let nsfe = data.starts(with: Data("NSFE".utf8))
        guard data.count <= Self.maximumFileSize, spc || nsf || nsfe else {
            throw SPCError.invalidFile
        }
        var opened: OpaquePointer?
        let result = data.withUnsafeBytes { bytes in
            gme_open_data(bytes.baseAddress, bytes.count, &opened, Int32(Self.sampleRate))
        }
        guard result == nil, let opened else { throw SPCError.invalidFile }

        gme_ignore_silence(opened, 1)
        gme_set_autoload_playback_limit(opened, 0)
        let count = Int(gme_track_count(opened))
        guard trackIndex >= 0, trackIndex < count, gme_start_track(opened, Int32(trackIndex)) == nil else {
            gme_delete(opened)
            throw SPCError.invalidFile
        }

        var info: UnsafeMutablePointer<gme_info_t>?
        if gme_track_info(opened, &info, Int32(trackIndex)) == nil, let info {
            title = Self.metadata(info.pointee.song)
            game = Self.metadata(info.pointee.game)
            let intro = Int(info.pointee.intro_length)
            let loop = Int(info.pointee.loop_length)
            if intro >= 0, loop > 0 {
                firstPassFrames = (intro + loop) * Self.sampleRate / 1_000
                loopFrames = loop * Self.sampleRate / 1_000
            } else {
                firstPassFrames = max(1, Int(info.pointee.play_length)) * Self.sampleRate / 1_000
                loopFrames = nil
            }
            gme_free_info(info)
        } else {
            title = nil
            game = nil
            firstPassFrames = 150 * Self.sampleRate
            loopFrames = nil
        }
        trackCount = count
        emulator = opened
    }

    deinit {
        gme_delete(emulator)
    }

    public func render(into samples: UnsafeMutableBufferPointer<Int16>) throws {
        let frames = try renderFrames(into: samples)
        for index in (frames * 2)..<samples.count { samples[index] = 0 }
    }

    public func renderFrames(into samples: UnsafeMutableBufferPointer<Int16>) throws -> Int {
        precondition(samples.count.isMultiple(of: 2))
        guard !ended else { return 0 }
        let capacity = samples.count / 2
        let frames = endFrame.map { min(capacity, $0 - renderedFrames) } ?? capacity
        guard frames > 0 else { return 0 }
        guard gme_play(emulator, Int32(frames * 2), samples.baseAddress) == nil,
              gme_warning(emulator) == nil else {
            throw SPCError.decodeFailed
        }
        renderedFrames += frames
        return frames
    }

    private static func metadata(_ pointer: UnsafePointer<CChar>?) -> String? {
        guard let pointer, let value = String(validatingCString: pointer) else { return nil }
        let trimmed = value
            .components(separatedBy: .controlCharacters)
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : String(trimmed.prefix(160))
    }
}
