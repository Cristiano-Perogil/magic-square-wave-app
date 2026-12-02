import SwiftUI

struct ConsoleCover: View {
    var cornerRadius: CGFloat = 19

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .fill(
                LinearGradient(
                    colors: [AppColor.coverStart, AppColor.coverEnd],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay {
                GeometryReader { geometry in
                    Image(systemName: "gamecontroller.fill")
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(AppColor.accent)
                        .frame(width: geometry.size.width * 0.42)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .accessibilityHidden(true)
    }
}
