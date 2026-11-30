import Foundation

enum NESPlaylistTitles {
    static func references(_ data: Data) -> [TrackTitleReference] {
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) else {
            return []
        }
        return text.split(whereSeparator: \.isNewline).prefix(512).compactMap { line in
            let row = line.trimmingCharacters(in: CharacterSet.whitespaces.union(.init(charactersIn: "\u{FEFF}")))
            guard !row.hasPrefix("#"), row.utf8.count <= 2_048 else { return nil }
            let fields = trackFields(row)
            guard fields.count == 3 else { return nil }
            let location = fields[0].components(separatedBy: "::")
            guard location.count == 1 || location.count == 2 && location[1].lowercased() == "nsf",
                  let filename = location.first,
                  (filename as NSString).pathExtension.lowercased() == "nsf",
                  !filename.contains("/"), !filename.contains("\\"),
                  let trackIndex = index(fields[1]) else { return nil }
            return TrackTitleReference(filename: filename, title: fields[2], trackIndex: trackIndex)
        }
    }

    private static func index(_ text: String) -> Int? {
        if text.hasPrefix("$"), let value = Int(text.dropFirst(), radix: 16), (0..<255).contains(value) {
            return value
        }
        guard let number = Int(text), (1...255).contains(number) else { return nil }
        return number - 1
    }

    private static func trackFields(_ row: String) -> [String] {
        var fields: [String] = []
        var field = ""
        var escaped = false
        for position in row.indices {
            let character = row[position]
            if escaped {
                field.append(character)
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == "," {
                if fields.count == 2 {
                    // The GME playlist convention uses a numeric time, '-' or an empty field after a title.
                    let next = row[row.index(after: position)...].first { !$0.isWhitespace }
                    if let next, next != ",", next != "-", next.asciiValue.map({ (48...57).contains($0) }) != true {
                        field.append(character)
                        continue
                    }
                }
                fields.append(field.trimmingCharacters(in: .whitespaces))
                if fields.count == 3 { return fields }
                field = ""
            } else {
                field.append(character)
            }
        }
        if !escaped { fields.append(field.trimmingCharacters(in: .whitespaces)) }
        return fields
    }
}
