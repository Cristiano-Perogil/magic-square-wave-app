import SwiftUI

struct OperationStatusIndicator: View {
    let message: OperationStatusMessage
    var showDetails: (() -> Void)?
    var dismiss: (() -> Void)?
    @AccessibilityFocusState(for: .voiceOver) private var titleFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 8) {
                Text(message.title)
                    .font(AppFont.emphasizedSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($titleFocused)
                if let dismiss {
                    Button(action: dismiss) {
                        Image(systemName: "xmark")
                            .font(AppFont.control)
                            .frame(width: 44, height: 44, alignment: .trailing)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Fechar mensagem")
                }
            }
            .frame(minHeight: 44)
            Text(message.description)
                .font(AppFont.footnote)

            if let showDetails {
                Button(action: showDetails) {
                    Text("Ver detalhes")
                        .font(AppFont.footnote)
                        .underline()
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("operation-status-message")
        .padding(16)
        .foregroundStyle(AppColor.operationStatusText)
        .tint(AppColor.operationStatusText)
        .background(backgroundColor, in: .rect(cornerRadius: AppShape.panelRadius))
        .task(id: message.id) {
            guard !Task.isCancelled, message.claimAnnouncement() else { return }
            if BannerAccessibility.requiresFocus(hasDetails: showDetails != nil) {
                titleFocused = true
            } else {
                BannerAccessibility.announce(message)
            }
        }
    }

    private var backgroundColor: Color {
        switch message.kind {
        case .success: AppColor.operationSuccess
        case .warning: AppColor.operationWarning
        case .error: AppColor.operationError
        }
    }
}
