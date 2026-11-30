import Foundation
import PlayerDomain
import SPCDecoder

public enum MediaDecodeError: LocalizedError {
    case invalidFile, decodeFailed

    public var errorDescription: String? {
        switch self {
        case .invalidFile: "O arquivo de áudio tem formato inválido ou indisponível."
        case .decodeFailed: "Não foi possível decodificar o áudio."
        }
    }
}

/// Each instance belongs to one import or playback operation. Samples are interleaved stereo.
public protocol StereoDecoder: AnyObject {
    var outputSampleRate: Int { get }
    var title: String? { get }
    var game: String? { get }
    var trackCount: Int { get }
    var loopEnabled: Bool { get set }
    var willLoop: Bool { get }
    var ended: Bool { get }

    func renderFrames(into samples: UnsafeMutableBufferPointer<Int16>) throws -> Int
}

public enum MediaDecoder {
    public static func maximumFileSize(for format: PlayableFormat) -> Int {
        switch format {
        case .spc, .nsf, .nsfe: SPCDecoder.maximumFileSize
        case .brstm, .bns: NintendoStream.maximumFileSize
        case .ast: NintendoAST.maximumFileSize
        }
    }

    public static func embeddedTitle(in file: URL, trackIndex: Int) -> String? {
        switch PlayableFormat(rawValue: file.pathExtension.lowercased()) {
        case .spc, .nsfe:
            return (try? open(file, trackIndex: trackIndex))?.title
        case .nsf, .brstm, .bns, .ast, nil:
            return nil
        }
    }

    public static func open(_ file: URL, trackIndex: Int = 0) throws -> any StereoDecoder {
        guard let format = PlayableFormat(rawValue: file.pathExtension.lowercased()),
              let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size <= maximumFileSize(for: format) else { throw MediaDecodeError.invalidFile }
        return try open(Data(contentsOf: file, options: .alwaysMapped), as: format, trackIndex: trackIndex)
    }

    public static func open(_ data: Data, as format: PlayableFormat, trackIndex: Int = 0) throws -> any StereoDecoder {
        guard data.count <= maximumFileSize(for: format) else { throw MediaDecodeError.invalidFile }
        switch format {
        case .spc, .nsf, .nsfe:
            let signature: [UInt8]
            switch format {
            case .spc: signature = Array("SNES-SPC700 Sound File Data".utf8)
            case .nsf: signature = [0x4e, 0x45, 0x53, 0x4d, 0x1a]
            case .nsfe: signature = Array("NSFE".utf8)
            case .brstm, .bns, .ast: throw MediaDecodeError.invalidFile
            }
            guard data.starts(with: signature) else { throw MediaDecodeError.invalidFile }
            return try SPCDecoder(data: data, trackIndex: trackIndex)
        case .brstm, .bns:
            guard trackIndex == 0 else { throw MediaDecodeError.invalidFile }
            return try NintendoStream(data: data, format: format)
        case .ast:
            guard trackIndex == 0 else { throw MediaDecodeError.invalidFile }
            return try NintendoAST(data: data)
        }
    }
}

extension SPCDecoder: StereoDecoder {
    public var outputSampleRate: Int { Self.sampleRate }
    // With the playback limit disabled, GME keeps the emulated game audio running.
    public var willLoop: Bool { loopEnabled }
}
