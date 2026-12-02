import CMiniz
import CryptoKit
import Foundation
import MediaDecoder
@testable import PlayerCatalog
import PlayerStorage
import PlayerDomain
import SPCDecoder
import Testing
import TrackMetadata

private let fixtures = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().appending(path: "Fixtures")
private let overworld = "Track A.spc"
private let logo = "Track B.spc"

@Test func seedAndReopenLocalLibrary() async throws {
    try await withLibrary { root, store in
        let collection = root.appending(path: "Test Collection")
        try FileManager.default.createDirectory(at: collection, withIntermediateDirectories: true)
        for name in [overworld, logo] {
            try fixture(name).write(to: collection.appending(path: name))
        }
        try await store.seedIfNeeded(from: collection)
        let tracks = try await store.tracks()
        #expect(tracks.count == 2)
        let track = try #require(tracks.first { $0.sourceName == overworld })
        #expect(track.game == "Test Game")
        #expect(track.collection == "Test Collection")
        let local = await store.mediaURL(for: track)
        #expect(try Data(contentsOf: local) == fixture(overworld))
        try await store.seedIfNeeded(from: collection)
        let reopened = LibraryStore(root: root.appending(path: "Library"))
        #expect(try await reopened.tracks().count == 2)
    }
}

@Test func importSPCFallsBackToFilenameAndDeduplicates() async throws {
    try await withLibrary { root, store in
        var data = Data(try fixture(overworld).prefix(0x10200))
        data.replaceSubrange(0x2e..<0x6e, with: repeatElement(UInt8(0), count: 64))
        let file = try write(data, named: "Minha faixa.spc", to: root)
        let added = try await store.importFile(file)
        let duplicate = try await store.importFile(file)
        let tracks = try await store.tracks()
        #expect(added.added == 1)
        #expect(duplicate.duplicates == 1)
        #expect(tracks.map(\.title) == ["Minha faixa"])
        #expect(tracks.map(\.game) == ["Sem jogo identificado"])
    }
}

@Test func importZIPKeepsValidTracksAndReportsPerTrackProblems() async throws {
    try await withLibrary { root, store in
        let payload = try zip([
            ("disc 1/" + overworld, fixture(overworld)),
            (logo, fixture(logo)),
            ("truncated.spc", Data("SNES-SPC700 Sound File Data".utf8)),
            ("future.nsf", Data([5, 6, 7])),
            ("readme.txt", Data()),
        ])
        let file = try write(payload, named: "Coleção.zip", to: root)
        let report = try await store.importFile(file)
        #expect(report.added == 2)
        #expect(report.issues.count == 2)
        #expect(report.issues.contains { $0.hasPrefix("truncated.spc") })
        #expect(report.issues.contains { $0.hasPrefix("future.nsf") })
        let tracks = try await store.tracks()
        #expect(tracks.map(\.collection) == ["Coleção", "Coleção"])
        #expect(try await store.importFile(file).duplicates == 2)

        let catalogID = "zophar:/music/nintendo-snes-spc/collection"
        let metadata = AlbumMetadata(title: "Coleção", releaseDate: "1990", manufacturer: "Nintendo", platform: "Super Nintendo")
        let linked = try await store.importCatalogArchive(file, id: catalogID, title: "Coleção do catálogo", metadata: metadata)
        #expect(linked.duplicates == 2)
        #expect(linked.issues == report.issues)
        let reopened = LibraryStore(root: root.appending(path: "Library"))
        #expect(try await reopened.catalogAlbums()[catalogID] == report.issues)
        #expect(try await reopened.tracks().count == 2)
        let savedMetadata = try await reopened.metadataByTrackID()
        #expect(savedMetadata.count == 2)
        #expect(savedMetadata.values.allSatisfy { $0 == metadata })
    }
}

@Test func invalidAndUnsafeImportsDoNotPublishTracks() async throws {
    try await withLibrary { root, store in
        let valid = try fixture(overworld)
        let emptySPC = try write(Data(), named: "empty.spc", to: root)
        let disguisedSPC = try write(Data("text".utf8), named: "disguised.spc", to: root)
        let noTracks = try write(zip([("unavailable.nsf", Data([1]))]), named: "unsupported.zip", to: root)
        let overLimit = try write(
            zip([(overworld, valid), ("large.txt", Data(count: 8_388_609))]),
            named: "too-large.zip", to: root
        )
        let invalid = try write(Data(try zip([(overworld, valid)]).dropLast(20)), named: "invalid.zip", to: root)
        var badCRC = try zip([(overworld, valid), ("readme.txt", Data("extra contents".utf8))], compression: 0)
        let payload = try #require(badCRC.range(of: Data("extra contents".utf8)))
        badCRC[payload.lowerBound] ^= 0xff
        let corrupt = try write(badCRC, named: "bad-crc.zip", to: root)
        let nested = try write(
            zip([(overworld, valid), ("extra.dat", try zip([("text", Data([1]))]))]),
            named: "nested.zip", to: root
        )
        var traversal = try zip([(overworld, valid), ("xx/file.txt", Data([0]))])
        while let range = traversal.range(of: Data("xx/file.txt".utf8)) {
            traversal.replaceSubrange(range, with: "../file.txt".utf8)
        }
        let unsafe = try write(traversal, named: "unsafe.zip", to: root)
        for file in [emptySPC, disguisedSPC, noTracks, overLimit, invalid, corrupt, nested, unsafe] {
            await #expect(throws: (any Error).self) { try await store.importFile(file) }
            #expect(try await store.tracks().isEmpty)
        }
    }
}

