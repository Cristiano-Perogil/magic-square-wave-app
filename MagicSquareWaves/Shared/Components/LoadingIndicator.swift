import SwiftUI

struct LoadingIndicator: View {
    let label: String
    let showsLabel: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ label: String, showsLabel: Bool = true) {
        self.label = label
        self.showsLabel = showsLabel
    }

    var body: some View {
        HStack {
            ProgressView().accessibilityHidden(true)
            if showsLabel {
                Text(label)
                    .id(label)
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut, value: label)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }
}
