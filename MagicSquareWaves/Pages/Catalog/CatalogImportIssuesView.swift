import SwiftUI

struct CatalogImportIssuesView: View {
    let issues: [String]

    var body: some View {
        List(Array(issues.enumerated()), id: \.offset) { _, issue in
            Text(issue)
        }
        .overlay {
            if issues.isEmpty { ContentUnavailableView("Sem avisos de importação", systemImage: "checkmark.circle") }
        }
        .navigationTitle("Avisos de importação")
        .navigationBarTitleDisplayMode(.inline)
    }
}
