import AppKit
import PDFKit

enum ShapeKind: String, CaseIterable, Identifiable {
    case rectangle, oval, line, arrow

    var id: String { rawValue }

    var title: String { rawValue.capitalized }

    var systemImage: String {
        switch self {
        case .rectangle: return "rectangle"
        case .oval: return "circle"
        case .line: return "line.diagonal"
        case .arrow: return "arrow.up.right"
        }
    }
}

enum ObjectColor: String, CaseIterable, Identifiable {
    case black, red, blue, green, orange

    var id: String { rawValue }

    var title: String { rawValue.capitalized }

    var color: NSColor {
        switch self {
        case .black: return NSColor(srgbRed: 0.08, green: 0.08, blue: 0.08, alpha: 1)
        case .red: return NSColor(srgbRed: 0.86, green: 0.16, blue: 0.16, alpha: 1)
        case .blue: return NSColor(srgbRed: 0.10, green: 0.36, blue: 0.85, alpha: 1)
        case .green: return NSColor(srgbRed: 0.12, green: 0.60, blue: 0.25, alpha: 1)
        case .orange: return NSColor(srgbRed: 0.95, green: 0.55, blue: 0.10, alpha: 1)
        }
    }
}

enum EditableObject {
    static let coverName = "NightReader.Cover"
    static let textSizes: [CGFloat] = [4, 5, 6, 7, 8, 9, 10, 11, 12, 14, 16, 18, 20, 24, 28, 32, 36, 48, 64, 72]
    static let lineWidths: [CGFloat] = [1, 2, 4, 6]

    static func type(of annotation: PDFAnnotation) -> String {
        (annotation.type ?? "").replacingOccurrences(of: "/", with: "")
    }

    static func isEditable(_ annotation: PDFAnnotation) -> Bool {
        guard ["FreeText", "Square", "Circle", "Line", "Ink"].contains(type(of: annotation)) else { return false }
        return annotation.value(forAnnotationKey: .name) as? String != coverName
    }

    static func isText(_ annotation: PDFAnnotation) -> Bool {
        type(of: annotation) == "FreeText"
    }

    static func isLine(_ annotation: PDFAnnotation) -> Bool {
        type(of: annotation) == "Line"
    }
}

struct ObjectSnapshot {
    let bounds: CGRect
    let contents: String?
    let font: NSFont?
    let fontColor: NSColor?
    let color: NSColor
    let interiorColor: NSColor?
    let lineWidth: CGFloat
    let paths: [NSBezierPath]
    let start: CGPoint
    let end: CGPoint

    init(_ annotation: PDFAnnotation) {
        bounds = annotation.bounds
        contents = annotation.contents
        font = EditableObject.isText(annotation) ? annotation.font : nil
        fontColor = EditableObject.isText(annotation) ? annotation.fontColor : nil
        color = annotation.color
        interiorColor = annotation.interiorColor
        lineWidth = annotation.border?.lineWidth ?? 1
        paths = (annotation.paths ?? []).compactMap { $0.copy() as? NSBezierPath }
        start = annotation.startPoint
        end = annotation.endPoint
    }

    func apply(to annotation: PDFAnnotation) {
        annotation.bounds = bounds
        annotation.contents = contents
        if let font { annotation.font = font }
        if let fontColor { annotation.fontColor = fontColor }
        annotation.color = color
        annotation.interiorColor = interiorColor
        let border = PDFBorder()
        border.lineWidth = lineWidth
        annotation.border = border
        if EditableObject.type(of: annotation) == "Ink" {
            (annotation.paths ?? []).forEach { annotation.remove($0) }
            paths.compactMap { $0.copy() as? NSBezierPath }.forEach { annotation.add($0) }
        }
        if EditableObject.isLine(annotation) {
            annotation.startPoint = start
            annotation.endPoint = end
        }
    }
}

enum TextFonts {
    static let systemFamily = "System"

    private static let preferred = [
        "Helvetica Neue", "Arial", "Avenir Next", "Futura", "Gill Sans", "Verdana",
        "Times New Roman", "Georgia", "Palatino", "Baskerville", "Hoefler Text",
        "Courier New", "Menlo"
    ]

    static var common: [String] {
        let installed = Set(NSFontManager.shared.availableFontFamilies)
        return [systemFamily] + preferred.filter { installed.contains($0) }
    }

