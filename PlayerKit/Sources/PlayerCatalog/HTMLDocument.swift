import Foundation
@preconcurrency import libxml2

/// A single HTML response. XPath results and the parsed tree live only for the current operation.
final class HTMLDocument {
    private let document: htmlDocPtr
    private let context: xmlXPathContextPtr

    init(_ bytes: Data) throws {
        let options = HTML_PARSE_NONET.rawValue | HTML_PARSE_NOERROR.rawValue | HTML_PARSE_NOWARNING.rawValue
        guard let document = bytes.withUnsafeBytes({ buffer in
            htmlReadMemory(
                buffer.baseAddress?.assumingMemoryBound(to: CChar.self),
                Int32(buffer.count), nil, nil, Int32(options)
            )
        }) else { throw CatalogError.invalidPage }

        guard let context = xmlXPathNewContext(document) else {
            xmlFreeDoc(document)
            throw CatalogError.invalidPage
        }
        self.document = document
        self.context = context
    }

    deinit {
        xmlXPathFreeContext(context)
        xmlFreeDoc(document)
    }

    func nodes(_ path: String, in node: xmlNodePtr? = nil) -> [xmlNodePtr] {
        context.pointee.node = node
        let result = path.withCString { value in
            value.withMemoryRebound(to: xmlChar.self, capacity: path.utf8.count + 1) {
                xmlXPathEvalExpression($0, context)
            }
        }
        guard let result else { return [] }
        defer { xmlXPathFreeObject(result) }
        guard let set = result.pointee.nodesetval?.pointee,
              let nodes = set.nodeTab else { return [] }
        return (0..<Int(set.nodeNr)).compactMap { nodes[$0] }
    }

    func text(_ path: String, in node: xmlNodePtr? = nil) -> String? {
        guard let content = content(path, in: node) else { return nil }
        let text = content.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return text.isEmpty ? nil : String(text.prefix(300))
    }

    func lines(in node: xmlNodePtr, limit: Int) -> [String] {
        guard let content = content(".", in: node) else { return [] }
        return content.split(whereSeparator: \.isNewline).prefix(limit).compactMap { line in
            let text = String(line.prefix(300)).trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        }
    }

    private func content(_ path: String, in node: xmlNodePtr?) -> String? {
        guard let match = nodes(path, in: node).first,
              let value = xmlNodeGetContent(match) else { return nil }
        defer { xmlFree(value) }
        return String(cString: value)
    }
}
