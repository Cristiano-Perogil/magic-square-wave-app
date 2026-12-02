import Accessibility
import SwiftUI

struct OperationStatusIndicator: View {
    let message: OperationStatusMessage
    var showDetails: (() -> Void)?
    var dismiss: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(message.title)
                        .font(AppFont.emphasizedSecondary)
                    Text(message.description)
                        .font(AppFont.footnote)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("operation-status-message")

                if let showDetails {
                    Button("Ver detalhes", action: showDetails)
                        .font(AppFont.footnote)
                        .underline()
                        .frame(minHeight: 44)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let dismiss {
                Button(action: dismiss) {
                    Image(systemName: "xmark")
                        .font(AppFont.control)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Fechar mensagem")
            }
        }
        .padding(12)
        .foregroundStyle(AppColor.operationStatusText)
        .tint(AppColor.operationStatusText)
        .background(backgroundColor, in: .rect(cornerRadius: AppShape.panelRadius))
        .task(id: message.id) {
            guard !Task.isCancelled, message.claimAnnouncement() else { return }
            var announcement = AttributedString("\(message.title). \(message.description)")
            announcement.accessibilitySpeechAnnouncementPriority = .high
            AccessibilityNotification.Announcement(announcement).post()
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

struct OperationStatusPlacement: ViewModifier {
    let message: OperationStatusMessage?
    let isTop: Bool
    var showDetails: (() -> Void)?
    var dismiss: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        Group {
            if isTop {
                content.safeAreaInset(edge: .top, spacing: 0) { banner }
            } else {
                content.overlay(alignment: .bottom) { banner }
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: message?.id)
    }

    @ViewBuilder
    private var banner: some View {
        if let message {
            OperationStatusIndicator(message: message, showDetails: showDetails, dismiss: dismiss)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .id(message.id)
                .transition(.opacity)
        }
    }
}
