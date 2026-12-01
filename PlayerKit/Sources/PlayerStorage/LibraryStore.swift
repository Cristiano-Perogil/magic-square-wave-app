import CryptoKit
import Foundation
import PlayerDomain
import MediaDecoder
import SwiftData

public typealias NormalizeTrackTitles = @Sendable (TrackTitleInput) async throws -> [String: String]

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

enum AlbumLibrarySchema: VersionedSchema {
    static var versionIdentifier: Schema.Version { .init(1, 2, 0) }
    static var models: [any PersistentModel.Type] {
        [LibrarySchema.TrackRecord.self, CatalogLibrarySchema.CatalogRecord.self, ExcludedTracks.self]
    }

    @Model
    final class ExcludedTracks {
        @Attribute(.unique) var externalID: String
        var trackIDs: [String]

        init(externalID: String, trackIDs: [String]) {
            self.externalID = externalID
            self.trackIDs = trackIDs
        }
    }
}

enum RestorationLibrarySchema: VersionedSchema {
    static var versionIdentifier: Schema.Version { .init(1, 3, 0) }
    static var models: [any PersistentModel.Type] { AlbumLibrarySchema.models + [CatalogTrackHistory.self] }

    @Model
    final class CatalogTrackHistory {
        @Attribute(.unique) var albumID: String
        var data: Data

        init(albumID: String, data: Data) {
            self.albumID = albumID
            self.data = data
        }
    }
}

enum LibraryMigrations: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [LibrarySchema.self, CatalogLibrarySchema.self, AlbumLibrarySchema.self, RestorationLibrarySchema.self]
    }

    static var stages: [MigrationStage] {
        [
            .lightweight(fromVersion: LibrarySchema.self, toVersion: CatalogLibrarySchema.self),
            .lightweight(fromVersion: CatalogLibrarySchema.self, toVersion: AlbumLibrarySchema.self),
            .lightweight(fromVersion: AlbumLibrarySchema.self, toVersion: RestorationLibrarySchema.self),
        ]
    }
}

public struct LibraryArtworkAlbum: Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let alternativeTitle: String?
    public let releaseDate: String?
    public let platform: String
    public let metadata: AlbumMetadata?
    public let trackIDs: Set<String>
    public let trackAliases: [String: String]
    public let imageURL: URL?
}

public struct CatalogLibraryStatus: Sendable {
    public let revision: Int
    public let albums: [String: [String]]
    public let restorableAlbums: Set<String>

    public init(revision: Int, albums: [String: [String]], restorableAlbums: Set<String> = []) {
        self.revision = revision
        self.albums = albums
        self.restorableAlbums = restorableAlbums
    }
}

public struct LibrarySnapshot: Sendable {
    public let revision: Int
    public let tracks: [Track]
    public let metadata: [String: AlbumMetadata]
    public let artworkAlbums: [LibraryArtworkAlbum]
}

public enum InstalledTitleNormalization: Equatable, Sendable {
    case updated(Int), unchanged, unavailable
}