@Test func copyFailureRollsBackBatchAndAllowsRetry() async throws {
    try await withLibrary { root, store in
        #expect(try await store.tracks().isEmpty)
        let second = try fixture(logo)
        let digest = SHA256.hash(data: second).map { String(format: "%02x", $0) }.joined()
        let tracks = root.appending(path: "Library/Tracks")
        let blocked = tracks.appending(path: digest + ".spc")
        try FileManager.default.createDirectory(at: blocked, withIntermediateDirectories: false)
        let file = try write(zip([(overworld, fixture(overworld)), (logo, second)]), named: "retry.zip", to: root)
        await #expect(throws: (any Error).self) { try await store.importFile(file) }
        let contents = try FileManager.default.contentsOfDirectory(atPath: tracks.path)
        #expect(contents == [blocked.lastPathComponent])
        try FileManager.default.removeItem(at: blocked)
        #expect(try await store.tracks().isEmpty)
        #expect(try await store.importFile(file).added == 2)
    }
}

// Minimal, silent SPC snapshot. Each track has distinct metadata so imports remain distinct.
private func fixture(_ name: String) throws -> Data {
    var data = Data(count: 0x10200)
    data.replaceSubrange(0..<33, with: "SNES-SPC700 Sound File Data v0.30".utf8)
    data[0x21] = 0x1a
    data[0x22] = 0x1a
    data[0x23] = 0x1a
    data[0x24] = 30
    data[0x25] = 0x00
    data[0x26] = 0x02
    data[0x2b] = 0xef
    let title = name == overworld ? "Track A" : "Track B"
    data.replaceSubrange(0x2e..<(0x2e + title.utf8.count), with: title.utf8)
    data.replaceSubrange(0x4e..<0x57, with: "Test Game".utf8)
    data.replaceSubrange(0xa9..<0xac, with: "001".utf8)
    data[0x300] = 0x2f
    data[0x301] = 0xfe
    return data
}

@Test func syntheticSPCDecodesAndRendersSilence() throws {
    let decoder = try SPCDecoder(data: fixture(overworld))
    var samples = [Int16](repeating: 0, count: 2048)
    try samples.withUnsafeMutableBufferPointer { try decoder.render(into: $0) }
    #expect(samples.allSatisfy { $0 == 0 })
    #expect(!decoder.ended)
}

private func withLibrary(
    isolation: isolated (any Actor)? = #isolation, _ test: (URL, LibraryStore) async throws -> Void
) async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try await test(root, LibraryStore(root: root.appending(path: "Library")))
}

private func write(_ data: Data, named name: String, to folder: URL) throws -> URL {
    let url = folder.appending(path: name)
    try data.write(to: url)
    return url
}

private func zip(_ entries: [(String, Data)], compression: UInt32 = 6) throws -> Data {
    var archive = mz_zip_archive()
    try #require(mz_zip_writer_init_heap(&archive, 0, 0) != 0)
    defer { mz_zip_writer_end(&archive) }
    for (name, data) in entries {
        let added = data.withUnsafeBytes { bytes in
            mz_zip_writer_add_mem(&archive, name, bytes.baseAddress, bytes.count, compression)
        }
        try #require(added != 0)
    }
    var memory: UnsafeMutableRawPointer?
    var size = 0
    try #require(mz_zip_writer_finalize_heap_archive(&archive, &memory, &size) != 0)
    let pointer = try #require(memory)
    defer { mz_free(pointer) }
    return Data(bytes: pointer, count: size)
}

@Test func nesTracksShareFileAndSurviveReopen() async throws {
    let fixture = fixtures.appending(path: "game-music-emu-test.nsf")
    var data = try Data(contentsOf: fixture)
    data[6] = 2
    let first = try SPCDecoder(data: data)
    #expect(first.trackCount > 1)
    try await withLibrary { root, store in
        let file = try write(data, named: "test.nsf", to: root)
        let result = try await store.importFile(file)
        #expect(result.added == first.trackCount)
        let tracks = try await store.tracks()
        #expect(tracks.count == first.trackCount)
        #expect(Set(tracks.map(\.storageName)).count == 1)
        let second = try #require(tracks.first { $0.trackIndex == 1 })
        let decoder = try SPCDecoder(data: Data(contentsOf: await store.mediaURL(for: second)), trackIndex: second.trackIndex)
        var samples = [Int16](repeating: 0, count: 4096)
        try samples.withUnsafeMutableBufferPointer { try decoder.render(into: $0) }
        #expect(samples.contains { $0 != 0 })
        let reopened = LibraryStore(root: root.appending(path: "Library"))
        #expect(try await reopened.tracks().count == first.trackCount)
    }
}

@Test func removalPreservesSharedNESFileUntilLastTrack() async throws {
    try await withLibrary { root, store in
        let fixture = fixtures.appending(path: "game-music-emu-test.nsf")
        var data = try Data(contentsOf: fixture)
        data[6] = 2
        let input = try write(data, named: "shared.nsf", to: root)
        _ = try await store.importFile(input)
        let tracks = try await store.tracks().sorted { $0.trackIndex < $1.trackIndex }
        #expect(tracks.count == 2)
        let media = await store.mediaURL(for: tracks[0])
        try await store.removeTracks(ids: [tracks[0].id])
        #expect(FileManager.default.fileExists(atPath: media.path))
        #expect(try await store.tracks().map(\.id) == [tracks[1].id])
        let reopened = LibraryStore(root: root.appending(path: "Library"))
        try await reopened.removeTracks(ids: [tracks[1].id])
        #expect(!FileManager.default.fileExists(atPath: media.path))
        #expect(try await reopened.tracks().isEmpty)
    }
}