    static var all: [String] {
        NSFontManager.shared.availableFontFamilies
            .filter { !$0.hasPrefix(".") }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    static func family(of font: NSFont?) -> String {
        guard let font, let family = font.familyName, !family.hasPrefix(".") else { return systemFamily }
        return family
    }

    static func font(family: String, size: CGFloat, traits: NSFontTraitMask = []) -> NSFont {
        let base: NSFont
        if family == systemFamily {
            base = .systemFont(ofSize: size)
        } else {
            base = NSFontManager.shared.font(withFamily: family, traits: [], weight: 5, size: size) ?? .systemFont(ofSize: size)
        }
        return apply(traits, to: base)
    }

    static func traits(of font: NSFont?) -> NSFontTraitMask {
        guard let font else { return [] }
        return NSFontManager.shared.traits(of: font).intersection([.boldFontMask, .italicFontMask])
    }

    static func apply(_ traits: NSFontTraitMask, to font: NSFont) -> NSFont {
        var result = font
        if traits.contains(.boldFontMask) {
            result = NSFontManager.shared.convert(result, toHaveTrait: .boldFontMask)
        }
        if traits.contains(.italicFontMask) {
            result = NSFontManager.shared.convert(result, toHaveTrait: .italicFontMask)
        }
        return result
    }

    static var defaultFont: NSFont {
        let defaults = UserDefaults.standard
        let family = defaults.string(forKey: "textFontFamily") ?? systemFamily
        let size = defaults.double(forKey: "textFontSize")
        return font(family: family, size: size > 0 ? CGFloat(size) : 14)
    }

    static func remember(_ font: NSFont) {
        UserDefaults.standard.set(family(of: font), forKey: "textFontFamily")
        UserDefaults.standard.set(Double(font.pointSize), forKey: "textFontSize")
    }
}

enum TextBoxLayout {
    static func size(for text: String, font: NSFont, maxWidth: CGFloat = 320) -> CGSize {
        let rect = (text as NSString).boundingRect(
            with: CGSize(width: maxWidth, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font]
        )
        return CGSize(width: ceil(rect.width) + 12, height: ceil(rect.height) + 8)
    }

    static func makeTextBox(text: String, font: NSFont, color: NSColor, bounds: CGRect) -> PDFAnnotation {
        let annotation = PDFAnnotation(bounds: bounds, forType: .freeText, withProperties: nil)
        annotation.contents = text
        annotation.font = font
        annotation.fontColor = color
        annotation.color = .clear
        annotation.alignment = .left
        let border = PDFBorder()
        border.lineWidth = 0
        annotation.border = border
        annotation.userName = NSFullUserName()
        annotation.modificationDate = Date()
        return annotation
    }
}

extension PDFController {
    func editableObject(at point: CGPoint, on page: PDFPage) -> PDFAnnotation? {
        page.annotations.reversed().first {
            EditableObject.isEditable($0) && $0.bounds.insetBy(dx: -4, dy: -4).contains(point)
        }
    }

    private var placement: (page: PDFPage, center: CGPoint)? {
        guard let page = pdfView.currentPage else { return nil }
        let pageBox = page.bounds(for: pdfView.displayBox)
        let visible = pdfView.convert(pdfView.bounds, to: page).intersection(pageBox)
        let area = visible.isNull || visible.isEmpty ? pageBox : visible
        return (page, CGPoint(x: area.midX, y: area.midY))
    }

    func addTextBox() {
        guard canAnnotate, let placement,
              let text = TextPrompt.ask(title: "Add Text", confirm: "Add"),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }

        let font = TextFonts.defaultFont
        let size = TextBoxLayout.size(for: text, font: font)
        let bounds = CGRect(x: placement.center.x - size.width / 2, y: placement.center.y - size.height / 2,
                            width: size.width, height: size.height)
        let annotation = TextBoxLayout.makeTextBox(text: text, font: font, color: ObjectColor.black.color, bounds: bounds)
        insertObjects([(annotation, placement.page)], actionName: "Add Text")
    }

    func editText(_ annotation: PDFAnnotation) {
        guard let text = TextPrompt.ask(title: "Edit Text", initial: annotation.contents ?? ""),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        modify(annotation, actionName: "Edit Text") {
            annotation.contents = text
            resizeTextBox(annotation)
        }
    }

    func setTextSize(_ size: CGFloat, for annotation: PDFAnnotation) {
        modify(annotation, actionName: "Text Size") {
            let font = (annotation.font ?? .systemFont(ofSize: size)).withSize(size)
            annotation.font = font
            TextFonts.remember(font)
            resizeTextBox(annotation)
        }
    }

    func askForTextSize(for annotation: PDFAnnotation) {
        let current = Int((annotation.font?.pointSize ?? 14).rounded())
        guard let size = NumberPrompt.ask(title: "Text Size", message: "Size in points (4–400):",
                                          initial: current, range: 4...400, confirm: "Apply") else { return }
        setTextSize(CGFloat(size), for: annotation)
    }

