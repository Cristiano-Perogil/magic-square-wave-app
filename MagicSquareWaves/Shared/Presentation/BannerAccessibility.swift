import Accessibility
import Foundation

enum BannerAccessibility {
    static func requiresFocus(hasDetails: Bool) -> Bool {
        hasDetails
    }

    static func announce(_ message: OperationStatusMessage) {
        var text = AttributedString("\(message.title). \(message.description)")
        text.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(text).post()
    }
}