@Test func albumRemovalDeletesFilesAndCatalogMetadata() async throws {
    try await withLibrary { root, store in
        let archive = try write(zip([(overworld, fixture(overworld)), (logo, fixture(logo))]), named: "album.zip", to: root)
        let id = "zophar:/music/nintendo-snes-spc/test"
        let metadata = AlbumMetadata(title: "Álbum", releaseDate: "1990", manufacturer: "Nintendo", platform: "SNES")
        _ = try await store.importCatalogArchive(archive, id: id, title: "Álbum", metadata: metadata)
        let tracks = try await store.tracks()
        let album = try #require(try await store.artworkAlbums(for: tracks).first)
        let cover = try #require(try await store.saveArtwork(Data([1, 2, 3]), for: album.id))
        let reopened = LibraryStore(root: root.appending(path: "Library"))
        #expect(try await reopened.artworkAlbums(for: tracks).first?.imageURL == cover)
        let urls = await withTaskGroup(of: URL.self, returning: [URL].self) { group in
            for track in tracks { group.addTask { await store.mediaURL(for: track) } }
            var result: [URL] = []
            for await url in group { result.append(url) }
            return result
        }
        let first = try #require(tracks.first)
        try await store.removeTracks(ids: [first.id])
        #expect(FileManager.default.fileExists(atPath: cover.path))
        try await store.removeTracks(ids: Set(tracks.dropFirst().map(\.id)))
        #expect(urls.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) })
        #expect(!FileManager.default.fileExists(atPath: cover.path))
        #expect(try await store.saveArtwork(Data([1, 2, 3]), for: album.id) == nil)
        #expect(try await store.tracks().isEmpty)
        #expect(try await store.catalogAlbums()[id] == nil)
        #expect(try await store.metadataByTrackID().isEmpty)
        let metadataFolder = root.appending(path: "Library/AlbumMetadata")
        #expect(try FileManager.default.contentsOfDirectory(atPath: metadataFolder.path).isEmpty)
    }
}

@Test func acceptedRelationshipsPersistAndAreDeletedWithAlbum() async throws {
    try await withLibrary { root, store in
        let archive = try write(zip([(overworld, fixture(overworld))]), named: "album.zip", to: root)
        _ = try await store.importFile(archive)
        let snapshot = try await store.snapshot()
        let album = try #require(snapshot.artworkAlbums.first)
        let track = try #require(snapshot.tracks.first)
        try await store.saveTrackRelationship(albumID: album.id, key: "map", trackID: track.id)
        let reopened = LibraryStore(root: root.appending(path: "Library"))
        #expect(try await reopened.trackRelationships(for: album.id)["map"] == track.id)
        try await store.remove(albumID: album.id)
        #expect(try await reopened.trackRelationships(for: album.id).isEmpty)
        let folder = root.appending(path: "Library/TrackRelationships")
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }
}

@Test func removingLocalAlbumKeepsOtherCollectionWithSameTitle() async throws {
    try await withLibrary { root, store in
        let first = try write(zip([(overworld, fixture(overworld))]), named: "Coleção A.zip", to: root)
        let second = try write(zip([(logo, fixture(logo))]), named: "Coleção B.zip", to: root)
        _ = try await store.importFile(first)
        _ = try await store.importFile(second)
        let snapshot = try await store.snapshot()
        let removed = try #require(snapshot.tracks.first { $0.sourceName == overworld })
        let kept = try #require(snapshot.tracks.first { $0.sourceName == logo })
        let album = try #require(snapshot.artworkAlbums.first { $0.trackIDs.contains(removed.id) })
        let other = try #require(snapshot.artworkAlbums.first { $0.trackIDs.contains(kept.id) })
        #expect(album.title == other.title)
        #expect(album.id != other.id)

        try await store.remove(albumID: album.id)
        #expect(try await store.snapshot().artworkAlbums == [other])
        #expect(!FileManager.default.fileExists(atPath: await store.mediaURL(for: removed).path))
        #expect(FileManager.default.fileExists(atPath: await store.mediaURL(for: kept).path))
    }
}

