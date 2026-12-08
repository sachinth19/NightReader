import AppKit
import PDFKit

enum MarkupStyle: String, CaseIterable, Identifiable {
    case highlight
    case underline
    case strikethrough

    var id: String { rawValue }

    var title: String {
        switch self {
        case .highlight: return "Highlight"
        case .underline: return "Underline"
        case .strikethrough: return "Strikethrough"
        }
    }

    var systemImage: String {
        switch self {
        case .highlight: return "highlighter"
        case .underline: return "underline"
        case .strikethrough: return "strikethrough"
        }
    }

    var subtype: PDFAnnotationSubtype {
        switch self {
        case .highlight: return .highlight
        case .underline: return .underline
        case .strikethrough: return .strikeOut
        }
    }

    init?(annotation: PDFAnnotation) {
        let type = (annotation.type ?? "").replacingOccurrences(of: "/", with: "")
        guard let match = MarkupStyle.allCases.first(where: {
            $0.subtype.rawValue.replacingOccurrences(of: "/", with: "") == type
        }) else { return nil }
        self = match
    }
}

enum MarkupColor: String, CaseIterable, Identifiable {
    case yellow, green, blue, pink, purple

    static let defaultsKey = "markupColor"

    static var current: MarkupColor {
        UserDefaults.standard.string(forKey: defaultsKey).flatMap(MarkupColor.init(rawValue:)) ?? .yellow
    }

    var id: String { rawValue }

    var title: String { rawValue.capitalized }

    var base: NSColor {
        switch self {
        case .yellow: return NSColor(srgbRed: 1.00, green: 0.82, blue: 0.10, alpha: 1)
        case .green: return NSColor(srgbRed: 0.30, green: 0.80, blue: 0.35, alpha: 1)
        case .blue: return NSColor(srgbRed: 0.25, green: 0.60, blue: 1.00, alpha: 1)
        case .pink: return NSColor(srgbRed: 1.00, green: 0.40, blue: 0.65, alpha: 1)
        case .purple: return NSColor(srgbRed: 0.65, green: 0.45, blue: 1.00, alpha: 1)
        }
    }

    func annotationColor(for style: MarkupStyle) -> NSColor {
        style == .highlight ? base.withAlphaComponent(0.45) : base.blended(withFraction: 0.25, of: .black) ?? base
    }
}

struct MarkupItem: Identifiable {
    let annotation: PDFAnnotation
    let page: PDFPage
    let pageIndex: Int
    let style: MarkupStyle
    let text: String

    var id: ObjectIdentifier { ObjectIdentifier(annotation) }

    var note: String? {
        guard let contents = annotation.contents?.trimmingCharacters(in: .whitespacesAndNewlines),
              !contents.isEmpty else { return nil }
        return contents
    }

    var color: NSColor {
        (annotation.color.usingColorSpace(.sRGB) ?? annotation.color).withAlphaComponent(1)
    }
}
