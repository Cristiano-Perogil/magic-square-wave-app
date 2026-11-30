enum TrackCountLabel {
    static func text(_ count: Int) -> String {
        count == 1 ? "1 faixa" : "\(count) faixas"
    }
}