@Test func removingCatalogMembershipPreservesSharedTrackAndAllowsRedownload() async throws {
    try await withLibrary { root, store in
        let first = try write(zip([(overworld, fixture(overworld)), (logo, fixture(logo))]), named: "First.zip", to: root)
        let second = try write(zip([(overworld, fixture(overworld))]), named: "Second.zip", to: root)
        let firstID = "zophar:/music/nintendo-snes-spc/first"
        let secondID = "zophar:/music/nintendo-snes-spc/second"
        let firstMetadata = AlbumMetadata(title: "Game", releaseDate: "1990", manufacturer: nil, platform: "Super Nintendo")
        let secondMetadata = AlbumMetadata(title: "Game", releaseDate: "1991", manufacturer: nil, platform: "Super Nintendo")
        _ = try await store.importCatalogArchive(first, id: firstID, title: "Game", metadata: firstMetadata)
        _ = try await store.importCatalogArchive(second, id: secondID, title: "Game", metadata: secondMetadata)

        let snapshot = try await store.snapshot()
        let shared = try #require(snapshot.tracks.first { $0.sourceName == overworld })
        let unique = try #require(snapshot.tracks.first { $0.sourceName == logo })
        let firstAlbum = try #require(snapshot.artworkAlbums.first { $0.metadata == firstMetadata })
        let secondAlbum = try #require(snapshot.artworkAlbums.first { $0.metadata == secondMetadata })
        #expect(firstAlbum.id != secondAlbum.id)
        #expect(firstAlbum.trackIDs == [shared.id, unique.id])
        #expect(secondAlbum.trackIDs == [shared.id])
        let sharedURL = await store.mediaURL(for: shared)
        let uniqueURL = await store.mediaURL(for: unique)

        try await store.remove(albumID: firstAlbum.id, trackID: shared.id)
        let reopened = LibraryStore(root: root.appending(path: "Library"))
        let partial = try await reopened.snapshot()
        #expect(partial.artworkAlbums.first { $0.id == firstAlbum.id }?.trackIDs == [unique.id])
        #expect(partial.artworkAlbums.first { $0.id == secondAlbum.id }?.trackIDs == [shared.id])
        #expect(try await reopened.catalogAlbums() == [secondID: []])
        #expect(try await reopened.catalogStatus().restorableAlbums == [firstID])
        #expect(FileManager.default.fileExists(atPath: sharedURL.path))

        let incomplete = try write(zip([(logo, fixture(logo))]), named: "Incomplete.zip", to: root)
        await #expect(throws: ImportError.self) {
            try await reopened.importCatalogArchive(incomplete, id: firstID, title: "Game", metadata: firstMetadata)
        }
        #expect(try await reopened.snapshot().artworkAlbums == partial.artworkAlbums)
        #expect(try await reopened.catalogAlbums() == [secondID: []])

        let redownload = try await reopened.importCatalogArchive(first, id: firstID, title: "Game", metadata: firstMetadata)
        #expect(redownload.duplicates == 2)
        #expect(try await reopened.snapshot().artworkAlbums == snapshot.artworkAlbums)
        #expect(try await reopened.catalogAlbums() == [firstID: [], secondID: []])

        try await reopened.remove(albumID: firstAlbum.id)
        #expect(!FileManager.default.fileExists(atPath: uniqueURL.path))
        #expect(FileManager.default.fileExists(atPath: sharedURL.path))
        #expect(try await reopened.snapshot().artworkAlbums == [secondAlbum])
        try await reopened.remove(albumID: secondAlbum.id)
        #expect(!FileManager.default.fileExists(atPath: sharedURL.path))
        #expect(try await reopened.snapshot().artworkAlbums.isEmpty)
        #expect(try await reopened.catalogAlbums().isEmpty)
    }
}

@Test func wiiZIPUsesItsOwnLimitsAndRemovesMediaAfterReopening() async throws {
    try await withLibrary { root, store in
        let zipData = try zip([
            ("audio/theme.BRSTM", wiiBRSTMSample()),
            ("audio/banner.bns", wiiBNSSample()),
            ("audio/wrong.brstm", wiiBNSSample()),
            ("notes.txt", Data(count: (8 << 20) + 1)),
        ])
        let archive = try write(zipData, named: "Wii.zip", to: root)
        let id = "zophar:/music/nintendo-wii/sample"
        await #expect(throws: (any Error).self) {
            try await store.importCatalogArchive(archive, id: id, title: "Wii", profile: .standard)
        }
        #expect(try await store.tracks().isEmpty)

        let report = try await store.importFile(archive)
        #expect(report.added == 2)
        #expect(report.issues.count == 1)
        #expect(report.issues.first?.hasPrefix("wrong.brstm") == true)
        let reopened = LibraryStore(root: root.appending(path: "Library"))
        let snapshot = try await reopened.snapshot()
        #expect(Set(snapshot.tracks.map(\.format)) == [.brstm, .bns])
        #expect(snapshot.artworkAlbums.map(\.platform) == ["Nintendo Wii"])
        let album = try #require(snapshot.artworkAlbums.first)
        var files: [URL] = []
        for track in snapshot.tracks {
            let url = await reopened.mediaURL(for: track)
            #expect(FileManager.default.fileExists(atPath: url.path))
            #expect(url.pathExtension == track.format.rawValue)
            files.append(url)
        }
        try await reopened.remove(albumID: album.id)
        #expect(try await reopened.tracks().isEmpty)
        #expect(files.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) })
    }
}

@Test(arguments: [PlayableFormat.spc, .nsf, .nsfe])
func disablingLoopEndsEmulatedTracksAtTheirPlaybackLimit(format: PlayableFormat) throws {
    let fixture = try emulatedPlaybackFixture(for: format)
    let decoder = try MediaDecoder.open(fixture.data, as: format)
    #expect(decoder.willLoop)
    decoder.loopEnabled = false
    #expect(!decoder.willLoop)
    let expectedFrames = fixture.duration * decoder.outputSampleRate / 1_000
    var frames = 0
    var buffer = [Int16](repeating: 0, count: 4096)
    while !decoder.ended, frames <= expectedFrames {
        let count = try buffer.withUnsafeMutableBufferPointer { try decoder.renderFrames(into: $0) }
        try #require(count > 0)
        frames += count
    }
    #expect(frames == expectedFrames)
    #expect(decoder.ended)
    #expect(try buffer.withUnsafeMutableBufferPointer { try decoder.renderFrames(into: $0) } == 0)
}

