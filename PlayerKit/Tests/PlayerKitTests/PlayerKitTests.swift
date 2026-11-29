import CMiniz
import CryptoKit
import Foundation
import PlayerStorage
import PlayerDomain
import SPCDecoder
import Testing

private let collection = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().appending(path: "Super Mario World (EMU)")

private let overworld = "11a Overworld.spc"
private let logo = "01 Nintendo Logo.spc"

@Test func seedAndReopenLocalLibrary() async throws {
    try await withLibrary { root, store in
        try await store.seedIfNeeded(from: collection)
        let tracks = try await store.tracks()
        #expect(tracks.count == 66)
        let defaultTrack = try #require(tracks.first { $0.sourceName == overworld })
        #expect(defaultTrack.game == "Super Mario World")
        #expect(defaultTrack.collection == "Super Mario World (EMU)")
        let local = await store.mediaURL(for: defaultTrack)
        #expect(try Data(contentsOf: local) == Data(contentsOf: collection.appending(path: overworld)))
        try await store.seedIfNeeded(from: collection)
        let reopened = LibraryStore(root: root.appending(path: "Library"))
        #expect(try await reopened.tracks().count == 66)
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

@Test func realPCMContinuesPastTaggedDurationAndKeepsJingleSilence() throws {
    let decoder = try SPCDecoder(data: fixture(overworld))
    var samples = [Int16](repeating: 0, count: SPCDecoder.sampleRate * 2)
    func render(_ decoder: SPCDecoder) throws -> [Int16] {
        try samples.withUnsafeMutableBufferPointer { try decoder.render(into: $0) }
        return samples
    }
    let opening = try render(decoder)
    #expect(opening.contains { $0 != 0 })
    for _ in 1..<95 {
        _ = try render(decoder)
    }
    let afterTaggedDuration = try render(decoder)
    #expect(!decoder.ended)
    #expect(afterTaggedDuration.contains { abs(Int($0)) > 100 })
    #expect(afterTaggedDuration != opening)

    let jingle = try SPCDecoder(data: fixture(logo))
    for _ in 0..<12 {
        _ = try render(jingle)
    }
    #expect(!jingle.ended)
    #expect(try render(jingle).allSatisfy { abs(Int($0)) < 10 })
}

private func fixture(_ name: String) throws -> Data {
    try Data(contentsOf: collection.appending(path: name))
}

private func withLibrary(_ test: (URL, LibraryStore) async throws -> Void) async throws {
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
    let fixture = collection.deletingLastPathComponent().appending(path: "PlayerKit/Tests/PlayerKitTests/Fixtures/game-music-emu-test.nsf")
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
        let fixture = collection.deletingLastPathComponent()
            .appending(path: "PlayerKit/Tests/PlayerKitTests/Fixtures/game-music-emu-test.nsf")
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
