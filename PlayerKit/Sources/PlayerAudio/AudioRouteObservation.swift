#if os(iOS)
import AVFAudio
import Foundation

/// Scope system callbacks to one decoder session. Notifications can arrive off the audio actor.
final class AudioRouteObservation {
    private let delivery: Task<Void, Never>
    private var tokens: [NSObjectProtocol] = []

    init(engine: AVAudioEngine, receive: @escaping @Sendable (AudioPlayback.SystemChange) async -> Void) {
        let (changes, continuation) = AsyncStream.makeStream(of: AudioPlayback.SystemChange.self)
        delivery = Task {
            for await change in changes { await receive(change) }
        }
        let center = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()
        tokens.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { _ in
            continuation.yield(.configuration)
        })
        tokens.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: session, queue: nil) { note in
            guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt else { return }
            switch AVAudioSession.RouteChangeReason(rawValue: raw) {
            case .newDeviceAvailable: continuation.yield(.outputConnected)
            case .oldDeviceUnavailable:
                guard let previous = note.userInfo?[AVAudioSessionRouteChangePreviousRouteKey] as? AVAudioSessionRouteDescription,
                      !Set(previous.outputs.map(\.uid)).isSubset(of: Set(session.currentRoute.outputs.map(\.uid))) else { return }
                continuation.yield(.outputRemoved)
            default: break
            }
        })
        if #available(iOS 27, *) {
            tokens.append(center.addObserver(forName: AVAudioSession.didBecomeInactiveNotification, object: session, queue: nil) { note in
                guard let context = note.userInfo?[AVAudioSession.deactivationContextKey] as? AVAudioSession.DeactivationContext,
                      context.source == .system else { return }
                continuation.yield(.interruptionBegan)
            })
            tokens.append(center.addObserver(forName: AVAudioSession.resumptionRecommendationNotification, object: session, queue: nil) { note in
                guard let context = note.userInfo?[AVAudioSession.resumptionContextKey] as? AVAudioSession.ResumptionContext else { return }
                continuation.yield(.interruptionEnded(shouldResume: context.recommendation == .shouldResume))
            })
        } else {
            tokens.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: session, queue: nil) { note in
                guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt else { return }
                switch AVAudioSession.InterruptionType(rawValue: raw) {
                case .began:
                    continuation.yield(.interruptionBegan)
                case .ended:
                    let options = AVAudioSession.InterruptionOptions(
                        rawValue: note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                    )
                    continuation.yield(.interruptionEnded(shouldResume: options.contains(.shouldResume)))
                default: break
                }
            })
        }
    }

    deinit {
        delivery.cancel()
        for token in tokens { NotificationCenter.default.removeObserver(token) }
    }
}
#endif