func emulatedPlaybackFixture(for format: PlayableFormat) throws -> (data: Data, duration: Int) {
    let data: Data
    let duration: Int
    switch format {
    case .spc:
        var spc = try fixture(overworld)
        spc.replaceSubrange(0xa9..<0xac, with: "001".utf8)
        data = spc
        duration = 1_000
    case .nsf, .nsfe:
        let url = fixtures.appending(path: "game-music-emu-test.nsf")
        let nsf = try Data(contentsOf: url)
        if format == .nsf {
            data = nsf
            duration = 150_000
        } else {
            duration = 125
            var nsfe = Data("NSFE".utf8)
            func appendChunk(_ id: String, payload: Data) {
                let size = UInt32(payload.count).littleEndian
                nsfe.append(contentsOf: withUnsafeBytes(of: size, Array.init))
                nsfe.append(contentsOf: id.utf8)
                nsfe.append(payload)
            }
            appendChunk("INFO", payload: Data(nsf[8..<14]) + Data(nsf[0x7a..<0x7c]) + Data([1, 0]))
            appendChunk("time", payload: Data([UInt8(duration), 0, 0, 0]))
            appendChunk("DATA", payload: Data(nsf.dropFirst(0x80)))
            appendChunk("NEND", payload: Data())
            data = nsfe
        }
    default:
        throw MediaDecodeError.invalidFile
    }
    return (data, duration)
}

@Test func wiiArchiveStreamsLargeUnsupportedAudioAndKeepsPlayableTracks() async throws {
    try await withLibrary { root, store in
        let archive = try write(zip([
            ("Original.dsp", Data(count: 30_772_032)),
            ("Banner.bns", wiiBNSSample()),
        ]), named: "Wii grande.zip", to: root)
        let report = try await store.importCatalogArchive(archive, id: "test:/wii-archive", title: "Wii", profile: .largeArchive)
        #expect(report.added == 1)
        #expect(report.issues == ["Original.dsp — formato ainda indisponível."])
        #expect(try await store.tracks().map(\.sourceName) == ["Banner.bns"])
    }
}

@Test func wiiASTImportsFromFilesAndReportsInvalidASTInAnOtherwiseValidZIP() async throws {
    try await withLibrary { root, store in
        let standalone = try write(wiiASTSample(), named: "Intro.AST", to: root)
        #expect(try await store.importFile(standalone).added == 1)
        let archive = try write(zip([
            ("audio/Theme.ast", wiiASTSample(channels: 4)),
            ("audio/Broken.ast", Data("STRM".utf8)),
        ]), named: "AST.zip", to: root)
        let report = try await store.importFile(archive)
        #expect(report.added == 1)
        #expect(report.issues.count == 1)
        #expect(report.issues.first?.hasPrefix("Broken.ast") == true)
        let reopened = LibraryStore(root: root.appending(path: "Library"))
        #expect(try await reopened.tracks().map(\.format) == [.ast, .ast])
    }
}

@Test @MainActor func bundledEditionUsesOnlyTheActiveProvidersDeclaredKey() async throws {
    try await withLibrary { _, store in
        let folder = "Super Mario World (EMU)"
        let original = CatalogClient(library: store, provider: ZopharSource())
        #expect(original.libraryKey(forBundledCollection: folder) == "zophar:/music/nintendo-snes-spc/super-mario-world")
        #expect(original.libraryKey(forBundledCollection: "Super Mario World") == nil)
        let other = FixtureCatalogProvider(name: "Replacement", id: "replacement:42")
        let replacement = CatalogClient(library: store, provider: other)
        #expect(replacement.libraryKey(forBundledCollection: folder) == nil)
    }
}

