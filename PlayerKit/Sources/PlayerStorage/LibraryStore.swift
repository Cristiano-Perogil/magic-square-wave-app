import CryptoKit
import Foundation
import PlayerDomain
import SPCDecoder
import SwiftData

enum LibrarySchema: VersionedSchema {
    static var versionIdentifier: Schema.Version { .init(1, 0, 0) }
    static var models: [any PersistentModel.Type] { [TrackRecord.self] }

    @Model
    final class TrackRecord {
        @Attribute(.unique) var digest: String
        var title: String
        var game: String
        var collection: String?
        var sourceName: String

        init(_ track: Track) {
            digest = track.id
            title = track.title
            game = track.game
            collection = track.collection
            sourceName = track.sourceName
        }

        var track: Track {
            Track(id: digest, title: title, game: game, collection: collection, sourceName: sourceName)
        }
    }
}

enum CatalogLibrarySchema: VersionedSchema {
    static var versionIdentifier: Schema.Version { .init(1, 1, 0) }
    static var models: [any PersistentModel.Type] { [LibrarySchema.TrackRecord.self, CatalogRecord.self] }

    @Model
    final class CatalogRecord {
        @Attribute(.unique) var externalID: String
        var trackIDs: [String]
        var issues: [String]

        init(externalID: String, trackIDs: [String], issues: [String]) {
            self.externalID = externalID
            self.trackIDs = trackIDs
            self.issues = issues
        }
    }
}

enum LibraryMigrations: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [LibrarySchema.self, CatalogLibrarySchema.self] }
    static var stages: [MigrationStage] { [.lightweight(fromVersion: LibrarySchema.self, toVersion: CatalogLibrarySchema.self)] }
}

public struct LibraryArtworkAlbum: Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let alternativeTitle: String?
    public let releaseDate: String?
    public let platform: String
    public let trackIDs: Set<String>
    public let imageURL: URL?
}

public struct LibrarySnapshot: Sendable {
    public let tracks: [Track]
    public let metadata: [String: AlbumMetadata]
    public let artworkAlbums: [LibraryArtworkAlbum]
}

