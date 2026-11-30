import SwiftUI

struct PrimaryActionFooter<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button(action: action) {
            label().frame(maxWidth: .infinity)
        }
        .buttonStyle(PrimaryActionButtonStyle())
        .controlSize(.large)
        .padding(12)
        .background(.bar)
    }
}
