public enum ConsolePresentation: String, CaseIterable, Identifiable, Sendable {
    case snes, nes, megaDrive
    // swiftlint:disable:next inclusive_language
    case masterSystem
    case nintendo64, wii, playstation, nintendoDS

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .snes: "Super Nintendo"
        case .nes: "NES / Famicom"
        case .megaDrive: "Mega Drive / Genesis"
        case .masterSystem: "Master System"
        case .nintendo64: "Nintendo 64"
        case .wii: "Nintendo Wii"
        case .playstation: "PlayStation"
        case .nintendoDS: "Nintendo DS"
        }
    }

    public var icon: String {
        switch self {
        case .snes: "gamecontroller.fill"
        case .nes: "dpad.fill"
        case .megaDrive: "gamecontroller"
        case .masterSystem: "rectangle.split.2x1.fill"
        case .nintendo64: "cube.fill"
        case .wii: "figure.tennis"
        case .playstation: "playstation.logo"
        case .nintendoDS: "rectangle.on.rectangle"
        }
    }
}
