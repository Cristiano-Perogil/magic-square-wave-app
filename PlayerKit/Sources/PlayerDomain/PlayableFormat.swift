public enum PlayableFormat: String, CaseIterable, Sendable {
    case spc, nsf, nsfe, brstm, bns, ast

    public var containsSubtracks: Bool { self == .nsf || self == .nsfe }

    public var platformKey: String {
        switch self {
        case .spc: "snes"
        case .nsf, .nsfe: "nes"
        case .brstm, .bns, .ast: "wii"
        }
    }

    public var platform: String {
        switch self {
        case .spc: "Super Nintendo"
        case .nsf, .nsfe: "NES / Famicom"
        case .brstm, .bns, .ast: "Nintendo Wii"
        }
    }
}
