import Foundation
import Observation

@MainActor @Observable
final class AppNotices {
    struct Notice: Identifiable {
        let id = UUID()
        let title: String
        let message: String
        var issues: [String] = []
    }

    var current: Notice?

    func show(_ title: String, _ message: String) {
        current = Notice(title: title, message: message)
    }
}
