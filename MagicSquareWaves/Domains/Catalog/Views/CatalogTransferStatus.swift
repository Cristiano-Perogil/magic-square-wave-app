import PlayerCatalog
import SwiftUI

struct CatalogTransferStatus: View {
    let state: CatalogDownloadState

    var body: some View {
        switch state {
        case .ready:
            EmptyView()
        case let .downloading(bytes, expected):
            if let expected, expected > 0 {
                let fraction = Double(min(bytes, expected)) / Double(expected)
                ProgressIndicator(label: "Baixando · \(Int(fraction * 100))%", fraction: fraction,
                                  detail: ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
            } else {
                LoadingIndicator("Baixando · \(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))")
            }
        case .importing:
            LoadingIndicator("Validando e importando faixas")
        case .normalizingTitles:
            LoadingIndicator("Normalizando nomes das faixas")
        case .available:
            EmptyView()
        case let .interrupted(message, _, _):
            Label(message, systemImage: "exclamationmark.circle")
                .foregroundStyle(AppColor.secondaryText)
        }
    }
}
