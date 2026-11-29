import Foundation
@testable import PlayerCatalog
import PlayerDomain
import PlayerStorage
import Testing

@Test func playlistPersistsRepeatedTracksAndDeletesItsCoverWithTheRecord() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = PlaylistStore(directory: root)
    let first = PlaylistEntry(albumID: "album", trackID: "track")
    let repeated = PlaylistEntry(albumID: "album", trackID: "track", duration: 20)
    let playlist = SavedPlaylist(title: "Campanha", artwork: Data([1, 2]), entries: [first, repeated])
    try await store.save(playlist)
    let reopened = PlaylistStore(directory: root)
    #expect(try await reopened.playlists() == [playlist])

    try await reopened.remove(playlist.id)
    try await reopened.remove(playlist.id)
    #expect(try await store.playlists().isEmpty)
    #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
}

@Test func gameplayEvidenceKeepsAreasInOrderAndUsesWorldLevelWhenDetailsAreMissing() throws {
    let url = try #require(URL(string: "https://strategywiki.org/wiki/Example"))
    let pages = [GameplayPage(url: url, observations: [
        "World 3: Water", "Stage 3-4 - Underwater", "Area 3-2: Reef",
        "Chapter 2: Descent", "1945: Released", "3-4", "World 3",
    ])]
    let graph = CampaignEvidence(pages: pages)
    #expect(graph.stages.map(\.id) == ["3-4", "3-2", "2"])
    #expect(graph.stages.first?.label == "Underwater")
    #expect(graph.stages.last?.source == url)
}

@Test func gameplayEvidencePreservesNonlinearBossOrder() throws {
    let url = try #require(URL(string: "https://strategywiki.org/wiki/Example"))
    let graph = CampaignEvidence(pages: [GameplayPage(url: url, observations: [
        "1-1", "1-BOSS", "1-2", "2-1", "1-1",
    ])])
    #expect(graph.stages.map(\.id) == ["1-1", "1-boss-1", "1-2", "2-1"])
}

@Test func gameplayEvidenceKeepsAnObservedRouteWhenOtherGuidesDisagree() throws {
    let recorded = try #require(URL(string: "https://speeddemosarchive.com/Example.html"))
    let guide = try #require(URL(string: "https://strategywiki.org/wiki/Example"))
    let graph = CampaignEvidence(pages: [
        GameplayPage(url: guide, observations: ["Stage 3-5: Extra area"]),
        GameplayPage(url: recorded, observations: ["3-1", "3-2", "3-3", "3-4", "3-BOSS"]),
    ])
    #expect(graph.stages.map(\.id) == ["3-1", "3-2", "3-3", "3-4", "3-boss-1"])
    #expect(graph.stages.allSatisfy { $0.source == recorded })
}
