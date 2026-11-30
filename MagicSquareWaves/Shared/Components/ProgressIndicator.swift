import SwiftUI

struct ProgressIndicator: View {
    let label: String
    let fraction: Double
    let detail: String

    var body: some View {
        ProgressView(value: fraction) {
            Text(label)
        } currentValueLabel: {
            Text(detail)
        }
    }
}