@Test @MainActor func switchingCatalogProvidersKeepsAnInstalledEditionAndItsLocalReferences() async throws {
    try await withLibrary { root, store in
        let archive = try zip([("01 Banner.bns", wiiBNSSample())])
        let original = FixtureCatalogProvider(name: "Original", id: "original:7")
        let transfer = FixtureCatalogTransfer(archive: archive)
        let client = CatalogClient(
            library: store, provider: original, transfer: transfer, titleNormalizationPlatforms: [.wii],
            titleResolver: { _, tracks in
                try await Task.sleep(for: .milliseconds(200))
                return TrackTitleNormalizer.titles(for: tracks, references: [.init(filename: "01 Banner.bns", title: "Title Screen")])
            }
        )

        let browse = CatalogBrowseModel(service: client, console: nil, searchDelay: .zero)
        browse.search = "Fixture"
        await browse.load(browse.request)
        guard case let .results(page) = browse.state else {
            Issue.record("Expected search results through the injected catalog")
            return
        }
        #expect(client.consoles == [.wii])
        #expect(page.hasNext)
        browse.nextPage()
        await browse.load(browse.request)
        guard case let .results(nextPage) = browse.state else {
            Issue.record("Expected a second catalog page")
            return
        }
        #expect(nextPage.number == 2)
        let game = try #require(nextPage.games.first)
        let detail = CatalogAlbumModel(catalog: client, game: game)
        await detail.load(detail.request)
        #expect(detail.album?.tracks.first?.title == "Banner")
        detail.startDownload()
        #expect(detail.downloadState.isActive)
        let timeout = ContinuousClock.now + .seconds(5)
        while detail.downloadState.isActive && detail.downloadState != .normalizingTitles, ContinuousClock.now < timeout {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(detail.downloadState == .normalizingTitles)
        #expect(try await store.tracks().isEmpty)
        while detail.downloadState.isActive, ContinuousClock.now < timeout {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(detail.downloadState == .available(issues: []))

        let snapshot = try await store.snapshot()
        let local = try #require(snapshot.artworkAlbums.first)
        let track = try #require(local.trackIDs.first)
        let cover = Data([1, 2, 3])
        _ = try await store.saveArtwork(cover, for: local.id)
        try await store.saveTrackRelationship(albumID: local.id, key: "intro", trackID: track)
        let playlists = root.appending(path: "Playlists")
        let playlist = SavedPlaylist(title: "Fixture", entries: [.init(albumID: local.id, trackID: track)])
        try await PlaylistStore(directory: playlists).save(playlist)

        let reopened = LibraryStore(root: root.appending(path: "Library"))
        let replacement = FixtureCatalogProvider(name: "Replacement", id: "replacement:42", libraryKey: game.libraryKey)
        let nextClient = CatalogClient(library: reopened, provider: replacement, transfer: transfer)
        let replacementPage = try await nextClient.page(console: .wii, query: "", number: 1)
        let replacementGame = try #require(replacementPage.games.first)
        #expect(replacementGame.id != game.id)
        #expect(nextClient.sourceName == "Replacement")
        await nextClient.refreshLibraryStatus()
        #expect(nextClient.state(for: replacementGame) == .available(issues: []))
        let replacementAlbum = try await nextClient.album(for: replacementGame)
        #expect(!nextClient.canStart(replacementAlbum))
        let sameAlbum = try #require(try await reopened.snapshot().artworkAlbums.first)
        #expect(sameAlbum.id == local.id)
        #expect(sameAlbum.metadata?.trackTitles == [track: "Title Screen"])
        let imageURL = try #require(sameAlbum.imageURL)
        #expect(try Data(contentsOf: imageURL) == cover)
        #expect(try await reopened.trackRelationships(for: local.id) == ["intro": track])
        #expect(try await PlaylistStore(directory: playlists).playlists() == [playlist])

        try await reopened.remove(albumID: local.id)
        await nextClient.refreshLibraryStatus()
        #expect(nextClient.state(for: replacementGame) == .ready)
        #expect(try await reopened.tracks().isEmpty)
        #expect(try await reopened.trackRelationships(for: local.id).isEmpty)
        #expect(!FileManager.default.fileExists(atPath: imageURL.path))
    }
}

@Test @MainActor func catalogRestorationRemainsPendingUntilTheMissingTrackIsRestored() async throws {
    try await withLibrary { root, store in
        let banner = ("Banner.bns", wiiBNSSample())
        let fullArchive = try zip([banner, ("Theme.ast", wiiASTSample())])
        let initialArchive = try write(fullArchive, named: "Original.zip", to: root)
        let provider = FixtureCatalogProvider(name: "Fixture", id: "test:/restoration")
        _ = try await store.importCatalogArchive(initialArchive, id: provider.id, title: "Fixture", profile: .largeArchive)
        let snapshot = try await store.snapshot()
        let album = try #require(snapshot.artworkAlbums.first)
        let theme = try #require(snapshot.tracks.first { $0.format == .ast })
        try await store.remove(albumID: album.id, trackID: theme.id)

        let transfer = FixtureRestorationTransfer(archives: [try zip([banner]), fullArchive])
        let client = CatalogClient(library: store, provider: provider, transfer: transfer)
        let page = try await client.page(console: .wii, query: "", number: 1)
        let detail = CatalogAlbumModel(catalog: client, game: try #require(page.games.first))
        await client.refreshLibraryStatus()
        await detail.load(detail.request)

        for willSucceed in [false, true] {
            #expect(detail.canStartDownload)
            detail.startDownload()
            #expect(detail.downloadState.isActive)
            #expect(detail.needsRestoration)
            #expect(!detail.canStartDownload)
            let deadline = ContinuousClock.now + .seconds(5)
            while detail.downloadState.isActive, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(20))
            }
            #expect(detail.needsRestoration == !willSucceed)
            let expectedError = willSucceed ? nil : ImportError.incompleteRestoration.localizedDescription
            #expect(detail.restorationError == expectedError)
        }
        #expect(detail.downloadState == .available(issues: []))
        #expect(try await store.snapshot().artworkAlbums.first?.trackIDs == album.trackIDs)
    }
}

@Test func restorationAcceptsAnUnambiguousRepublishedTrackAndRetainsItsReferences() async throws {
    try await withLibrary { root, store in
        let original = try fixture(overworld)
        let first = try write(zip([(overworld, original), (logo, fixture(logo))]), named: "Original.zip", to: root)
        let catalogID = "test:/republished"
        _ = try await store.importCatalogArchive(first, id: catalogID, title: "Fixture")
        let snapshot = try await store.snapshot()
        let album = try #require(snapshot.artworkAlbums.first)
        let track = try #require(snapshot.tracks.first { $0.sourceName == overworld })
        try await store.saveTrackRelationship(albumID: album.id, key: "intro", trackID: track.id)
        try await store.remove(albumID: album.id, trackID: track.id)

        var republished = original
        republished[0x2e] = UInt8(ascii: "R")
        let newArchive = try write(zip([(overworld.uppercased(), republished)]), named: "Republished.zip", to: root)
        let reopened = LibraryStore(root: root.appending(path: "Library"))
        #expect(try await reopened.catalogStatus().restorableAlbums == [catalogID])
        var alternate = original
        alternate[0x2e] = UInt8(ascii: "A")
        let ambiguous = try zip([("a/" + overworld, republished), ("b/" + overworld, alternate)])
        let ambiguousArchive = try write(ambiguous, named: "Ambiguous.zip", to: root)
        await #expect(throws: ImportError.self) {
            try await reopened.importCatalogArchive(ambiguousArchive, id: catalogID, title: "Fixture")
        }
        #expect(try await reopened.catalogStatus().restorableAlbums == [catalogID])
        #expect(try await reopened.snapshot().tracks.map(\.sourceName) == [logo])
        _ = try await reopened.importCatalogArchive(newArchive, id: catalogID, title: "Fixture")

        let restoredStore = LibraryStore(root: root.appending(path: "Library"))
        let restored = try await restoredStore.snapshot()
        let updated = try #require(restored.artworkAlbums.first)
        let newTrack = try #require(restored.tracks.first { $0.sourceName == overworld.uppercased() })
        #expect(newTrack.id != track.id)
        #expect(updated.id == album.id)
        #expect(updated.trackIDs == album.trackIDs.subtracting([track.id]).union([newTrack.id]))
        #expect(updated.trackAliases == [track.id: newTrack.id])
        #expect(try await restoredStore.trackRelationships(for: album.id) == ["intro": newTrack.id])
        #expect(try await restoredStore.catalogStatus().restorableAlbums.isEmpty)
    }
}

