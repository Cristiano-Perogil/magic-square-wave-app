import Foundation
@testable import PlayerStorage
import Testing

@Test func sevenZipImportsTheValidTracksAndReportsAnInvalidTrack() async throws {
    try await withArchive(.mixed) { file, store in
        let report = try await store.importFile(file)
        #expect(report.added == 1)
        #expect(report.issues.count == 1)
        #expect(report.issues.first?.hasPrefix("Bad.spc") == true)
        let track = try #require(try await store.tracks().first)
        #expect(track.sourceName == "Good.spc")
        #expect(FileManager.default.fileExists(atPath: await store.mediaURL(for: track).path))
        let retry = try await store.importFile(file)
        #expect(retry.added == 0)
        #expect(retry.duplicates == 1)
    }
}

@Test(arguments: [SevenZipFixture.link, .nested, .traversal])
func sevenZipRejectsUnsafeArchivesBeforePublishingTracks(fixture: SevenZipFixture) async throws {
    try await withArchive(fixture) { file, store in
        await #expect(throws: ImportError.unsafeArchive) { try await store.importFile(file) }
        let tracks = try await store.tracks()
        #expect(tracks.isEmpty)
    }
}

@Test func sevenZipRejectsCorruptedCompressedDataBeforePublishingTracks() async throws {
    try await withArchive(.mixed) { file, store in
        var data = try Data(contentsOf: file)
        data[32] ^= 0x80
        try data.write(to: file)
        await #expect(throws: ImportError.invalidArchive) { try await store.importFile(file) }
        let tracks = try await store.tracks()
        #expect(tracks.isEmpty)
    }
}

@Test func sevenZipAppliesTheSharedArchiveLimits() async throws {
    try await withArchive(.mixed) { file, _ in
        let limit = ImportLimits(archiveBytes: 1_024, expandedBytes: 1_024, entryBytes: 1_024, entries: 512)
        let policies = ImportPolicies(version: 2, standard: limit, wii: limit)
        #expect(throws: ImportError.limitExceeded) {
            try ArchiveTracks(file, format: .sevenZip, policies: policies, profile: .standard)
        }
    }
}

@Test func sevenZipUsesScratchStorageForLargeSolidBlocks() async throws {
    try await withArchive(.solid) { file, store in
        let reader = try SevenZipTracks(file, maxCount: 512)
        #expect(reader.scratchBytes > 8 << 20)
        let report = try await store.importFile(file)
        #expect(report.added == 1)
        #expect(report.issues.isEmpty)
        #expect(try await store.tracks().count == 1)
    }
}

private func withArchive(
    _ fixture: SevenZipFixture, _ test: (URL, LibraryStore) async throws -> Void
) async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appending(path: "test.7z")
    let data = try #require(Data(base64Encoded: fixture.encoded, options: .ignoreUnknownCharacters))
    try data.write(to: file)
    try await test(file, LibraryStore(root: root.appending(path: "Library")))
}

// Archives generated with bsdtar from a silent SPC and synthetic data.
enum SevenZipFixture: Sendable {
    case mixed, nested, link, traversal, solid