public actor LibraryStore {
    private typealias TrackRecord = LibrarySchema.TrackRecord
    private typealias CatalogRecord = CatalogLibrarySchema.CatalogRecord

    private let root: URL
    private var media: URL { root.appending(path: "Tracks", directoryHint: .isDirectory) }
    private var staging: URL { root.appending(path: "Staging", directoryHint: .isDirectory) }
    private var artwork: URL { root.appending(path: "Artwork", directoryHint: .isDirectory) }
    private var container: ModelContainer?

    public init(root: URL = .applicationSupportDirectory.appending(path: "MagicSquareWaves")) {
        self.root = root
    }

    public func tracks() throws -> [Track] {
        let records = try makeContext().fetch(FetchDescriptor<TrackRecord>())
        return records.map(\.track).filter { FileManager.default.fileExists(atPath: mediaURL(for: $0).path) }
    }

    public func snapshot() throws -> LibrarySnapshot {
        let tracks = try tracks()
        return try LibrarySnapshot(tracks: tracks, metadata: metadataByTrackID(), artworkAlbums: artworkAlbums(for: tracks))
    }

    public func removeTracks(ids: Set<String>) throws {
        let context = try makeContext()
        context.autosaveEnabled = false
        let records = try context.fetch(FetchDescriptor<TrackRecord>())
        let removed = records.filter { ids.contains($0.digest) }
        guard !removed.isEmpty else { return }
        let remaining = records.filter { !ids.contains($0.digest) }
        let remainingFiles = Set(remaining.map { $0.track.storageName })
        let remainingTrackIDs = Set(remaining.map(\.digest))
        let files = Set(removed.map { $0.track.storageName }).subtracting(remainingFiles)
        let trash = root.appending(path: "PendingRemoval", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        var moved: [(URL, URL)] = []
        var metadataFiles: [URL] = []
        do {
            for name in files {
                let source = media.appending(path: name)
                guard FileManager.default.fileExists(atPath: source.path) else { continue }
                let destination = trash.appending(path: name)
                try FileManager.default.moveItem(at: source, to: destination)
                moved.append((source, destination))
            }
            for record in removed { context.delete(record) }
            for record in try context.fetch(FetchDescriptor<CatalogRecord>()) {
                let albumIDs = Set(record.trackIDs)
                if !albumIDs.isDisjoint(with: ids), albumIDs.isDisjoint(with: remainingTrackIDs) {
                    let key = Self.digest(record.externalID)
                    metadataFiles.append(root.appending(path: "AlbumMetadata").appending(path: key + ".json"))
                    context.delete(record)
                }
            }
            try context.save()
        } catch {
            context.rollback()
            for (source, destination) in moved {
                try? FileManager.default.moveItem(at: destination, to: source)
            }
            throw error
        }
        for (_, destination) in moved { try FileManager.default.removeItem(at: destination) }
        for file in metadataFiles where FileManager.default.fileExists(atPath: file.path) {
            try FileManager.default.removeItem(at: file)
        }
        if FileManager.default.fileExists(atPath: artwork.path) {
            let retained = Set(try artworkAlbums(for: tracks()).map(\.id))
            for file in try FileManager.default.contentsOfDirectory(at: artwork, includingPropertiesForKeys: nil)
                where file.pathExtension == "jpg" && !retained.contains(file.deletingPathExtension().lastPathComponent) {
                try FileManager.default.removeItem(at: file)
            }
        }
    }

    public func mediaURL(for track: Track) -> URL {
        media.appending(path: track.storageName, directoryHint: .notDirectory)
    }

    public static func archiveByteLimit() throws -> Int {
        try ImportLimits.load().archiveBytes
    }

    public func importCatalogArchive(_ url: URL, id: String, title: String, metadata: AlbumMetadata? = nil) throws -> ImportReport {
        let limits = try ImportLimits.load()
        let archive = try ZIPTracks(data: stage(url, limit: limits.archiveBytes), limits: limits)
        let report = try importEntries(
            archive.tracks, collection: Self.displayName(title), issues: archive.issues, catalogID: id
        )
        if let metadata {
            do {
                let folder = root.appending(path: "AlbumMetadata", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let key = Self.digest(id)
                try JSONEncoder().encode(metadata).write(to: folder.appending(path: key + ".json"), options: .atomic)
            } catch {
                return ImportReport(added: report.added, duplicates: report.duplicates,
                                    issues: report.issues + ["Não foi possível salvar os metadados do álbum."])
            }
        }
        return report
    }

    public func metadataByTrackID() throws -> [String: AlbumMetadata] {
        let context = try makeContext()
        var result: [String: AlbumMetadata] = [:]
        for record in try context.fetch(FetchDescriptor<CatalogRecord>()) {
            guard let metadata = albumMetadata(for: record.externalID) else { continue }
            for id in record.trackIDs { result[id] = metadata }
        }
        return result
    }

    public func artworkAlbums(for tracks: [Track]) throws -> [LibraryArtworkAlbum] {
        var unassigned = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, $0) })
        let records = try makeContext().fetch(FetchDescriptor<CatalogRecord>(
            sortBy: [SortDescriptor(\.externalID)]
        ))
        var albums: [LibraryArtworkAlbum] = []
        for record in records {
            let members = record.trackIDs.compactMap { unassigned.removeValue(forKey: $0) }
            guard let track = members.first else { continue }
            let metadata = albumMetadata(for: record.externalID)
            albums.append(artworkAlbum(
                id: Self.digest(record.externalID), title: metadata?.title ?? track.game,
                metadata: metadata, tracks: members
            ))
        }
        for (identity, members) in Dictionary(grouping: unassigned.values, by: Self.localArtworkIdentity) {
            guard let track = members.first else { continue }
            albums.append(artworkAlbum(id: Self.digest(identity), title: track.game, metadata: nil, tracks: members))
        }
        return albums
    }

    public func saveArtwork(_ jpeg: Data, for albumID: String) throws -> URL? {
        guard try artworkAlbums(for: tracks()).contains(where: { $0.id == albumID }) else { return nil }
        try FileManager.default.createDirectory(at: artwork, withIntermediateDirectories: true)
        let url = artwork.appending(path: albumID + ".jpg")
        try jpeg.write(to: url, options: .atomic)
        return url
    }

    private func artworkAlbum(id: String, title: String, metadata: AlbumMetadata?, tracks: [Track]) -> LibraryArtworkAlbum {
        let url = artwork.appending(path: id + ".jpg")
        let platform = tracks.first?.storageName.hasSuffix(".spc") == true ? "SNES" : "NES"
        return LibraryArtworkAlbum(
            id: id, title: title, alternativeTitle: metadata?.alternativeTitle,
            releaseDate: metadata?.releaseDate, platform: metadata?.platform ?? platform,
            trackIDs: Set(tracks.map(\.id)),
            imageURL: FileManager.default.fileExists(atPath: url.path) ? url : nil
        )
    }

    private func albumMetadata(for id: String) -> AlbumMetadata? {
        let file = root.appending(path: "AlbumMetadata").appending(path: Self.digest(id) + ".json")
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(AlbumMetadata.self, from: data)
    }

    private static func localArtworkIdentity(_ track: Track) -> String {
        let platform = track.storageName.hasSuffix(".spc") ? "snes" : "nes"
        let parts = [platform, track.game, track.collection ?? ""]
        return "local:" + parts.map { "\($0.utf8.count):\($0)" }.joined()
    }

    private static func digest(_ id: String) -> String {
        SHA256.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    public func catalogAlbums() throws -> [String: [String]] {
        let context = try makeContext()
        let trackRecords = try context.fetch(FetchDescriptor<TrackRecord>())
        let stored = Set(trackRecords.map(\.digest))
        let recordsByID = Dictionary(uniqueKeysWithValues: trackRecords.map { ($0.digest, $0) })
        let records = try context.fetch(FetchDescriptor<CatalogRecord>())
        return Dictionary(uniqueKeysWithValues: records.filter { record in
            !record.trackIDs.isEmpty && record.trackIDs.allSatisfy { id in
                stored.contains(id) && recordsByID[id].map { FileManager.default.fileExists(atPath: mediaURL(for: $0.track).path) } == true
            }
        }.map { ($0.externalID, $0.issues) })
    }

    @discardableResult
    public func linkCatalogAlbum(_ id: String, toLocalCollection collection: String) throws -> Bool {
        let context = try makeContext()
        guard try catalogRecord(id, in: context) == nil else { return false }
        let descriptor = FetchDescriptor<TrackRecord>(predicate: #Predicate { $0.collection == collection })
        let ids = try context.fetch(descriptor).filter {
            FileManager.default.fileExists(atPath: mediaURL(for: $0.track).path)
        }.map(\.digest)
        guard !ids.isEmpty else { return false }
        context.insert(CatalogRecord(externalID: id, trackIDs: ids, issues: []))
        try context.save()
        return true
    }

    public func importFile(_ url: URL) throws -> ImportReport {
        let limits = try ImportLimits.load()
        switch url.pathExtension.lowercased() {
        case "spc", "nsf", "nsfe":
            let data = try stage(url, limit: SPCDecoder.maximumFileSize)
            let candidates = try prepare(data, name: url.lastPathComponent, collection: nil)
            return try commit(candidates, issues: [])
        case "zip":
            let archive = try ZIPTracks(data: stage(url, limit: limits.archiveBytes), limits: limits)
            let collection = Self.displayName(url.deletingPathExtension().lastPathComponent)
            return try importEntries(archive.tracks, collection: collection, issues: archive.issues)
        default:
            throw ImportError.unsupportedFile
        }
    }

    /// Seeds the user-supplied folder once. The same validator and persistence path handle every SPC.
    public func seedIfNeeded(from folder: URL) throws {
        let marker = root.appending(path: "SuperMarioWorld.seeded")
        guard !FileManager.default.fileExists(atPath: marker.path) else { return }
        let urls = try FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
        )
        let entries = try urls
            .filter { $0.pathExtension.lowercased() == "spc" }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .map { ZIPTracks.Entry(name: $0.lastPathComponent, data: try Data(contentsOf: $0)) }
        let result = try importEntries(entries, collection: folder.lastPathComponent, issues: [])
        guard result.issues.isEmpty else { throw ImportError.noTracks(result.issues) }
        try Data().write(to: marker, options: .atomic)
    }

    private struct Candidate {
        let track: Track
        let data: Data
    }

    private func makeContext() throws -> ModelContext {
        if let container { return ModelContext(container) }
        let files = FileManager.default
        try files.createDirectory(at: media, withIntermediateDirectories: true)
        if files.fileExists(atPath: staging.path) {
            try files.removeItem(at: staging)
        }
        let schema = Schema(versionedSchema: CatalogLibrarySchema.self)
        let config = ModelConfiguration(schema: schema, url: root.appending(path: "Library.store"))
        let opened = try ModelContainer(for: schema, migrationPlan: LibraryMigrations.self, configurations: [config])
        let context = ModelContext(opened)
        let known = Set(try context.fetch(FetchDescriptor<TrackRecord>()).map { $0.track.storageName })
        let trash = root.appending(path: "PendingRemoval", directoryHint: .isDirectory)
        if files.fileExists(atPath: trash.path) {
            for item in try files.contentsOfDirectory(at: trash, includingPropertiesForKeys: nil) {
                let original = media.appending(path: item.lastPathComponent)
                if known.contains(item.lastPathComponent), !files.fileExists(atPath: original.path) {
                    try files.moveItem(at: item, to: original)
                } else {
                    try files.removeItem(at: item)
                }
            }
        }
        // A process interrupted between copying and saving may leave an unreferenced SPC.
        for url in try files.contentsOfDirectory(at: media, includingPropertiesForKeys: nil) {
            if ["spc", "nsf", "nsfe"].contains(url.pathExtension), !known.contains(url.lastPathComponent) {
                try files.removeItem(at: url)
            }
        }
        container = opened
        return context
    }

    private func importEntries(
        _ entries: [ZIPTracks.Entry], collection: String, issues: [String], catalogID: String? = nil
    ) throws -> ImportReport {
        var candidates: [Candidate] = []
        var issues = issues
        for entry in entries {
            do {
                candidates.append(contentsOf: try prepare(entry.data, name: entry.name, collection: collection))
            } catch {
                issues.append("\(Self.displayName(entry.name)) — \(error.localizedDescription)")
            }
        }
        guard !candidates.isEmpty else { throw ImportError.noTracks(issues) }
        return try commit(candidates, issues: issues, catalogID: catalogID)
    }

    private func prepare(_ data: Data, name: String, collection: String?) throws -> [Candidate] {
        let first = try SPCDecoder(data: data)
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let ext = (name as NSString).pathExtension.lowercased()
        let isNES = ext == "nsf" || ext == "nsfe"
        let signatureMatches = (ext == "spc" && data.starts(with: Data("SNES-SPC700 Sound File Data".utf8)))
            || (ext == "nsf" && data.starts(with: [0x4e, 0x45, 0x53, 0x4d, 0x1a]))
            || (ext == "nsfe" && data.starts(with: Data("NSFE".utf8)))
        guard signatureMatches else { throw SPCError.invalidFile }
        return try (0..<first.trackCount).map { index in
            let decoder = index == 0 ? first : try SPCDecoder(data: data, trackIndex: index)
            var probe = [Int16](repeating: 0, count: 512)
            try probe.withUnsafeMutableBufferPointer { try decoder.render(into: $0) }
            let fallback = Self.displayName((name as NSString).deletingPathExtension)
            let title = decoder.title ?? (isNES ? "Faixa \(index + 1)" : fallback)
            let track = Track(id: isNES ? digest + "-\(index)" : digest,
                title: title, game: decoder.game ?? collection ?? "Sem jogo identificado",
                collection: collection, sourceName: Self.displayName(name))
            return Candidate(track: track, data: data)
        }
    }

    private func catalogRecord(_ id: String, in context: ModelContext) throws -> CatalogRecord? {
        try context.fetch(FetchDescriptor<CatalogRecord>(predicate: #Predicate { $0.externalID == id })).first
    }

    private func commit(
        _ candidates: [Candidate], issues: [String], catalogID: String? = nil
    ) throws -> ImportReport {
        let context = try makeContext()
        context.autosaveEnabled = false
        let existingRecords = try context.fetch(FetchDescriptor<TrackRecord>())
        var known = Set(existingRecords.map(\.digest))
        var knownFiles = Set(existingRecords.map { $0.track.storageName })
        var newFiles: [URL] = []
        var added = 0
        var duplicates = 0
        do {
            for candidate in candidates {
                let file = mediaURL(for: candidate.track)
                if known.insert(candidate.track.id).inserted {
                    if knownFiles.insert(candidate.track.storageName).inserted || !FileManager.default.fileExists(atPath: file.path) {
                        try candidate.data.write(to: file, options: .atomic)
                        newFiles.append(file)
                    }
                    context.insert(TrackRecord(candidate.track))
                    added += 1
                } else if !FileManager.default.fileExists(atPath: file.path) {
                    try candidate.data.write(to: file, options: .atomic)
                    added += 1
                } else {
                    duplicates += 1
                }
            }
            if let catalogID {
                let trackIDs = Set(candidates.map(\.track.id)).sorted()
                if let record = try catalogRecord(catalogID, in: context) {
                    record.trackIDs = trackIDs
                    record.issues = issues
                } else {
                    context.insert(CatalogRecord(externalID: catalogID, trackIDs: trackIDs, issues: issues))
                }
            }
            try context.save()
        } catch {
            context.rollback()
            for file in newFiles {
                try? FileManager.default.removeItem(at: file)
            }
            throw error
        }
        return ImportReport(added: added, duplicates: duplicates, issues: issues)
    }

    private func stage(_ source: URL, limit: Int) throws -> Data {
        let granted = source.startAccessingSecurityScopedResource()
        defer { if granted { source.stopAccessingSecurityScopedResource() } }

        let files = FileManager.default
        let folder = staging.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: folder) }
        let staged = folder.appending(path: "Import")
        var coordinationError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &coordinationError) { url in
            do {
                try Self.copy(url, to: staged, limit: limit)
            } catch {
                copyError = error
            }
        }
        if let coordinationError { throw coordinationError }
        if let copyError { throw copyError }
        return try Data(contentsOf: staged)
    }

    private static func copy(_ source: URL, to staged: URL, limit: Int) throws {
        let values = try source.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else { throw ImportError.unsupportedFile }
        guard values.fileSize.map({ $0 <= limit }) ?? true else { throw ImportError.limitExceeded }
        guard FileManager.default.createFile(atPath: staged.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        let output = try FileHandle(forWritingTo: staged)
        defer { try? output.close() }
        var remaining = limit
        while let block = try input.read(upToCount: min(64 * 1_024, remaining + 1)), !block.isEmpty {
            guard block.count <= remaining else { throw ImportError.limitExceeded }
            try output.write(contentsOf: block)
            remaining -= block.count
        }
    }

    private static func displayName(_ name: String) -> String {
        String(name.components(separatedBy: .controlCharacters).joined().prefix(160))
    }
}