private actor FixtureRestorationTransfer: CatalogArchiveTransfer {
    var archives: [Data]

    init(archives: [Data]) { self.archives = archives }

    func download(
        _ url: URL, destination: CatalogDestination, limit: Int, resumeData: Data?, resourceTimeout: TimeInterval,
        onProgress: @escaping @Sendable (Int64, Int64?) -> Void
    ) async throws -> URL {
        let archive = try #require(archives.first)
        archives.removeFirst()
        return try await FixtureCatalogTransfer(archive: archive).download(
            url, destination: destination, limit: limit, resumeData: resumeData,
            resourceTimeout: resourceTimeout, onProgress: onProgress
        )
    }
}

private struct FixtureCatalogProvider: CatalogProvider {
    let name: String
    let id: String
    var libraryKey: String?
    let homeURL = URL(string: "https://example.org/catalog/")!
    let supportedConsoles: Set<CatalogConsole> = [.wii]
    let archiveDestination = CatalogDestination(host: "example.org", pathPrefix: "/media/", fileExtension: "zip")

    func page(console: CatalogConsole?, query: String, number: Int, enabled: [CatalogConsole]) async throws -> CatalogPage {
        #expect(enabled == [.wii])
        let game = CatalogGame(id: id, title: "Fixture", console: .wii, sourceURL: homeURL, libraryKey: libraryKey)
        return CatalogPage(games: [game], number: number, hasNext: number == 1)
    }

    func album(for game: CatalogGame) async throws -> CatalogAlbum {
        CatalogAlbum(
            game: game, tracks: [.init(id: 0, title: "Banner")],
            archive: URL(string: "https://example.org/media/banner.zip")!
        )
    }
}

private struct FixtureCatalogTransfer: CatalogArchiveTransfer {
    let archive: Data

    func download(
        _ url: URL, destination: CatalogDestination, limit: Int, resumeData: Data?, resourceTimeout: TimeInterval,
        onProgress: @escaping @Sendable (Int64, Int64?) -> Void
    ) async throws -> URL {
        #expect(destination.contains(url))
        #expect(!destination.contains(URL(string: "https://elsewhere.example/media/banner.zip")!))
        #expect(limit > archive.count)
        let bytes = Int64(archive.count)
        onProgress(bytes, bytes)
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".zip")
        try archive.write(to: file)
        return file
    }
}

@Test func catalogImportsOriginalNamesAndAllowsInstalledTitleRetryAfterFailure() async throws {
    try await withLibrary { root, store in
        let file = try write(zip([("Raw_00.bns", wiiBNSSample())]), named: "test.zip", to: root)
        let report = try await store.importCatalogArchive(
            file, id: "source:raw", title: "Test", metadata: .init(
                title: "Test", releaseDate: nil, manufacturer: nil, platform: "Nintendo Wii"
            )
        ) { _ in
            throw URLError(.notConnectedToInternet)
        }
        #expect(report.titleNormalizationFailed)
        #expect(report.added == 1)
        let snapshot = try await store.snapshot()
        #expect(snapshot.tracks.first?.title == "Raw_00")
        #expect(snapshot.artworkAlbums.first?.metadata?.trackTitles == nil)
        let staging = root.appending(path: "Library/Staging")
        #expect(try FileManager.default.contentsOfDirectory(atPath: staging.path).isEmpty)

        let album = try #require(snapshot.artworkAlbums.first)
        let track = try #require(snapshot.tracks.first)
        let mediaURL = await store.mediaURL(for: track)
        let bytes = try Data(contentsOf: mediaURL)
        try await store.saveTrackRelationship(albumID: album.id, key: "opening", trackID: track.id)
        let count = try await store.normalizeInstalledTitles(albumID: album.id) { metadata, input in
            #expect(metadata.title == "Test")
            #expect(input.tracks == [track])
            return [track.id: "Opening Theme", "missing": "Removed Track"]
        }
        #expect(count == .updated(1))
        let duplicate = try await store.normalizeInstalledTitles(albumID: album.id) { _, _ in [track.id: "Other"] }
        #expect(duplicate == .unchanged)
        let reopened = LibraryStore(root: root.appending(path: "Library"))
        let updated = try await reopened.snapshot()
        #expect(updated.tracks == [track])
        #expect(updated.artworkAlbums.first?.id == album.id)
        #expect(updated.artworkAlbums.first?.metadata?.trackTitles == [track.id: "Opening Theme"])
        #expect(try await reopened.trackRelationships(for: album.id) == ["opening": track.id])
        #expect(try Data(contentsOf: mediaURL) == bytes)
    }
}

