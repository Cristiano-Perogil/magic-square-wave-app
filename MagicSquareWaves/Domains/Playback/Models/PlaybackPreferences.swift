import Foundation

struct PlaybackPreferences {
    private static let loopKey = "playback.loopEnabled"
    private static let advanceKey = "playback.advanceAfterTrack"
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        defaults.register(defaults: [Self.loopKey: true, Self.advanceKey: false])
    }

    var loopEnabled: Bool {
        get { defaults.bool(forKey: Self.loopKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.loopKey) }
    }

    var advanceAfterTrack: Bool {
        get { defaults.bool(forKey: Self.advanceKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.advanceKey) }
    }
}
