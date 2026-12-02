import UniformTypeIdentifiers

enum LibraryImportTypes {
    static let supported: [UTType] = [
        UTType(importedAs: "dev.magic-square-waves.spc", conformingTo: .data),
        UTType(importedAs: "dev.magic-square-waves.ast", conformingTo: .data),
        UTType(importedAs: "dev.magic-square-waves.psf", conformingTo: .data),
        UTType(importedAs: "dev.magic-square-waves.xa", conformingTo: .data),
        UTType(importedAs: "dev.magic-square-waves.2sf", conformingTo: .data),
        .zip,
        UTType(importedAs: "org.7-zip.7-zip-archive", conformingTo: .archive)
    ]
}