@Test func installedTitleNormalizationWorksForLocalAlbumsAndCleansUpTheirMetadata() async throws {
    try await withLibrary { root, store in
        let file = try write(fixture(overworld), named: "Local.spc", to: root)
        _ = try await store.importFile(file)
        let snapshot = try await store.snapshot()
        let album = try #require(snapshot.artworkAlbums.first)
        let track = try #require(snapshot.tracks.first)
        #expect(album.metadata == nil)
        let catalog = TrackTitleCatalog()
        let resolved = try await store.normalizeInstalledTitles(albumID: album.id, resolve: catalog.resolveInstalledTitles)
        #expect(resolved == .updated(1))

        let reopened = LibraryStore(root: root.appending(path: "Library"))
        let updated = try await reopened.snapshot()
        #expect(updated.artworkAlbums.first?.id == album.id)
        #expect(updated.metadata[track.id]?.trackTitles == [track.id: track.title])
        let metadataURL = root.appending(path: "Library/AlbumMetadata/\(album.id).json")
        #expect(FileManager.default.fileExists(atPath: metadataURL.path))
        try await reopened.remove(albumID: album.id)
        #expect(!FileManager.default.fileExists(atPath: metadataURL.path))

        let rawFile = try write(wiiBNSSample(), named: "Raw.bns", to: root)
        _ = try await reopened.importFile(rawFile)
        let rawAlbum = try #require(try await reopened.snapshot().artworkAlbums.first)
        let noMatch = try await reopened.normalizeInstalledTitles(albumID: rawAlbum.id, resolve: catalog.resolveInstalledTitles)
        #expect(noMatch == .unavailable)
        #expect(try await reopened.snapshot().artworkAlbums.first?.metadata == nil)
    }
}

@Test func catalogPublishesNESPlaylistTitlesWithoutChangingAudioIndices() async throws {
    try await withLibrary { root, store in
        let fixture = fixtures.appending(path: "game-music-emu-test.nsf")
        var data = try Data(contentsOf: fixture)
        data[6] = 2
        let playlist = Data("test.nsf::NSF,02,Second\ntest.nsf::NSF,01,First\n".utf8)
        let file = try write(zip([("test.nsf", data), ("test.m3u", playlist)]), named: "nes.zip", to: root)
        let result = try await store.importCatalogArchive(
            file, id: "test:/nes", title: "Fixture", metadata: .init(
                title: "Fixture", releaseDate: nil, manufacturer: nil, platform: "NES / Famicom"
            ), normalize: { TrackTitleNormalizer.titles(for: $0) }
        )
        #expect(result.added == 2)
        #expect(!result.titleNormalizationFailed)
        let reopened = LibraryStore(root: root.appending(path: "Library"))
        let snapshot = try await reopened.snapshot()
        let tracks = snapshot.tracks.sorted { $0.trackIndex < $1.trackIndex }
        let labels = try #require(snapshot.artworkAlbums.first?.metadata?.trackTitles)
        #expect(tracks.map { labels[$0.id] } == ["First", "Second"])
        #expect(tracks.map(\.trackIndex) == [0, 1])
        #expect(Set(tracks.map(\.storageName)).count == 1)
    }
}

@Test func archiveNormalizationUsesEmbeddedSPCAndReorderedNSFELabels() async throws {
    try await withLibrary { root, store in
        let source = try Data(contentsOf: fixtures.appending(path: "game-music-emu-test.nsf"))
        var nsfe = Data("NSFE".utf8)
        func appendChunk(_ id: String, _ data: Data) {
            let size = UInt32(data.count).littleEndian
            nsfe.append(contentsOf: withUnsafeBytes(of: size, Array.init))
            nsfe.append(contentsOf: id.utf8)
            nsfe.append(data)
        }
        appendChunk("INFO", Data(source[8..<14]) + Data(source[0x7a..<0x7c]) + Data([2, 0]))
        appendChunk("DATA", Data(source.dropFirst(0x80)))
        appendChunk("tlbl", Data("First Tune\0Second Tune\0".utf8))
        appendChunk("plst", Data([1, 0]))
        appendChunk("NEND", Data())
        let file = try write(zip([("raw.spc", fixture(overworld)), ("raw.nsfe", nsfe)]), named: "titles.zip", to: root)
        let result = try await store.importCatalogArchive(
            file, id: "fixture:embedded", title: "Fixture",
            metadata: .init(title: "Fixture", releaseDate: nil, manufacturer: nil, platform: "Fixture"),
            normalize: { TrackTitleNormalizer.titles(for: $0) }
        )
        #expect(result.added == 3)
        #expect(!result.titleNormalizationFailed)
        let snapshot = try await store.snapshot()
        let names = try #require(snapshot.artworkAlbums.first?.metadata?.trackTitles)
        let spc = try #require(snapshot.tracks.first { $0.format == .spc })
        #expect(names[spc.id] == spc.title)
        #expect(spc.title != "raw")
        let tunes = snapshot.tracks.filter { $0.format == .nsfe }.sorted { $0.trackIndex < $1.trackIndex }
        #expect(tunes.map { names[$0.id] } == ["Second Tune", "First Tune"])
    }
}
