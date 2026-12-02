import Foundation
import PlayerDomain
import SPCDecoder

public enum MediaDecodeError: LocalizedError {
    case invalidFile, decodeFailed, missingSoundLibrary

    public var errorDescription: String? {
        switch self {
        case .invalidFile: "O arquivo de áudio tem formato inválido ou indisponível."
        case .decodeFailed: "Não foi possível decodificar o áudio."
        case .missingSoundLibrary:
            "A biblioteca de áudio da faixa está ausente. Importe a faixa e suas bibliotecas juntas em um ZIP ou 7z."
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
        case .fag: PlayStationFAG.maximumFileSize
        case .xa: PlayStationXA.maximumFileSize
        case .psf, .minipsf, .twoSF, .mini2sf: PortableSoundSet.maximumSize
        }
    }

    public static func embeddedTitle(in file: URL, trackIndex: Int) -> String? {
        guard let format = PlayableFormat(rawValue: file.pathExtension.lowercased()) else { return nil }
        if let version = format.portableSoundVersion, let data = try? read(file, as: format) {
            return try? PortableSoundDecoder.embeddedTitle(in: data, version: version, trackIndex: trackIndex)
        }
        switch format {
        case .spc, .nsfe:
            return (try? open(file, trackIndex: trackIndex))?.title
        default:
            return nil
        }
    }

    public static func open(_ file: URL, trackIndex: Int = 0) throws -> any StereoDecoder {
        guard let format = PlayableFormat(rawValue: file.pathExtension.lowercased()) else {
            throw MediaDecodeError.invalidFile
        }
        return try open(read(file, as: format), as: format, trackIndex: trackIndex)
    }

    private static func read(_ file: URL, as format: PlayableFormat) throws -> Data {
        guard let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size <= maximumFileSize(for: format) else { throw MediaDecodeError.invalidFile }
        return try Data(contentsOf: file, options: .alwaysMapped)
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
            default: throw MediaDecodeError.invalidFile
            }
            guard data.starts(with: signature) else { throw MediaDecodeError.invalidFile }
            return try SPCDecoder(data: data, trackIndex: trackIndex)
        case .brstm, .bns:
            guard trackIndex == 0 else { throw MediaDecodeError.invalidFile }
            return try NintendoStream(data: data, format: format)
        case .ast:
            guard trackIndex == 0 else { throw MediaDecodeError.invalidFile }
            return try NintendoAST(data: data)
        case .fag:
            return try PlayStationFAG(data: data, trackIndex: trackIndex)
        case .xa:
            return try PlayStationXA(data: data, trackIndex: trackIndex)
        case .psf, .minipsf:
            return try PortableSoundDecoder(data, version: 1, trackIndex: trackIndex)
        case .twoSF, .mini2sf:
            return try PortableSoundDecoder(data, version: 0x24, trackIndex: trackIndex)
        }
    }

    public static func open(_ set: PortableSoundSet, trackIndex: Int) throws -> any StereoDecoder {
        try PortableSoundDecoder(set, version: set.version, trackIndex: trackIndex)
    }
}

extension SPCDecoder: StereoDecoder {
    public var outputSampleRate: Int { Self.sampleRate }
    // With the playback limit disabled, GME keeps the emulated game audio running.
    public var willLoop: Bool { loopEnabled }
}
