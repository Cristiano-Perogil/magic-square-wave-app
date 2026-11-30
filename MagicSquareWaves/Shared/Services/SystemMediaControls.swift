import MediaPlayer
import PlayerDomain
import UIKit

@MainActor
protocol SystemPlaybackControlling: AnyObject, Sendable {
    var isPlaying: Bool { get }
    func togglePlayback() async
    func next() async
    func previous() async
}

@MainActor
enum SystemMediaControls {
    static func connect(to player: any SystemPlaybackControlling) {
        let commands = MPRemoteCommandCenter.shared()
        commands.playCommand.addTarget { [weak player] _ in
            Task { @MainActor in if player?.isPlaying == false { await player?.togglePlayback() } }
            return .success
        }
        commands.pauseCommand.addTarget { [weak player] _ in
            Task { @MainActor in if player?.isPlaying == true { await player?.togglePlayback() } }
            return .success
        }
        commands.nextTrackCommand.addTarget { [weak player] _ in
            Task { @MainActor in await player?.next() }
            return .success
        }
        commands.previousTrackCommand.addTarget { [weak player] _ in
            Task { @MainActor in await player?.previous() }
            return .success
        }
    }

    static func publish(track: Track?, album: String, artworkURL: URL?, elapsed: TimeInterval,
                        isPlaying: Bool, canGoNext: Bool) {
        let center = MPNowPlayingInfoCenter.default()
        guard let track else {
            center.nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyAlbumTitle: album,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if let url = artworkURL, let image = UIImage(contentsOfFile: url.path) {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { @Sendable size in
                guard size != image.size, size.width > 0, size.height > 0 else { return image }
                return image.preparingThumbnail(of: size) ?? image
            }
        }
        center.nowPlayingInfo = info
        let commands = MPRemoteCommandCenter.shared()
        commands.nextTrackCommand.isEnabled = canGoNext
        commands.previousTrackCommand.isEnabled = true
    }
}
