import AppKit
import PDFKit

final class ReaderPDFView: PDFView {
    weak var controller: PDFController?

    private struct ObjectDrag {
        let annotation: PDFAnnotation
        let page: PDFPage
        let origin: CGPoint
        let base: ObjectSnapshot
        let resizing: Bool
    }

    private var drag: ObjectDrag?
    private var hoverArea: NSTrackingArea?
    private var snapshotStart: NSPoint?
    private var snapshotBand: CAShapeLayer?
    lazy var linkPreview = LinkPreview(pdfView: self)

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero,
                                  options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        if controller?.isSnapshotMode == true {
            NSCursor.crosshair.set()
            return
        }
        if drag == nil { linkPreview.mouseMoved(event) }
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53, let controller, controller.isSnapshotMode {
            controller.isSnapshotMode = false
            cancelSnapshotBand()
            NSCursor.arrow.set()
            return
        }
        super.keyDown(with: event)
    }

    // MARK: Snapshot selection

    private func bandRect(from start: NSPoint, to end: NSPoint) -> NSRect {
        NSRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(start.x - end.x), height: abs(start.y - end.y))
    }

    private func updateSnapshotBand(to point: NSPoint) {
        guard let snapshotStart else { return }
        if snapshotBand == nil, let layer {
            let band = CAShapeLayer()
            band.fillColor = NSColor.controlAccentColor.withAlphaComponent(0.12).cgColor
            band.strokeColor = NSColor.controlAccentColor.cgColor
            band.lineWidth = 1.5
            band.lineDashPattern = [5, 3]
            band.zPosition = 1000
            layer.addSublayer(band)
            snapshotBand = band
        }
        snapshotBand?.path = CGPath(rect: bandRect(from: snapshotStart, to: point), transform: nil)
    }

    private func cancelSnapshotBand() {
        snapshotStart = nil
        snapshotBand?.removeFromSuperlayer()
        snapshotBand = nil
    }

    private func finishSnapshot(at point: NSPoint) {
        guard let start = snapshotStart, let controller else { return }
        let rect = bandRect(from: start, to: point)
        cancelSnapshotBand()
        controller.isSnapshotMode = false
        NSCursor.arrow.set()

        let center = NSPoint(x: rect.midX, y: rect.midY)
        guard let page = page(for: center, nearest: true) else { return }
        if rect.width < 8 && rect.height < 8 {
            controller.takeSnapshot(around: convert(center, to: page), on: page)
        } else {
            controller.takeSnapshot(of: convert(rect, to: page), on: page)
        }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        linkPreview.mouseExited()
    }

    private func location(of event: NSEvent, nearest: Bool) -> (page: PDFPage, point: CGPoint)? {
        let point = convert(event.locationInWindow, from: nil)
        guard let page = page(for: point, nearest: nearest) else { return nil }
        return (page, convert(point, to: page))
    }

    override func mouseDown(with event: NSEvent) {
        linkPreview.dismiss()
        if let controller, controller.isSnapshotMode {
            snapshotStart = convert(event.locationInWindow, from: nil)
            return
        }
        guard let controller, controller.canAnnotate,
              let hit = location(of: event, nearest: false),
              let annotation = controller.editableObject(at: hit.point, on: hit.page) else {
            super.mouseDown(with: event)
            return
        }

        if event.clickCount == 2, EditableObject.isText(annotation) {
            controller.editText(annotation)
            return
        }

        let corner = CGPoint(x: annotation.bounds.maxX, y: annotation.bounds.minY)
        let resizing = abs(hit.point.x - corner.x) < 10 && abs(hit.point.y - corner.y) < 10
        drag = ObjectDrag(annotation: annotation, page: hit.page, origin: hit.point,
                          base: ObjectSnapshot(annotation), resizing: resizing)
        (resizing ? NSCursor.crosshair : NSCursor.closedHand).set()
    }

    override func mouseDragged(with event: NSEvent) {
        if snapshotStart != nil {
            updateSnapshotBand(to: convert(event.locationInWindow, from: nil))
            return
        }
        guard let drag, let controller else {
            super.mouseDragged(with: event)
            return
        }

        let point = convert(convert(event.locationInWindow, from: nil), to: drag.page)
        let dx = point.x - drag.origin.x
        let dy = point.y - drag.origin.y
        let base = drag.base.bounds

        let bounds: CGRect
        if drag.resizing {
            let width = max(16, base.width + dx)
            let height = max(16, base.height - dy)
            bounds = CGRect(x: base.minX, y: base.maxY - height, width: width, height: height)
        } else {
            bounds = base.offsetBy(dx: dx, dy: dy)
        }
        controller.applyGeometry(drag.annotation, bounds: bounds, base: drag.base)
    }

    override func mouseUp(with event: NSEvent) {
        if snapshotStart != nil {
            finishSnapshot(at: convert(event.locationInWindow, from: nil))
            return
        }
        guard let drag else {
            super.mouseUp(with: event)
            return
        }
        controller?.commitGeometry(drag.annotation, base: drag.base, resized: drag.resizing)
        self.drag = nil
        NSCursor.arrow.set()
    }

    private var lastMenuPoint: NSPoint?

    override func menu(for event: NSEvent) -> NSMenu? {
        lastMenuPoint = convert(event.locationInWindow, from: nil)
        let menu = super.menu(for: event) ?? NSMenu()
        guard let controller, controller.canAnnotate,
              let hit = location(of: event, nearest: true) else { return menu }
        let page = hit.page
        let pagePoint = hit.point

        let items: [NSMenuItem]
        if let object = controller.editableObject(at: pagePoint, on: page) {
            items = objectItems(for: object, controller: controller)
        } else if let annotation = controller.markup(at: pagePoint, on: page) {
            items = annotationItems(for: annotation, controller: controller)
        } else if controller.hasTextSelection {
            items = selectionItems(controller: controller)
        } else {
            items = insertItems(controller: controller)
        }

        items.reversed().forEach { menu.insertItem($0, at: 0) }
        if menu.items.count > items.count {
            menu.insertItem(.separator(), at: items.count)
        }
        return menu
    }

    private func selectionItems(controller: PDFController) -> [NSMenuItem] {
        let color = MarkupColor.current
        let markups: [NSMenuItem] = MarkupStyle.allCases.map { style in
            ActionMenuItem(title: style.title, image: style.systemImage) {
                controller.applyMarkup(style, color: color)
            }
        }
        return markups + [
            ActionMenuItem(title: "Replace Text…", image: "character.cursor.ibeam") {
                controller.replaceSelectedText()
            },
            .separator(),
            ActionMenuItem(title: "Look Up", image: "character.book.closed") { controller.lookUpSelection() },
            ActionMenuItem(title: "Copy as Quote", image: "quote.opening") { controller.copySelectionAsQuote() },
            ActionMenuItem(title: "Read Aloud", image: "speaker.wave.2") { controller.startReadingAloud() }
        ]
    }

    private func insertItems(controller: PDFController) -> [NSMenuItem] {
        let point = lastMenuPoint
        return [
            ActionMenuItem(title: "Snapshot This Area", image: "camera.viewfinder") { [weak self] in
                guard let self, let point, let page = self.page(for: point, nearest: true) else { return }
                controller.takeSnapshot(around: self.convert(point, to: page), on: page)
            },
            .separator(),
            ActionMenuItem(title: "Add Text", image: "textbox") { controller.addTextBox() },
            ActionMenuItem(title: "Add Signature…", image: "signature") {
                controller.addSignature(useSaved: SignatureStore.hasSaved)
            }
        ]
    }

    private func objectItems(for object: PDFAnnotation, controller: PDFController) -> [NSMenuItem] {
        var items: [NSMenuItem] = []

        if EditableObject.isText(object) {
            items.append(ActionMenuItem(title: "Edit Text…", image: "pencil") { controller.editText(object) })
            items.append(fontMenu(for: object, controller: controller))
            items.append(sizeMenu(for: object, controller: controller))
        } else {
            items.append(submenu(title: "Line Width", values: EditableObject.lineWidths,
                                 label: { "\(Int($0)) pt" }) { controller.setLineWidth($0, for: object) })
        }

        let colors = NSMenuItem(title: "Color", action: nil, keyEquivalent: "")
        let colorMenu = NSMenu()
        ObjectColor.allCases.forEach { color in
            colorMenu.addItem(ActionMenuItem(title: color.title, swatch: color.color) {
                controller.setColor(color, for: object)
            })
        }
        colors.submenu = colorMenu
        items.append(colors)

        if EditableObject.isLine(object) {
            items.append(ActionMenuItem(title: "Flip", image: "arrow.up.and.down.righttriangle.up.righttriangle.down") {
                controller.flipLine(object)
            })
        }

        items.append(.separator())
        items.append(ActionMenuItem(title: "Delete", image: "trash") { controller.deleteObject(object) })
        return items
    }

    private func fontMenu(for object: PDFAnnotation, controller: PDFController) -> NSMenuItem {
        let current = TextFonts.family(of: object.font)
        let traits = TextFonts.traits(of: object.font)
        let item = NSMenuItem(title: "Font", action: nil, keyEquivalent: "")
        let menu = NSMenu()

        TextFonts.common.forEach { family in
            let entry = ActionMenuItem(title: family) { controller.setFontFamily(family, for: object) }
            entry.state = family == current ? .on : .off
            menu.addItem(entry)
        }

        let all = NSMenuItem(title: "All Fonts", action: nil, keyEquivalent: "")
        let allMenu = NSMenu()
        TextFonts.all.forEach { family in
            let entry = ActionMenuItem(title: family) { controller.setFontFamily(family, for: object) }
            entry.state = family == current ? .on : .off
            allMenu.addItem(entry)
        }
        all.submenu = allMenu
        menu.addItem(all)

        menu.addItem(.separator())
        let bold = ActionMenuItem(title: "Bold") { controller.toggleFontTrait(.boldFontMask, for: object) }
        bold.state = traits.contains(.boldFontMask) ? .on : .off
        menu.addItem(bold)
        let italic = ActionMenuItem(title: "Italic") { controller.toggleFontTrait(.italicFontMask, for: object) }
        italic.state = traits.contains(.italicFontMask) ? .on : .off
        menu.addItem(italic)

        item.submenu = menu
        return item
    }

    private func sizeMenu(for object: PDFAnnotation, controller: PDFController) -> NSMenuItem {
        let current = Int((object.font?.pointSize ?? 14).rounded())
        let item = NSMenuItem(title: "Text Size", action: nil, keyEquivalent: "")
        let menu = NSMenu()
        EditableObject.textSizes.forEach { size in
            let entry = ActionMenuItem(title: "\(Int(size)) pt") { controller.setTextSize(size, for: object) }
            entry.state = Int(size) == current ? .on : .off
            menu.addItem(entry)
        }
        menu.addItem(.separator())
        menu.addItem(ActionMenuItem(title: "Other Size…") { controller.askForTextSize(for: object) })
        item.submenu = menu
        return item
    }

    private func submenu(title: String, values: [CGFloat], label: (CGFloat) -> String,
                         action: @escaping (CGFloat) -> Void) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let menu = NSMenu()
        values.forEach { value in
            menu.addItem(ActionMenuItem(title: label(value)) { action(value) })
        }
        item.submenu = menu
        return item
    }

    private func annotationItems(for annotation: PDFAnnotation, controller: PDFController) -> [NSMenuItem] {
        let colors = NSMenuItem(title: "Color", action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        MarkupColor.allCases.forEach { color in
            submenu.addItem(ActionMenuItem(title: color.title, swatch: color.base) {
                controller.setColor(color, for: annotation)
            })
        }
        colors.submenu = submenu

        let hasNote = !(annotation.contents ?? "").isEmpty
        return [
            colors,
            ActionMenuItem(title: hasNote ? "Edit Note…" : "Add Note…", image: "note.text") {
                controller.editNote(for: annotation)
            },
            .separator(),
            ActionMenuItem(title: "Delete", image: "trash") {
                controller.delete(annotation)
            }
        ]
    }
}

final class ActionMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, image: String? = nil, swatch: NSColor? = nil, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(invoke), keyEquivalent: "")
        target = self
        if let image {
            self.image = NSImage(systemSymbolName: image, accessibilityDescription: nil)
        } else if let swatch {
            self.image = .swatch(swatch)
        }
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    @objc private func invoke() {
        handler()
    }
}

extension NSImage {
    static func swatch(_ color: NSColor, diameter: CGFloat = 12) -> NSImage {
        NSImage(size: NSSize(width: diameter, height: diameter), flipped: false) { rect in
            color.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5)).fill()
            NSColor.black.withAlphaComponent(0.15).setStroke()
            NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5)).stroke()
            return true
        }
    }
}

enum NoteEditor {
    static func edit(note: String?) -> String? {
        TextPrompt.ask(title: (note ?? "").isEmpty ? "Add Note" : "Edit Note", initial: note ?? "")
    }
}