    func setFontFamily(_ family: String, for annotation: PDFAnnotation) {
        modify(annotation, actionName: "Font") {
            let current = annotation.font
            let font = TextFonts.font(family: family, size: current?.pointSize ?? 14, traits: TextFonts.traits(of: current))
            annotation.font = font
            TextFonts.remember(font)
            resizeTextBox(annotation)
        }
    }

    func toggleFontTrait(_ trait: NSFontTraitMask, for annotation: PDFAnnotation) {
        modify(annotation, actionName: trait == .boldFontMask ? "Bold" : "Italic") {
            let current = annotation.font ?? .systemFont(ofSize: 14)
            var traits = TextFonts.traits(of: current)
            if traits.contains(trait) { traits.remove(trait) } else { traits.insert(trait) }
            annotation.font = TextFonts.font(family: TextFonts.family(of: current), size: current.pointSize, traits: traits)
            resizeTextBox(annotation)
        }
    }

    private func resizeTextBox(_ annotation: PDFAnnotation) {
        let font = annotation.font ?? .systemFont(ofSize: 14)
        let size = TextBoxLayout.size(for: annotation.contents ?? "", font: font, maxWidth: max(annotation.bounds.width, 320))
        let top = annotation.bounds.maxY
        annotation.bounds = CGRect(x: annotation.bounds.minX, y: top - size.height, width: size.width, height: size.height)
    }

    func setColor(_ color: ObjectColor, for annotation: PDFAnnotation) {
        modify(annotation, actionName: "Color") {
            if EditableObject.isText(annotation) {
                annotation.fontColor = color.color
            } else {
                annotation.color = color.color
            }
        }
    }

    func setLineWidth(_ width: CGFloat, for annotation: PDFAnnotation) {
        modify(annotation, actionName: "Line Width") {
            let border = PDFBorder()
            border.lineWidth = width
            annotation.border = border
        }
    }

    func flipLine(_ annotation: PDFAnnotation) {
        modify(annotation, actionName: "Flip") {
            let height = annotation.bounds.height
            let start = annotation.startPoint
            let end = annotation.endPoint
            annotation.startPoint = CGPoint(x: start.x, y: height - start.y)
            annotation.endPoint = CGPoint(x: end.x, y: height - end.y)
        }
    }

    func addShape(_ kind: ShapeKind) {
        guard canAnnotate, let placement else { return }
        let size = CGSize(width: 160, height: kind == .rectangle || kind == .oval ? 100 : 80)
        let bounds = CGRect(x: placement.center.x - size.width / 2, y: placement.center.y - size.height / 2,
                            width: size.width, height: size.height)

        let annotation: PDFAnnotation
        switch kind {
        case .rectangle:
            annotation = PDFAnnotation(bounds: bounds, forType: .square, withProperties: nil)
        case .oval:
            annotation = PDFAnnotation(bounds: bounds, forType: .circle, withProperties: nil)
        case .line, .arrow:
            annotation = PDFAnnotation(bounds: bounds, forType: .line, withProperties: nil)
            annotation.startPoint = CGPoint(x: 6, y: 6)
            annotation.endPoint = CGPoint(x: size.width - 6, y: size.height - 6)
            annotation.startLineStyle = .none
            annotation.endLineStyle = kind == .arrow ? .closedArrow : .none
        }

        annotation.color = ObjectColor.red.color
        let border = PDFBorder()
        border.lineWidth = 2
        annotation.border = border
        annotation.userName = NSFullUserName()
        annotation.modificationDate = Date()
        insertObjects([(annotation, placement.page)], actionName: "Add \(kind.title)")
    }

    func addSignature(useSaved: Bool) {
        guard canAnnotate, let placement else { return }
        let strokes: [[CGPoint]]
        if useSaved, let saved = SignatureStore.saved {
            strokes = saved
        } else {
            guard let drawn = SignaturePad.capture() else { return }
            strokes = drawn
        }
        guard let annotation = SignatureBuilder.annotation(from: strokes, center: placement.center, width: 180) else { return }
        insertObjects([(annotation, placement.page)], actionName: "Add Signature")
    }

    func replaceSelectedText() {
        guard canAnnotate, let selection = pdfView.currentSelection, let page = selection.pages.first else { return }
        let original = selection.string ?? ""
        guard !original.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }

        let rects = selection.selectionsByLine()
            .filter { $0.pages.first == page }
            .map { $0.bounds(for: page) }
            .filter { $0.width > 0.5 && $0.height > 0.5 }
        guard let first = rects.first else { return }

        guard let replacement = TextPrompt.ask(
            title: "Replace Text",
            message: "Your text is placed over the original on a matching background. The original words remain in the file underneath, so don’t use this to hide private information.",
            initial: original,
            confirm: "Replace"
        ) else { return }

