import Foundation

struct LibraryImportFeedback: Identifiable {
    let message: OperationStatusMessage
    let issues: [String]
    var id: UUID { message.id }

    init(added: Int, duplicates: Int, issues: [String]) {
        self.issues = issues
        let problemCount = issues.count == 1 ? "1 problema" : "\(issues.count) problemas"

        if added > 0 {
            let imported = added == 1 ? "1 faixa adicionada." : "\(added) faixas adicionadas."
            var summary = [imported]
            if duplicates > 0 {
                summary.append(duplicates == 1
                    ? "1 faixa repetida não foi adicionada."
                    : "\(duplicates) faixas repetidas não foram adicionadas.")
            }
            if !issues.isEmpty { summary.append("Houve \(problemCount) na importação.") }
            message = .init(
                kind: issues.isEmpty ? .success : .warning,
                title: issues.isEmpty ? "Importação concluída" : "Importação com avisos",
                description: summary.joined(separator: " ")
            )
        } else if issues.isEmpty {
            let summary = duplicates > 0
                ? "Nenhuma faixa foi adicionada porque todas as faixas selecionadas estão na biblioteca."
                : "Os arquivos selecionados não continham faixas para adicionar."
            message = .init(kind: .success, title: "Nenhuma faixa nova", description: summary)
        } else if duplicates > 0 {
            let existing = duplicates == 1
                ? "1 faixa já estava na biblioteca."
                : "\(duplicates) faixas já estavam na biblioteca."
            message = .init(
                kind: .warning, title: "Importação com avisos",
                description: "Nenhuma faixa nova foi adicionada. \(existing) Houve \(problemCount) na importação."
            )
        } else {
            message = .init(
                kind: .error, title: "Falha na importação",
                description: "Nenhuma faixa foi adicionada porque houve \(problemCount) na importação."
            )
        }
    }

    init(error: Error) {
        message = .init(kind: .error, title: "Falha na importação", description: error.localizedDescription)
        issues = []
    }
}
