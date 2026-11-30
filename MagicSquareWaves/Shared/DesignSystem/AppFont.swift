import SwiftUI

enum AppFont {
    static let secondary = Font.subheadline
    static let emphasizedSecondary = Font.subheadline.weight(.semibold)
    static let action = Font.subheadline.bold()
    static let control = Font.body.weight(.semibold)
    static let caption = Font.caption
    static let elapsed = Font.caption.monospacedDigit()
    static let sectionIcon = Font.title2
    static let collectionTitle = Font.title2.bold()
    static let headline = Font.headline
    static let playerTitle = Font.title.bold()
    static let footnote = Font.footnote
    static let largeIcon = Font.largeTitle

    static func playbackIcon(large: Bool) -> Font {
        .system(size: large ? 28 : 17, weight: .semibold)
    }

    static func navigationIcon(large: Bool) -> Font {
        .system(size: large ? 25 : 17, weight: .semibold)
    }
}
