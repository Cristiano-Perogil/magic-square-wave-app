import Foundation

enum PlaylistGenerationError: LocalizedError {
    case unavailable, localGames, evidence(String), phase(String), empty, invalidRoute

    var errorDescription: String? {
        switch self {
        case .unavailable: "O modelo local está indisponível neste dispositivo."
        case .localGames: "Use o nome dos jogos como aparece na biblioteca. A geração precisa dos álbuns instalados."
        case let .evidence(game): "As fontes consultadas ainda não permitiram estruturar a cronologia de \(game)."
        case let .phase(id): "A fase \(id) não foi confirmada nas fontes de gameplay encontradas."
        case .empty: "Nenhuma faixa da biblioteca pôde ser associada à cronologia."
        case .invalidRoute: "Indique a fase inicial do portal e os dois jogos na ordem desejada."
        }
    }
}