    var encoded: String {
        switch self {
        case .mixed:
            """
            N3q8ryccAAP/2xKmQAEAAAAAAAAjAAAAAAAAAO5FRyoAKZOEs0qk25KzuR7HkkzNQ42eah1/MWl5g6Lrow0Imz68t/1ECBWR
            whLIxlMafgwlv4doiPEq45DyoRCDqe+8Aavc35RFga2AykSHNtJY6UOp0FzrXTfJV4OuguNsaEDDUJERR5n3pknLztw7W9h2
            elPxVWkYxxPmAn8WioZgqnybleYXN+1YZvP1jh7PQKrnpRMGOa3gB+iqF5LdkXAGA1rvEf//FGmgAAAAgTMHrg/VMJWzlyTT
            /rN+L4mSvr482phlaO00widOt8rLlyT2RqOt0SJThVfqSILhoGxC37o0SwH1luWNELYbR9/5drZJhAIizyfbaXtTLEqtJHX0
            JaVopn6lFHc9L1Gq1VMIyA8LX68X7Lqa4E5O4XavMRi0A0fMeDaNIgWiQP53inubT7A2y1aAQI57eXvM+xPIABcGgKoBCYCW
            AAcLAQABIwMBAQVdAACAAAyA5AoBmqwsAwAA
            """
        case .nested:
            """
            N3q8ryccAAMKNWJ2OAEAAAAAAAAjAAAAAAAAADN3S0UAKZOEs0qk25KzuR7HkkzNQ42eah1/MWl5g6Lrow0Imz68t/1ECBWR
            whLIxlMafgwlv4doiPEq45DyoRCDqe+8Aavc35RFga2AykSHNtJY6UOp0FzrXTfJV4OuguNsaEDDUJERR5n3pknLztw7W9h2
            elPxVWkYxxPmAn8WioZgqnybleYXN+1YZvP1jh7PQKrnpRMGOa0QeP0NEZmTtVx2XJ///5BoAAAAAIEzB64P1TCKWxck0/6z
            fi+Jkr6+PNqYZWjtIX83TrfKy5ck9kajrdEiO5lixZsVpZ7U1KYtWLHV5hgTUUojdgaKUaLGTwx3gviJ0vIJwPXnhzvuEpv2
            WSNsgQe0lzIh02av1rPoW2hrhR877LLIZFw8e8CBPDKgHzfzFVWuNTlDop32otLGjBk///yMVAAXBoCoAQmAkAAHCwEAASMD
            AQEFXQAAgAAMgLMKAfPZGtAAAA==
            """
        case .link:
            """
            N3q8ryccAAMt+N02MgEAAAAAAAAjAAAAAAAAAAfbb6MAJplIhrjIYXoyb7h3NveVfHj30Sg5ZdeIU7jlnqsaKfBZ1w5OwGzB
            x6TlT22yR2FCsppp8vm/QuY0Qm26FZ+AjIL6RfjnCYl0OGHqf7U1bvdulGOBwnXvjf5pev7ntXxRU+DOI1bWqI6tJdWBMvWw
            gf4xDFe9V4nkCosld5NNnCsdtKuRM7eMWYQC4Db/q9oGYOTjJ03N7p69He/r+rG4tExSlGHy///VTEAAAACBMweuD9UwoQwX
            JNP+s34viZK+vjzamGVo7TTCJ063ypXYVfQgqIo9NmiT66YG9oueAFEuc6VWpqfj+5gR4D8pgODjHMU+zpHXZnKH9DFnUba/
            LCGeVRBw7PMwrKt7E1RJ9u5LsyMm0vqmna07ywQ+3U7h2QA0B9mlpc3Fwev//+1iqAAXBoCsAQmAhgAHCwEAASMDAQEFXQAA
            gAAMgK8KAW/2aOkAAA==
            """
        case .traversal:
            """
            N3q8ryccAANuX4olnwAAAAAAAAB1AAAAAAAAALsgeRUAKZOEs0qk25KzuR7HkkzNQ42eah1/MWl5g6Lrow0Imz68t/1ECBWR
            whLIxlMafgwlv4doiPEq45DyoRCDqe+8Aavc35RFga2AykSHNtJY6UOp0FzrXTfJV4OuguNsaEDDUJERR5n3pknLztw7W9h2
            elPxVWkYxxPmAn8WioZgqnybleYXN+1YZvP1jh7PQKrnpRMGObBeMFO//zriAAABBAYAAQmAnwAHCwEAASMDAQEFXQAAgAAM
            wQACAAgKAaBo5DcAAAUBER0ALgAuAC8ARQBzAGMAYQBwAGUALgBzAHAAYwAAABQKAQCfB4fek4HdARIKAQCfB4fek4HdARMK
            AQCKCI3ek4HdARUGAQAggKSBAAA=
            """
        case .solid:
            """
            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
            AdpXUdgAAA==
            """
        }
    }
}
