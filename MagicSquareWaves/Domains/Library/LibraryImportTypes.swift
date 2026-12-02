import Foundation
import PlayerDomain
import UniformTypeIdentifiers

enum LibraryImportTypes {
    static let supported: [UTType] = [.zip] + [
        "dev.magic-square-waves.spc",
        "dev.magic-square-waves.nsf",
        "dev.magic-square-waves.ast",
        "dev.magic-square-waves.psf",
        "dev.magic-square-waves.xa",
        "dev.magic-square-waves.2sf",
        "org.7-zip.7-zip-archive"
    ].compactMap { UTType($0) }

    static func accepts(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return ext == "zip" || ext == "7z" || PlayableFormat(rawValue: ext) != nil
    }
}
