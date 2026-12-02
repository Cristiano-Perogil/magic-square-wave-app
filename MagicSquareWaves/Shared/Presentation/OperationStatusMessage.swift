import Foundation

final class OperationStatusMessage: Identifiable {
    enum Kind {
        case success, warning, error
    }

    let id = UUID()
    let kind: Kind
    let title: String
    let description: String
    @MainActor private var wasAnnounced = false

    init(kind: Kind, title: String, description: String) {
        self.kind = kind
        self.title = title
        self.description = description
    }

    @MainActor
    func claimAnnouncement() -> Bool {
        guard !wasAnnounced else { return false }
        wasAnnounced = true
        return true
    }
}
