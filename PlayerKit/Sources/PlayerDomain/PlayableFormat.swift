public enum PlayableFormat: String, CaseIterable, Sendable {
    case spc, nsf, nsfe, brstm, bns, ast, fag, xa, psf, minipsf, mini2sf
    case twoSF = "2sf"

    public var containsSubtracks: Bool { self == .nsf || self == .nsfe || self == .fag || self == .xa }

    public var portableSoundVersion: UInt8? {
        switch self {
        case .psf, .minipsf: 1
        case .twoSF, .mini2sf: 0x24
        default: nil
        }
    }

    public var usesStorageIndex: Bool { containsSubtracks || portableSoundVersion != nil }

    var storageExtension: String {
        switch self {
        case .minipsf: Self.psf.rawValue
        case .mini2sf: Self.twoSF.rawValue
        default: rawValue
        }
    }

    public var console: ConsolePresentation {
        switch self {
        case .spc: .snes
        case .nsf, .nsfe: .nes
        case .brstm, .bns, .ast: .wii
        case .psf, .minipsf, .fag, .xa: .playstation
        case .twoSF, .mini2sf: .nintendoDS
        }
    }

    public var platformKey: String { console.id }
    public var platform: String { console.name }
}
