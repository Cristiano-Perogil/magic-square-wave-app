import SwiftUI

struct ConsoleCover: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 19)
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
