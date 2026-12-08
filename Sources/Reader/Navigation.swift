import PDFKit

struct OutlineNode: Identifiable {
    let id = UUID()
    let title: String
    let destination: PDFDestination?
    let pageIndex: Int?
    let children: [OutlineNode]?

    static func tree(for document: PDFDocument) -> [OutlineNode] {
        guard let root = document.outlineRoot else { return [] }
        return nodes(under: root, in: document)
    }

    private static func nodes(under parent: PDFOutline, in document: PDFDocument) -> [OutlineNode] {
        (0..<parent.numberOfChildren).compactMap { index in
            guard let item = parent.child(at: index) else { return nil }
            let destination = item.destination ?? (item.action as? PDFActionGoTo)?.destination
            let children = nodes(under: item, in: document)
            let title = item.label?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return OutlineNode(
                title: title.isEmpty ? "Untitled" : title,
                destination: destination,
                pageIndex: destination?.page.map { document.index(for: $0) },
                children: children.isEmpty ? nil : children
            )
        }
    }
}

struct SearchResult: Identifiable {
    enum Source {
        case text(PDFSelection)
        case note(PDFAnnotation)
    }

    let id = UUID()
    let source: Source
    let pageIndex: Int
    let before: String
    let match: String
    let after: String

    var isNote: Bool {
        if case .note = source { return true }
        return false
    }

    static func excerpt(of text: String, around match: String, caseSensitive: Bool,
                        radius: Int = 48) -> (before: String, match: String, after: String) {
        let flattened = text.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        let options: String.CompareOptions = caseSensitive ? [] : [.caseInsensitive, .diacriticInsensitive]

        guard let range = flattened.range(of: match, options: options) else {
            return ("", String(flattened.prefix(radius * 2)), "")
        }

        let start = flattened.index(range.lowerBound, offsetBy: -radius, limitedBy: flattened.startIndex) ?? flattened.startIndex
        let end = flattened.index(range.upperBound, offsetBy: radius, limitedBy: flattened.endIndex) ?? flattened.endIndex
        let before = (start > flattened.startIndex ? "…" : "") + flattened[start..<range.lowerBound]
        let after = flattened[range.upperBound..<end] + (end < flattened.endIndex ? "…" : "")
        return (before, String(flattened[range]), String(after))
    }
}