public actor LibraryStore {
    private typealias TrackRecord = LibrarySchema.TrackRecord
    private typealias CatalogRecord = CatalogLibrarySchema.CatalogRecord
    private typealias ExcludedTracks = AlbumLibrarySchema.ExcludedTracks
    private typealias CatalogTrackHistory = RestorationLibrarySchema.CatalogTrackHistory

    private let root: URL
    private var media: URL { root.appending(path: "Tracks", directoryHint: .isDirectory) }
    private var staging: URL { root.appending(path: "Staging", directoryHint: .isDirectory) }
    private var artwork: URL { root.appending(path: "Artwork", directoryHint: .isDirectory) }
    private var container: ModelContainer?
    private var revision = 0

    public init(root: URL = .applicationSupportDirectory.appending(path: "MagicSquareWaves")) {
        self.root = root
    }

    public func tracks() throws -> [Track] {
        let records = try makeContext().fetch(FetchDescriptor<TrackRecord>())
        return records.map(\.track).filter { FileManager.default.fileExists(atPath: mediaURL(for: $0).path) }
    }

    public func snapshot() throws -> LibrarySnapshot {
        let tracks = try tracks()
        let albums = try artworkAlbums(for: tracks)
        return LibrarySnapshot(
            revision: revision, tracks: tracks, metadata: metadataByTrackID(in: albums), artworkAlbums: albums
        )
    }

    public func remove(albumID: String, trackID: String? = nil) throws {
        let context = try makeContext()
        context.autosaveEnabled = false
        let tracks = try tracks()
        let albums = try artworkAlbums(for: tracks, in: context)
        guard let album = albums.first(where: { $0.id == albumID }) else { return }
        let ids = trackID.map { album.trackIDs.intersection([$0]) } ?? album.trackIDs
        guard !ids.isEmpty else { return }

        let otherReferences = albums.filter { $0.id != albumID }.flatMap(\.trackIDs)
        var metadataFiles: [URL] = []
        if album.trackIDs == ids {
            metadataFiles.append(relationshipURL(for: albumID))
        }
        if let record = try context.fetch(FetchDescriptor<CatalogRecord>())
            .first(where: { Self.digest($0.externalID) == albumID }) {
            let exclusions = try exclusions(in: context)
            if album.trackIDs == ids {
                metadataFiles.append(try delete(record, exclusions: exclusions, in: context))
            } else {
                try rememberCatalogTracks(tracks.filter { album.trackIDs.contains($0.id) }, albumID: albumID, in: context)
                // Keep the archive's expected membership so the catalog can restore a partial album.
                let excluded = exclusions[record.externalID]
                let excludedIDs = Set(excluded?.trackIDs ?? []).union(ids).sorted()
                if let excluded {
                    excluded.trackIDs = excludedIDs
                } else {
                    context.insert(ExcludedTracks(externalID: record.externalID, trackIDs: excludedIDs))
                }
            }
        } else if album.trackIDs == ids {
            metadataFiles.append(albumMetadataURL(albumID: albumID))
        }
        try removeTracks(ids: ids.subtracting(otherReferences), metadataFiles: metadataFiles, in: context)
    }

    public func removeTracks(ids: Set<String>) throws {
        let context = try makeContext()
        context.autosaveEnabled = false
        try removeTracks(ids: ids, in: context)
    }

    private func removeTracks(ids: Set<String>, metadataFiles: [URL] = [], in context: ModelContext) throws {
        let records = try context.fetch(FetchDescriptor<TrackRecord>())
        let removed = records.filter { ids.contains($0.digest) }
        guard !removed.isEmpty || context.hasChanges else { return }
        let remaining = records.filter { !ids.contains($0.digest) }
        let remainingFiles = Set(remaining.map { $0.track.storageName })
        let remainingTrackIDs = Set(remaining.map(\.digest))
        let files = Set(removed.map { $0.track.storageName }).subtracting(remainingFiles)
        let trash = root.appending(path: "PendingRemoval", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        var moved: [(URL, URL)] = []
        var metadataFiles = metadataFiles
        do {
            for name in files {
                let source = media.appending(path: name)
                guard FileManager.default.fileExists(atPath: source.path) else { continue }
                let destination = trash.appending(path: name)
                try FileManager.default.moveItem(at: source, to: destination)
                moved.append((source, destination))
            }
            for record in removed { context.delete(record) }
            let exclusions = try exclusions(in: context)
            for record in try context.fetch(FetchDescriptor<CatalogRecord>()) {
                let albumIDs = Set(record.trackIDs).subtracting(exclusions[record.externalID]?.trackIDs ?? [])
                if !albumIDs.isDisjoint(with: ids), albumIDs.isDisjoint(with: remainingTrackIDs) {
                    metadataFiles.append(try delete(record, exclusions: exclusions, in: context))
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
        revision += 1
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
        let relationships = root.appending(path: "TrackRelationships", directoryHint: .isDirectory)
        if FileManager.default.fileExists(atPath: relationships.path) {
            let retained = Set(try artworkAlbums(for: tracks()).map { Self.digest($0.id) })
            for file in try FileManager.default.contentsOfDirectory(at: relationships, includingPropertiesForKeys: nil)
                where file.pathExtension == "json" && !retained.contains(file.deletingPathExtension().lastPathComponent) {
                try FileManager.default.removeItem(at: file)
            }
        }
    }

    public func mediaURL(for track: Track) -> URL {
        media.appending(path: track.storageName, directoryHint: .notDirectory)
    }

    private func relationshipURL(for albumID: String) -> URL {
        root.appending(path: "TrackRelationships").appending(path: Self.digest(albumID) + ".json")
    }

    public func trackRelationships(for albumID: String) throws -> [String: String] {
        let url = relationshipURL(for: albumID)
        guard FileManager.default.fileExists(atPath: url.path) else { return [:] }
        let relationships = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: url))
        let aliases = try trackHistory(for: albumID, in: makeContext()).1.aliases
        return relationships.mapValues { aliases[$0] ?? $0 }
    }

    public func saveTrackRelationship(albumID: String, key: String, trackID: String) throws {
        let albums = try snapshot().artworkAlbums
        guard albums.contains(where: { $0.id == albumID && $0.trackIDs.contains(trackID) }) else {
            throw CocoaError(.fileNoSuchFile)
        }
        var relationships = try trackRelationships(for: albumID)
        relationships[key] = trackID
        let url = relationshipURL(for: albumID)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(relationships).write(to: url, options: .atomic)
    }

    public static func archiveByteLimit(profile: ArchiveProfile = .standard) throws -> Int {
        try ImportPolicies.load()[profile].archiveBytes
    }

    public func importCatalogArchive(
        _ url: URL, id: String, title: String, metadata: AlbumMetadata? = nil, profile: ArchiveProfile? = nil,
        normalize: NormalizeTrackTitles? = nil
    ) async throws -> ImportReport {
        let policies = try ImportPolicies.load()
        let staged = try stageFile(url, limit: Self.archiveLimit(policies, profile: profile))
        defer { clearStagedFile(staged) }

        let archive = try prepareArchive(
            staged, collection: Self.displayName(title), policies: policies, profile: profile, readPlaylists: normalize != nil
        )
        let tracks = archive.candidates.map(\.track)
        var names: [String: String] = [:]
        var normalizationFailed = false
        if let normalize {
            do {
                let embeddedIDs = Set(archive.candidates.filter(\.hasEmbeddedTitle).map(\.track.id))
                names = try await normalize(.init(tracks: tracks, embeddedTitleTrackIDs: embeddedIDs, playlists: archive.playlists))
                try Task.checkCancellation()
                normalizationFailed = names.isEmpty
            } catch {
                try Task.checkCancellation()
                normalizationFailed = true
            }
        }

        let report = try commit(archive.candidates, issues: archive.issues, catalogID: id)
        var issues = report.issues
        if let metadata {
            do {
                let membership = try catalogRecord(id, in: makeContext())?.trackIDs ?? tracks.map(\.id)
                try saveAlbumMetadata(metadata, titles: names, trackIDs: Set(membership), albumID: Self.digest(id))
            } catch {
                issues.append("Não foi possível salvar os metadados do álbum.")
                if let context = try? makeContext(), let record = try? catalogRecord(id, in: context) {
                    record.issues = issues
                    try? context.save()
                }
                normalizationFailed = normalizationFailed || !names.isEmpty
            }
        }
        return ImportReport(added: report.added, duplicates: report.duplicates, issues: issues,
                            titleNormalizationFailed: normalizationFailed)
    }

    public func metadataByTrackID() throws -> [String: AlbumMetadata] {
        try metadataByTrackID(in: artworkAlbums(for: tracks()))
    }

    private func metadataByTrackID(in albums: [LibraryArtworkAlbum]) -> [String: AlbumMetadata] {
        var result: [String: AlbumMetadata] = [:]
        for album in albums {
            guard let metadata = album.metadata else { continue }
            for id in album.trackIDs where result[id] == nil {
                result[id] = metadata
            }
        }
        return result
    }

    public func artworkAlbums(for tracks: [Track]) throws -> [LibraryArtworkAlbum] {
        try artworkAlbums(for: tracks, in: makeContext())
    }

    private func artworkAlbums(for tracks: [Track], in context: ModelContext) throws -> [LibraryArtworkAlbum] {
        let tracksByID = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, $0) })
        var unassigned = tracksByID
        let exclusions = try exclusions(in: context)
        let records = try context.fetch(FetchDescriptor<CatalogRecord>(sortBy: [SortDescriptor(\.externalID)]))
        let histories = try context.fetch(FetchDescriptor<CatalogTrackHistory>())
        let aliases = Dictionary(uniqueKeysWithValues: histories.map { ($0.albumID, TrackHistory.decode($0.data).aliases) })
        var albums: [LibraryArtworkAlbum] = []
        for record in records {
            let excluded = Set(exclusions[record.externalID]?.trackIDs ?? [])
            let members = record.trackIDs.compactMap { id -> Track? in
                unassigned.removeValue(forKey: id)
                return excluded.contains(id) ? nil : tracksByID[id]
            }
            guard let track = members.first else { continue }
            let id = Self.digest(record.externalID)
            albums.append(artworkAlbum(id: id, title: track.game, tracks: members, aliases: aliases[id] ?? [:]))
        }
        for (identity, members) in Dictionary(grouping: unassigned.values, by: Self.localArtworkIdentity) {
            guard let track = members.first else { continue }
            albums.append(artworkAlbum(id: Self.digest(identity), title: track.game, tracks: members))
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

    private func artworkAlbum(id: String, title: String, tracks: [Track], aliases: [String: String] = [:]) -> LibraryArtworkAlbum {
        let metadata = albumMetadata(albumID: id)
        let url = artwork.appending(path: id + ".jpg")
        let platform = tracks.first?.format.platform ?? PlayableFormat.spc.platform
        return LibraryArtworkAlbum(
            id: id, title: metadata?.title ?? title, alternativeTitle: metadata?.alternativeTitle,
            releaseDate: metadata?.releaseDate, platform: metadata?.platform ?? platform,
            metadata: metadata, trackIDs: Set(tracks.map(\.id)), trackAliases: aliases,
            imageURL: FileManager.default.fileExists(atPath: url.path) ? url : nil
        )
    }

    private func albumMetadata(albumID: String) -> AlbumMetadata? {
        guard let data = try? Data(contentsOf: albumMetadataURL(albumID: albumID)) else { return nil }
        return try? JSONDecoder().decode(AlbumMetadata.self, from: data)
    }

    private func albumMetadataURL(albumID: String) -> URL {
        root.appending(path: "AlbumMetadata").appending(path: albumID + ".json")
    }

    private static func localArtworkIdentity(_ track: Track) -> String {
        let platform = track.format.platformKey
        let parts = [platform, track.game, track.collection ?? ""]
        return "local:" + parts.map { "\($0.utf8.count):\($0)" }.joined()
    }

    public nonisolated static func albumID(forCatalogKey id: String) -> String {
        digest(id)
    }

    private nonisolated static func digest(_ id: String) -> String {
        SHA256.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    public func catalogAlbums() throws -> [String: [String]] {
        try catalogStatus().albums
    }

    public func catalogStatus() throws -> CatalogLibraryStatus {
        let context = try makeContext()
        let present = Set(try tracks().map(\.id))
        let records = try context.fetch(FetchDescriptor<CatalogRecord>())
        let exclusions = try exclusions(in: context)
        var albums: [String: [String]] = [:]
        var restorable: Set<String> = []
        for record in records {
            let available = present.intersection(record.trackIDs).subtracting(exclusions[record.externalID]?.trackIDs ?? [])
            guard !available.isEmpty else { continue }
            if available.count == record.trackIDs.count {
                albums[record.externalID] = record.issues
            }
            if available.count < record.trackIDs.count || !CatalogRestoration.legacyMissingASTNames(in: record.issues).isEmpty {
                restorable.insert(record.externalID)
            }
        }
        return CatalogLibraryStatus(revision: revision, albums: albums, restorableAlbums: restorable)
    }

    @discardableResult
    public func linkCatalogAlbum(_ id: String, toLocalCollection collection: String) throws -> Bool {
        let context = try makeContext()
        guard try catalogRecord(id, in: context) == nil else { return false }
        let claimed = Set(try context.fetch(FetchDescriptor<CatalogRecord>()).flatMap(\.trackIDs))
        let descriptor = FetchDescriptor<TrackRecord>(predicate: #Predicate { $0.collection == collection })
        let tracks = try context.fetch(descriptor).filter {
            !claimed.contains($0.digest) && FileManager.default.fileExists(atPath: mediaURL(for: $0.track).path)
        }.map(\.track)
        guard !tracks.isEmpty else { return false }
        try rememberCatalogTracks(tracks, albumID: Self.digest(id), in: context)
        context.insert(CatalogRecord(externalID: id, trackIDs: tracks.map(\.id), issues: []))
        try context.save()
        revision += 1
        return true
    }

    public func importFile(_ url: URL) throws -> ImportReport {
        let ext = url.pathExtension.lowercased()
        if let archive = AudioArchiveFormat(rawValue: ext) {
            let collection = Self.displayName(url.deletingPathExtension().lastPathComponent)
            return try importArchive(url, format: archive, collection: collection)
        }
        guard let format = PlayableFormat(rawValue: ext) else { throw ImportError.unsupportedFile }
        let limit = format.portableSoundVersion == nil ? MediaDecoder.maximumFileSize(for: format)
            : PortableSoundSet.maximumInputSize
        return try withStagedFile(url, limit: limit) { staged in
            let data = try Data(contentsOf: staged, options: .alwaysMapped)
            let candidates = try prepare(data, file: staged, name: url.lastPathComponent, collection: nil)
            return try commit(candidates, issues: [])
        }
    }

    /// Seeds the user-supplied folder once. The same validator and persistence path handle every SPC.
    public func seedIfNeeded(from folder: URL) throws {
        let marker = root.appending(path: "SuperMarioWorld.seeded")
        guard !FileManager.default.fileExists(atPath: marker.path) else { return }
        let urls = try FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
        )
        let entries = urls.filter { $0.pathExtension.lowercased() == "spc" }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        var candidates: [Candidate] = []
        var issues: [String] = []
        for file in entries {
            let data = try Data(contentsOf: file, options: .alwaysMapped)
            do {
                candidates += try prepare(data, file: file, name: file.lastPathComponent, collection: folder.lastPathComponent)
            } catch {
                issues.append("\(Self.displayName(file.lastPathComponent)) — \(error.localizedDescription)")
            }
        }
        guard !candidates.isEmpty else { throw ImportError.noTracks(issues) }
        let result = try commit(candidates, issues: issues)
        guard result.issues.isEmpty else { throw ImportError.noTracks(result.issues) }
        try Data().write(to: marker, options: .atomic)
    }

    private struct Candidate {
        let track: Track
        let file: URL
        let hasEmbeddedTitle: Bool
    }

    private func makeContext() throws -> ModelContext {
        if let container { return ModelContext(container) }
        let files = FileManager.default
        try files.createDirectory(at: media, withIntermediateDirectories: true)
        if files.fileExists(atPath: staging.path) {
            try files.removeItem(at: staging)
        }
        let schema = Schema(versionedSchema: RestorationLibrarySchema.self)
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
            if PlayableFormat(rawValue: url.pathExtension) != nil, !known.contains(url.lastPathComponent) {
                try files.removeItem(at: url)
            }
        }
        container = opened
        return context
    }

    private struct PreparedArchive {
        let candidates: [Candidate]
        let issues: [String]
        let playlists: [Data]
    }

    private static func archiveLimit(_ policies: ImportPolicies, profile: ArchiveProfile?) -> Int {
        profile.map { policies[$0].archiveBytes } ?? max(policies.standard.archiveBytes, policies.wii.archiveBytes)
    }

    private func importArchive(_ url: URL, format: AudioArchiveFormat, collection: String) throws -> ImportReport {
        let policies = try ImportPolicies.load()
        return try withStagedFile(url, limit: Self.archiveLimit(policies, profile: nil)) { staged in
            let archive = try prepareArchive(staged, collection: collection, policies: policies, profile: nil, format: format)
            return try commit(archive.candidates, issues: archive.issues)
        }
    }

    private func prepareArchive(
        _ staged: URL, collection: String, policies: ImportPolicies, profile: ArchiveProfile?,
        format: AudioArchiveFormat = .zip, readPlaylists: Bool = false
    ) throws -> PreparedArchive {
        let folder = staged.deletingLastPathComponent()
        var candidates: [Candidate] = []
        var trackIssues: [String] = []
        var playlists: [Data] = []
        var soundFiles: [UInt8: [String: Data]] = [:]
        let acceptPlaylist: ((Data) -> Void)? = readPlaylists ? { playlists.append($0) } : nil
        let archiveIssues = try ArchiveTracks(staged, format: format, policies: policies, profile: profile).read(
            playlist: acceptPlaylist,
            portableSound: { path, data, version in soundFiles[version, default: [:]][path] = data }
        ) { name, data in
            let file = folder.appending(path: UUID().uuidString)
            let tracks: [Candidate]
            do {
                tracks = try prepare(data, file: file, name: name, collection: collection)
            } catch {
                trackIssues.append("\(Self.displayName(name)) — \(error.localizedDescription)")
                return
            }
            try data.write(to: file)
            candidates += tracks
        }
        for (version, members) in soundFiles {
            let set = try PortableSoundSet(members: members, version: version)
            let file = folder.appending(path: UUID().uuidString)
            let prepared = try prepare(set, file: file, collection: collection, issues: &trackIssues)
            candidates += prepared
        }
        let issues = archiveIssues + trackIssues
        guard !candidates.isEmpty else { throw ImportError.noTracks(issues) }
        return PreparedArchive(candidates: candidates, issues: issues, playlists: playlists)
    }

    private func prepare(_ data: Data, file: URL, name: String, collection: String?) throws -> [Candidate] {
        let filename = name as NSString
        guard let format = PlayableFormat(rawValue: filename.pathExtension.lowercased()) else {
            throw ImportError.unsupportedFile
        }
        let first = try MediaDecoder.open(data, as: format)
        guard format.portableSoundVersion == nil || first.trackCount == 1 else { throw MediaDecodeError.invalidFile }
        let digest = Self.mediaDigest(data)
        return try (0..<first.trackCount).map { index in
            let decoder = index == 0 ? first : try MediaDecoder.open(data, as: format, trackIndex: index)
            return try Self.prepareTrack(decoder, file: file, name: name, collection: collection, digest: digest, index: index)
        }
    }

    private func prepare(
        _ set: PortableSoundSet, file: URL, collection: String, issues: inout [String]
    ) throws -> [Candidate] {
        var shared: (data: Data, digest: String)?
        var candidates: [Candidate] = []
        for (index, path) in set.trackPaths.enumerated() {
            let name = (path as NSString).lastPathComponent
            var standaloneFile: (url: URL, data: Data)?
            do {
                if let data = try set.standaloneTrack(at: index) {
                    let ownFile = file.deletingLastPathComponent().appending(path: UUID().uuidString)
                    let tracks = try prepare(data, file: ownFile, name: name, collection: collection)
                    standaloneFile = (ownFile, data)
                    candidates += tracks
                } else {
                    let decoder = try MediaDecoder.open(set, trackIndex: index)
                    if shared == nil {
                        let data = set.encoded()
                        shared = (data, Self.mediaDigest(data))
                    }
                    if let shared {
                        candidates.append(try Self.prepareTrack(
                            decoder, file: file, name: name, collection: collection, digest: shared.digest, index: index
                        ))
                    }
                }
            } catch {
                issues.append("\(Self.displayName(name)) — \(error.localizedDescription)")
            }
            if let standaloneFile { try standaloneFile.data.write(to: standaloneFile.url) }
        }
        if let shared, candidates.contains(where: { $0.file == file }) { try shared.data.write(to: file) }
        return candidates
    }

    private static func mediaDigest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func prepareTrack(
        _ decoder: any StereoDecoder, file: URL, name: String, collection: String?, digest: String, index: Int
    ) throws -> Candidate {
        let filename = name as NSString
        guard let format = PlayableFormat(rawValue: filename.pathExtension.lowercased()) else {
            throw ImportError.unsupportedFile
        }
        var probe = [Int16](repeating: 0, count: 512)
        let frames = try probe.withUnsafeMutableBufferPointer { try decoder.renderFrames(into: $0) }
        guard frames > 0 else { throw MediaDecodeError.decodeFailed }
        let fallback = Self.displayName(filename.deletingPathExtension)
        let ext = "." + filename.pathExtension
        let sourceName = String(fallback.prefix(160 - ext.count)) + ext
        let title = decoder.title ?? (format.containsSubtracks ? "Faixa \(index + 1)" : fallback)
        let track = Track(id: format.usesStorageIndex ? digest + "-\(index)" : digest, title: title,
                          game: decoder.game ?? collection ?? "Sem jogo identificado", collection: collection,
                          sourceName: sourceName)
        return Candidate(track: track, file: file, hasEmbeddedTitle: decoder.title != nil)
    }

    private func catalogRecord(_ id: String, in context: ModelContext) throws -> CatalogRecord? {
        try context.fetch(FetchDescriptor<CatalogRecord>(predicate: #Predicate { $0.externalID == id })).first
    }

    private func exclusions(in context: ModelContext) throws -> [String: ExcludedTracks] {
        Dictionary(uniqueKeysWithValues: try context.fetch(FetchDescriptor<ExcludedTracks>()).map { ($0.externalID, $0) })
    }

    private func delete(_ record: CatalogRecord, exclusions: [String: ExcludedTracks], in context: ModelContext) throws -> URL {
        let id = record.externalID
        let albumID = Self.digest(id)
        if let excluded = exclusions[id] { context.delete(excluded) }
        if let history = try trackHistory(for: albumID, in: context).0 { context.delete(history) }
        context.delete(record)
        return albumMetadataURL(albumID: albumID)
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
            if let catalogID {
                try saveCatalogMembership(catalogID, candidates: candidates, issues: issues, in: context)
            }
            for candidate in candidates {
                let file = mediaURL(for: candidate.track)
                if known.insert(candidate.track.id).inserted {
                    if knownFiles.insert(candidate.track.storageName).inserted || !FileManager.default.fileExists(atPath: file.path) {
                        try Data(contentsOf: candidate.file, options: .alwaysMapped).write(to: file, options: .atomic)
                        newFiles.append(file)
                    }
                    context.insert(TrackRecord(candidate.track))
                    added += 1
                } else if !FileManager.default.fileExists(atPath: file.path) {
                    try Data(contentsOf: candidate.file, options: .alwaysMapped).write(to: file, options: .atomic)
                    newFiles.append(file)
                    added += 1
                } else {
                    duplicates += 1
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
        revision += 1
        return ImportReport(added: added, duplicates: duplicates, issues: issues)
    }

    private func withStagedFile<T>(_ source: URL, limit: Int, body: (URL) throws -> T) throws -> T {
        let staged = try stageFile(source, limit: limit)
        defer { clearStagedFile(staged) }
        return try body(staged)
    }

    private func stageFile(_ source: URL, limit: Int) throws -> URL {
        // Opening the store clears staging left by a previous process.
        if container == nil { _ = try makeContext() }
        let granted = source.startAccessingSecurityScopedResource()
        defer { if granted { source.stopAccessingSecurityScopedResource() } }

        let files = FileManager.default
        let folder = staging.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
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
        if let error = coordinationError ?? copyError {
            clearStagedFile(staged)
            throw error
        }
        return staged
    }

    private func clearStagedFile(_ staged: URL) {
        try? FileManager.default.removeItem(at: staged.deletingLastPathComponent())
    }

    private static func copy(_ source: URL, to staged: URL, limit: Int) throws {
        let values = try source.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else { throw ImportError.unsupportedFile }
        guard values.fileSize.map({ $0 <= limit }) ?? true else { throw ImportError.limitExceeded }
        try ArchiveDiskSpace.require(Int64(values.fileSize ?? 1), at: staged.deletingLastPathComponent())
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

extension LibraryStore {
    private struct TrackHistory: Codable {
        var names: [String: String] = [:]
        var aliases: [String: String] = [:]

        static func decode(_ data: Data) -> Self {
            (try? JSONDecoder().decode(Self.self, from: data)) ?? Self()
        }
    }

    private func trackHistory(for albumID: String, in context: ModelContext) throws -> (CatalogTrackHistory?, TrackHistory) {
        let descriptor = FetchDescriptor<CatalogTrackHistory>(predicate: #Predicate { $0.albumID == albumID })
        let record = try context.fetch(descriptor).first
        return (record, record.map { TrackHistory.decode($0.data) } ?? TrackHistory())
    }

    private func saveTrackHistory(
        _ history: TrackHistory, for albumID: String, record: CatalogTrackHistory?, in context: ModelContext
    ) throws {
        let data = try JSONEncoder().encode(history)
        if let record {
            record.data = data
        } else {
            context.insert(CatalogTrackHistory(albumID: albumID, data: data))
        }
    }

    private func rememberCatalogTracks(_ tracks: [Track], albumID: String, in context: ModelContext) throws {
        let (record, prior) = try trackHistory(for: albumID, in: context)
        var history = prior
        for track in tracks where history.names[track.id] == nil {
            history.names[track.id] = track.sourceName
        }
        try saveTrackHistory(history, for: albumID, record: record, in: context)
    }

    private func saveCatalogMembership(
        _ id: String, candidates: [Candidate], issues: [String], in context: ModelContext
    ) throws {
        let tracks = candidates.map(\.track)
        let trackIDs = Set(tracks.map(\.id))
        let albumID = Self.digest(id)
        let (historyRecord, prior) = try trackHistory(for: albumID, in: context)
        var history = prior
        var membership = trackIDs
        if let record = try catalogRecord(id, in: context) {
            let expected = Set(record.trackIDs)
            let excluded = try exclusions(in: context)[id]
            if !trackIDs.isSuperset(of: expected) {
                let present = Set(try self.tracks().map(\.id)).subtracting(excluded?.trackIDs ?? [])
                let missing = expected.subtracting(trackIDs.union(present))
                let names = try context.fetch(FetchDescriptor<TrackRecord>())
                for item in names where expected.contains(item.digest) && history.names[item.digest] == nil {
                    history.names[item.digest] = item.sourceName
                }
                let replacements = try CatalogRestoration.replacements(
                    for: missing, expected: expected, knownNames: history.names, incoming: tracks
                )
                history.aliases = history.aliases.mapValues { replacements[$0] ?? $0 }
                history.aliases.merge(replacements) { _, replacement in replacement }
                membership.formUnion(expected.subtracting(replacements.keys))
            } else {
                membership.formUnion(expected)
            }
            let legacyNames = Set(CatalogRestoration.legacyMissingASTNames(in: record.issues))
            if !legacyNames.isEmpty {
                let incomingNames = Set(candidates.map {
                    $0.track.sourceName.precomposedStringWithCanonicalMapping.lowercased()
                })
                guard legacyNames.isSubset(of: incomingNames) else { throw ImportError.incompleteRestoration }
            }
            record.trackIDs = membership.sorted()
            record.issues = issues
            if let excluded { context.delete(excluded) }
        } else {
            context.insert(CatalogRecord(externalID: id, trackIDs: trackIDs.sorted(), issues: issues))
        }
        for track in tracks { history.names[track.id] = track.sourceName }
        history.names = history.names.filter { membership.contains($0.key) }
        history.aliases = history.aliases.filter { !membership.contains($0.key) && membership.contains($0.value) }
        try saveTrackHistory(history, for: albumID, record: historyRecord, in: context)
    }

    public func normalizeInstalledTitles(
        albumID: String, resolve: @Sendable (AlbumMetadata, TrackTitleInput) async throws -> [String: String]
    ) async throws -> InstalledTitleNormalization {
        let tracks = try tracks()
        guard let album = try artworkAlbums(for: tracks).first(where: { $0.id == albumID }) else { return .unavailable }
        let metadata = normalizationMetadata(for: album)
        let members = tracks.filter { album.trackIDs.contains($0.id) }
        var embeddedIDs: Set<String> = []
        let resolvedMembers = members.map { track in
            guard let title = MediaDecoder.embeddedTitle(in: mediaURL(for: track), trackIndex: track.trackIndex) else {
                return track
            }
            embeddedIDs.insert(track.id)
            return track.withTitle(title)
        }
        let titles = try await resolve(metadata, .init(tracks: resolvedMembers, embeddedTitleTrackIDs: embeddedIDs))
        try Task.checkCancellation()

        // Recheck membership after the network call. A deleted album or track may no longer accept titles.
        guard !titles.isEmpty,
              let current = try artworkAlbums(for: self.tracks()).first(where: { $0.id == albumID }) else {
            return .unavailable
        }
        let latest = normalizationMetadata(for: current)
        guard latest.title == metadata.title, latest.releaseDate == metadata.releaseDate,
              latest.platform == metadata.platform else { return .unavailable }
        let verified = titles.filter { current.trackIDs.contains($0.key) }
        guard !verified.isEmpty else { return .unavailable }
        let additions = verified.filter { latest.trackTitles?[$0.key] == nil }
        guard !additions.isEmpty else { return .unchanged }
        try saveAlbumMetadata(latest, titles: additions, trackIDs: current.trackIDs, albumID: albumID)
        revision += 1
        return .updated(additions.count)
    }

    private func normalizationMetadata(for album: LibraryArtworkAlbum) -> AlbumMetadata {
        album.metadata ?? AlbumMetadata(
            title: album.title, releaseDate: nil, manufacturer: nil, platform: album.platform
        )
    }

    private func saveAlbumMetadata(
        _ metadata: AlbumMetadata, titles: [String: String], trackIDs: Set<String>, albumID: String
    ) throws {
        let prior = albumMetadata(albumID: albumID)?.trackTitles ?? [:]
        let resolved = prior.merging(titles) { _, new in new }.filter { trackIDs.contains($0.key) }
        let updated = AlbumMetadata(
            title: metadata.title, releaseDate: metadata.releaseDate, manufacturer: metadata.manufacturer,
            platform: metadata.platform, alternativeTitle: metadata.alternativeTitle,
            trackTitles: resolved.isEmpty ? nil : resolved
        )
        let file = albumMetadataURL(albumID: albumID)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(updated).write(to: file, options: .atomic)
    }
}