        let area = rects.dropFirst().reduce(first) { $0.union($1) }.insetBy(dx: -1, dy: -1)
        let cover = PDFAnnotation(bounds: area, forType: .square, withProperties: nil)
        cover.color = .white
        cover.interiorColor = .white
        let coverBorder = PDFBorder()
        coverBorder.lineWidth = 0
        cover.border = coverBorder
        _ = cover.setValue(EditableObject.coverName, forAnnotationKey: .name)

        let lineHeight = rects.map(\.height).min() ?? 12
        let attributes = selection.attributedString.flatMap { $0.length > 0 ? $0.attributes(at: 0, effectiveRange: nil) : nil }
        let sourceFont = attributes?[.font] as? NSFont
        let font = sourceFont ?? NSFont(name: "Times New Roman", size: max(6, lineHeight * 0.7)) ?? .systemFont(ofSize: max(6, lineHeight * 0.7))
        let textColor = (attributes?[.foregroundColor] as? NSColor) ?? ObjectColor.black.color
        let size = TextBoxLayout.size(for: replacement, font: font, maxWidth: max(area.width, 40))
        let textBounds = CGRect(x: area.minX - 2, y: area.maxY - size.height + 3, width: size.width, height: size.height)
        let text = TextBoxLayout.makeTextBox(text: replacement, font: font, color: textColor, bounds: textBounds)

        insertObjects([(cover, page), (text, page)], actionName: "Replace Text")
        pdfView.clearSelection()
    }

    func deleteObject(_ annotation: PDFAnnotation) {
        guard let page = annotation.page else { return }
        removeObject(annotation, from: page)
        undoManager?.setActionName("Delete")
    }

    func applyGeometry(_ annotation: PDFAnnotation, bounds: CGRect, base: ObjectSnapshot) {
        annotation.bounds = bounds
        let scaleX = bounds.width / max(base.bounds.width, 1)
        let scaleY = bounds.height / max(base.bounds.height, 1)

        if EditableObject.type(of: annotation) == "Ink" {
            (annotation.paths ?? []).forEach { annotation.remove($0) }
            let transform = AffineTransform(scaleByX: scaleX, byY: scaleY)
            base.paths.compactMap { $0.copy() as? NSBezierPath }.forEach {
                $0.transform(using: transform)
                annotation.add($0)
            }
        }
        if EditableObject.isLine(annotation) {
            annotation.startPoint = CGPoint(x: base.start.x * scaleX, y: base.start.y * scaleY)
            annotation.endPoint = CGPoint(x: base.end.x * scaleX, y: base.end.y * scaleY)
        }
        if let page = annotation.page { pdfView.annotationsChanged(on: page) }
    }

    func commitGeometry(_ annotation: PDFAnnotation, base: ObjectSnapshot, resized: Bool) {
        guard annotation.bounds != base.bounds else { return }
        annotation.modificationDate = Date()
        registerRestore(of: annotation, to: base)
        undoManager?.setActionName(resized ? "Resize" : "Move")
    }

    private func modify(_ annotation: PDFAnnotation, actionName: String, change: () -> Void) {
        let snapshot = ObjectSnapshot(annotation)
        change()
        annotation.modificationDate = Date()
        registerRestore(of: annotation, to: snapshot)
        undoManager?.setActionName(actionName)
        if let page = annotation.page { pdfView.annotationsChanged(on: page) }
    }

    private func restore(_ annotation: PDFAnnotation, to snapshot: ObjectSnapshot) {
        let current = ObjectSnapshot(annotation)
        snapshot.apply(to: annotation)
        registerRestore(of: annotation, to: current)
        if let page = annotation.page { pdfView.annotationsChanged(on: page) }
    }

    private func registerRestore(of annotation: PDFAnnotation, to snapshot: ObjectSnapshot) {
        undoManager?.registerUndo(withTarget: self) { $0.restore(annotation, to: snapshot) }
    }

    private func insertObjects(_ items: [(PDFAnnotation, PDFPage)], actionName: String) {
        undoManager?.beginUndoGrouping()
        items.forEach { addObject($0.0, to: $0.1) }
        undoManager?.endUndoGrouping()
        undoManager?.setActionName(actionName)
    }

    private func addObject(_ annotation: PDFAnnotation, to page: PDFPage) {
        page.addAnnotation(annotation)
        undoManager?.registerUndo(withTarget: self) { $0.removeObject(annotation, from: page) }
    }

    private func removeObject(_ annotation: PDFAnnotation, from page: PDFPage) {
        page.removeAnnotation(annotation)
        undoManager?.registerUndo(withTarget: self) { $0.addObject(annotation, to: page) }
    }
}
