import AppKit
import CoreImage
import PDFKit

/// Shows a small preview of where a link, citation or figure reference points when the
/// pointer rests on it, so readers can check a reference without losing their place.
final class LinkPreview: NSObject, NSPopoverDelegate {
    static let enabledKey = "hoverLinkPreviews"

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    private enum RefKind: String {
        case citation, figure, table, theorem, equation
    }

    private enum Candidate {
        case link(PDFAnnotation, PDFDestination)
        case text(RefKind, number: String, page: PDFPage, bounds: CGRect)
    }

    private struct Target {
        let page: PDFPage
        let region: CGRect
        let destination: PDFDestination
    }

    private struct Found {
        let page: PDFPage
        let bounds: CGRect
    }

    private static let citationPattern = try! NSRegularExpression(
        pattern: #"\[(\d{1,3}(?:\s*[,–-]\s*\d{1,3})*)\]"#)
    private static let figurePattern = try! NSRegularExpression(
        pattern: #"\b(Figure|Fig\.|Table)\s?(\d{1,3}(?:\.\d{1,2})?)"#, options: [.caseInsensitive])
    private static let numberPattern = try! NSRegularExpression(pattern: #"\d{1,3}"#)
    /// "Theorem 2.3", "Lemma 4", "Assumption A.1" and similar numbered statements.
    private static let theoremPattern = try! NSRegularExpression(
        pattern: #"\b(Theorem|Lemma|Proposition|Corollary|Definition|Assumption|Hypothesis|Example|Remark|Claim|Conjecture|Algorithm)\s+((?:[A-Z]\.?)?\d{1,2}(?:\.\d{1,3}){0,2})"#,
        options: [.caseInsensitive])
    /// Equation numbers such as "(3.44)", "(12)" or "(2a)". Two digits at most before the point, so "(2020)" isn't one.
    private static let equationPattern = try! NSRegularExpression(
        pattern: #"\((\d{1,2}(?:\.\d{1,3})?[a-z]?)\)"#)

    private weak var pdfView: PDFView?
    private var popover: NSPopover?
    private var shownKey: String?
    private var pendingKey: String?
    private var hoverWork: DispatchWorkItem?
    private var closeWork: DispatchWorkItem?
    private var scrollObserver: NSObjectProtocol?
    private var found: [String: Found] = [:]
    private var notFound: Set<String> = []

    init(pdfView: PDFView) {
        self.pdfView = pdfView
    }

    // MARK: Pointer events from the PDF view

    func mouseMoved(_ event: NSEvent) {
        guard Self.isEnabled, let pdfView, let document = pdfView.document, !document.isLocked,
              NSEvent.pressedMouseButtons == 0 else {
            cancelPending()
            return
        }

        let point = pdfView.convert(event.locationInWindow, from: nil)
        guard let page = pdfView.page(for: point, nearest: false),
              let candidate = self.candidate(on: page, at: pdfView.convert(point, to: page)) else {
            cancelPending()
            scheduleClose()
            return
        }

        let key = self.key(for: candidate, in: document)
        if key == shownKey {
            closeWork?.cancel()
            closeWork = nil
            return
        }
        if key == pendingKey { return }

        cancelPending()
        pendingKey = key
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.pendingKey == key else { return }
            self.pendingKey = nil
            self.show(candidate, key: key)
        }
        hoverWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    func mouseExited() {
        cancelPending()
        scheduleClose()
    }

    func dismiss() {
        cancelPending()
        close()
    }

    /// Call when pages are added, removed or reordered.
    func reset() {
        dismiss()
        found = [:]
        notFound = []
    }

    // MARK: Finding what the pointer is on

    private func candidate(on page: PDFPage, at point: CGPoint) -> Candidate? {
        if let annotation = page.annotation(at: point),
           annotation.type?.replacingOccurrences(of: "/", with: "") == "Link" {
            let destination = annotation.destination ?? (annotation.action as? PDFActionGoTo)?.destination
            if let destination, destination.page != nil { return .link(annotation, destination) }
            return nil
        }

        let index = page.characterIndex(at: point)
        guard index >= 0, let text = page.string as NSString?, index < text.length else { return nil }

        let start = max(0, index - 40)
        let window = NSRange(location: start, length: min(text.length, index + 40) - start)
        let snippet = text.substring(with: window)
        let all = NSRange(location: 0, length: (snippet as NSString).length)

        for match in Self.citationPattern.matches(in: snippet, range: all) {
            let range = NSRange(location: match.range.location + start, length: match.range.length)
            guard NSLocationInRange(index, range) else { continue }
            let number = citationNumber(in: snippet, match: match, start: start, index: index)
            guard let bounds = page.selection(for: range)?.bounds(for: page) else { return nil }
            return .text(.citation, number: number, page: page, bounds: bounds)
        }

        for match in Self.figurePattern.matches(in: snippet, range: all) {
            let range = NSRange(location: match.range.location + start, length: match.range.length)
            guard NSLocationInRange(index, range) else { continue }
            let word = (snippet as NSString).substring(with: match.range(at: 1)).lowercased()
            let number = (snippet as NSString).substring(with: match.range(at: 2))
            guard let bounds = page.selection(for: range)?.bounds(for: page) else { return nil }
            return .text(word.hasPrefix("tab") ? .table : .figure, number: number, page: page, bounds: bounds)
        }

        for match in Self.theoremPattern.matches(in: snippet, range: all) {
            let range = NSRange(location: match.range.location + start, length: match.range.length)
            guard NSLocationInRange(index, range) else { continue }
            let word = (snippet as NSString).substring(with: match.range(at: 1)).capitalized
            let number = (snippet as NSString).substring(with: match.range(at: 2))
            guard let bounds = page.selection(for: range)?.bounds(for: page) else { return nil }
            return .text(.theorem, number: "\(word) \(number)", page: page, bounds: bounds)
        }

        for match in Self.equationPattern.matches(in: snippet, range: all) {
            let range = NSRange(location: match.range.location + start, length: match.range.length)
            guard NSLocationInRange(index, range) else { continue }
            let label = (snippet as NSString).substring(with: match.range)
            guard let bounds = page.selection(for: range)?.bounds(for: page) else { return nil }
            return .text(.equation, number: label, page: page, bounds: bounds)
        }
        return nil
    }

    /// In "[3, 7–9]", picks the number under the pointer, or the first one.
    private func citationNumber(in snippet: String, match: NSTextCheckingResult, start: Int, index: Int) -> String {
        let numbers = Self.numberPattern.matches(in: snippet, range: match.range)
        let hovered = numbers.first {
            NSLocationInRange(index, NSRange(location: $0.range.location + start, length: $0.range.length))
        }
        let chosen = hovered ?? numbers.first
        return chosen.map { (snippet as NSString).substring(with: $0.range) } ?? ""
    }

    private func key(for candidate: Candidate, in document: PDFDocument) -> String {
        switch candidate {
        case .link(let annotation, _):
            return "link-\(ObjectIdentifier(annotation).hashValue)"
        case .text(let kind, let number, let page, let bounds):
            return "\(kind.rawValue)-\(number)-\(document.index(for: page))-\(Int(bounds.minX))-\(Int(bounds.minY))"
        }
    }

    // MARK: Resolving the target

    private func target(for candidate: Candidate) -> Target? {
        switch candidate {
        case .link(_, let destination):
            guard let page = destination.page else { return nil }
            let box = page.bounds(for: .cropBox)
            let point = destination.point
            let top = point.y == kPDFDestinationUnspecifiedValue ? box.maxY : min(box.maxY, point.y + 16)
            let region = CGRect(x: box.minX, y: top - 220, width: box.width, height: 220)
            return Target(page: page, region: region.intersection(box), destination: destination)

        case .text(let kind, let number, let page, let bounds):
            guard let hit = find(kind, number: number, excluding: page, bounds) else { return nil }
            let box = hit.page.bounds(for: .cropBox)
            let b = hit.bounds
            let region: CGRect
            switch kind {
            case .citation:
                // The reference entry starts at the label and runs a few lines down.
                region = CGRect(x: box.minX, y: b.maxY - 84, width: box.width, height: 92)
            case .figure:
                // Captions sit under figures: show the figure above and the caption's first lines.
                region = CGRect(x: box.minX, y: b.minY - 36, width: box.width, height: 340)
            case .table:
                // Captions sit above tables.
                region = CGRect(x: box.minX, y: b.maxY - 280, width: box.width, height: 290)
            case .theorem:
                // The statement starts at its heading and runs down the page.
                region = CGRect(x: box.minX, y: b.maxY - 170, width: box.width, height: 178)
            case .equation:
                // Equation numbers sit level with the middle of the equation, which may span several lines.
                region = CGRect(x: box.minX, y: b.midY - 60, width: box.width, height: 120)
            }
            let clipped = region.intersection(box)
            guard !clipped.isNull, clipped.height > 20 else { return nil }
            let destination = PDFDestination(page: hit.page, at: CGPoint(x: box.minX, y: clipped.maxY))
            return Target(page: hit.page, region: clipped, destination: destination)
        }
    }

    private func find(_ kind: RefKind, number: String, excluding page: PDFPage, _ bounds: CGRect) -> Found? {
        guard let document = pdfView?.document else { return nil }
        let cacheKey = "\(kind.rawValue)-\(number)"
        if let hit = found[cacheKey] { return hit }
        if notFound.contains(cacheKey) { return nil }

        let isHovered: (PDFSelection) -> Bool = { selection in
            selection.pages.contains(page) && selection.bounds(for: page).intersects(bounds)
        }

        var result: Found?
        switch kind {
        case .citation:
            // The reference list is near the end, so take the last "[n]" that isn't the one hovered.
            let matches = document.findString("[\(number)]", withOptions: [])
            if let last = matches.last(where: { !isHovered($0) }), let hitPage = last.pages.first {
                result = Found(page: hitPage, bounds: last.bounds(for: hitPage))
            }
        case .figure, .table:
            let words = kind == .table ? ["Table"] : ["Figure", "Fig."]
            outer: for word in words {
                for selection in document.findString("\(word) \(number)", withOptions: [.caseInsensitive])
                where !isHovered(selection) {
                    guard let hitPage = selection.pages.first, isCaption(selection, on: hitPage) else { continue }
                    result = Found(page: hitPage, bounds: selection.bounds(for: hitPage))
                    break outer
                }
            }
        case .theorem:
            // "Lemma 4" is stated where the words are followed by ".", ":", "(" or a line break,
            // not where the text refers to it ("by Lemma 4, we have…").
            for selection in document.findString(number, withOptions: [.caseInsensitive]) where !isHovered(selection) {
                guard let hitPage = selection.pages.first,
                      let next = nextVisibleCharacter(after: selection, on: hitPage),
                      [".", ":", "(", "\n", "–", "—"].contains(next) else { continue }
                result = Found(page: hitPage, bounds: selection.bounds(for: hitPage))
                break
            }
        case .equation:
            // An equation's own number is the last thing on its line.
            for selection in document.findString(number, withOptions: []) where !isHovered(selection) {
                guard let hitPage = selection.pages.first else { continue }
                let next = nextVisibleCharacter(after: selection, on: hitPage)
                guard next == nil || next == "\n" else { continue }
                result = Found(page: hitPage, bounds: selection.bounds(for: hitPage))
                break
            }
        }

        if let result { found[cacheKey] = result } else { notFound.insert(cacheKey) }
        return result
    }

    /// The next character after a match that isn't a space or tab, with line breaks reported as "\n".
    private func nextVisibleCharacter(after selection: PDFSelection, on page: PDFPage) -> String? {
        let range = selection.range(at: 0, on: page)
        guard range.location != NSNotFound, let text = page.string as NSString? else { return nil }
        var index = range.location + range.length
        while index < text.length {
            let character = text.substring(with: NSRange(location: index, length: 1))
            if character == "\n" || character == "\r" || character == "\u{2028}" { return "\n" }
            if character != " " && character != "\t" && character != "\u{00A0}" { return character }
            index += 1
        }
        return nil
    }

    /// A caption is followed by ":", "." or a dash ("Figure 3: …"), unlike a mention in running text.
    private func isCaption(_ selection: PDFSelection, on page: PDFPage) -> Bool {
        let range = selection.range(at: 0, on: page)
        guard range.location != NSNotFound, let text = page.string as NSString? else { return false }
        let next = range.location + range.length
        guard next < text.length else { return false }
        let character = text.substring(with: NSRange(location: next, length: 1))
        return [":", ".", "|", "–", "—"].contains(character)
    }

    // MARK: Showing the popover

    private func show(_ candidate: Candidate, key: String) {
        guard let pdfView, let target = self.target(for: candidate) else { return }
        close()

        let anchor: CGRect
        switch candidate {
        case .link(let annotation, _):
            guard let page = annotation.page else { return }
            anchor = pdfView.convert(annotation.bounds, from: page)
        case .text(_, _, let page, let bounds):
            anchor = pdfView.convert(bounds, from: page)
        }
        guard pdfView.visibleRect.intersects(anchor) else { return }

        let image = Self.render(target.page, region: target.region, maxWidth: 460, maxHeight: 340)
        let pageNumber = pageTitle(for: target.page)
        let content = PreviewContentView(image: image, caption: "\(pageNumber)  ·  Click to go there",
                                         filters: pdfView.contentFilters)
        content.onClick = { [weak self, weak pdfView] in
            pdfView?.go(to: target.destination)
            self?.close()
        }
        content.onPin = { [weak self, weak pdfView] in
            (pdfView as? ReaderPDFView)?.controller?.takeSnapshot(of: target.region, on: target.page)
            self?.close()
        }

        let controller = NSViewController()
        controller.view = content
        controller.preferredContentSize = content.frame.size

        let popover = NSPopover()
        popover.contentViewController = controller
        popover.behavior = .applicationDefined
        popover.animates = true
        popover.delegate = self
        popover.show(relativeTo: anchor, of: pdfView, preferredEdge: .maxY)

        self.popover = popover
        shownKey = key
        observeScrolling()
    }

    private func pageTitle(for page: PDFPage) -> String {
        if let label = page.label, !label.isEmpty { return "Page \(label)" }
        if let document = page.document { return "Page \(document.index(for: page) + 1)" }
        return "Preview"
    }

    private static func render(_ page: PDFPage, region: CGRect, maxWidth: CGFloat, maxHeight: CGFloat) -> NSImage {
        let box = page.bounds(for: .cropBox)
        let scale = min(maxWidth / region.width, maxHeight / region.height, 2)
        let size = NSSize(width: (region.width * scale).rounded(), height: (region.height * scale).rounded())

        return NSImage(size: size, flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.setFillColor(NSColor.white.cgColor)
            context.fill(CGRect(origin: .zero, size: size))
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -(region.minX - box.minX), y: -(region.minY - box.minY))
            page.draw(with: .cropBox, to: context)
            return true
        }
    }

    // MARK: Closing

    private func cancelPending() {
        hoverWork?.cancel()
        hoverWork = nil
        pendingKey = nil
    }

    private func scheduleClose() {
        guard popover != nil, closeWork == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.closeWork = nil
            // Keep the preview open while the pointer is on it, so it can be clicked.
            if let window = self.popover?.contentViewController?.view.window,
               window.frame.contains(NSEvent.mouseLocation) {
                self.scheduleClose()
                return
            }
            self.close()
        }
        closeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    private func close() {
        closeWork?.cancel()
        closeWork = nil
        popover?.close()
        popover = nil
        shownKey = nil
        if let scrollObserver { NotificationCenter.default.removeObserver(scrollObserver) }
        scrollObserver = nil
    }

    private func observeScrolling() {
        guard scrollObserver == nil, let clipView = pdfView?.documentView?.enclosingScrollView?.contentView else { return }
        clipView.postsBoundsChangedNotifications = true
        scrollObserver = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification, object: clipView, queue: .main
        ) { [weak self] _ in
            self?.close()
        }
    }

    func popoverDidClose(_ notification: Notification) {
        if (notification.object as? NSPopover) === popover {
            popover = nil
            shownKey = nil
        }
    }
}

/// The popover's content: the rendered region with the reader's colours applied, and a caption.
private final class PreviewContentView: NSView {
    var onClick: (() -> Void)?
    var onPin: (() -> Void)?
    private let pinButton = NSButton(title: "Pin", target: nil, action: nil)

    init(image: NSImage, caption: String, filters: [CIFilter]) {
        let padding: CGFloat = 8
        let captionHeight: CGFloat = 16
        let size = NSSize(width: image.size.width + padding * 2,
                          height: image.size.height + captionHeight + padding * 3)
        super.init(frame: NSRect(origin: .zero, size: size))

        let imageView = NSImageView(frame: NSRect(x: padding, y: captionHeight + padding * 2,
                                                  width: image.size.width, height: image.size.height))
        imageView.image = image
        imageView.imageScaling = .scaleNone
        imageView.wantsLayer = true
        imageView.layerUsesCoreImageFilters = true
        imageView.contentFilters = filters
        imageView.layer?.cornerRadius = 4
        imageView.layer?.masksToBounds = true
        addSubview(imageView)

        let label = NSTextField(labelWithString: caption)
        label.font = .systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        pinButton.bezelStyle = .recessed
        pinButton.controlSize = .small
        pinButton.font = .systemFont(ofSize: 11)
        pinButton.image = NSImage(systemSymbolName: "pin", accessibilityDescription: nil)
        pinButton.imagePosition = .imageLeading
        pinButton.toolTip = "Keep this in a floating snapshot window"
        pinButton.target = self
        pinButton.action = #selector(pinPressed)
        pinButton.sizeToFit()
        pinButton.frame.origin = NSPoint(x: size.width - padding - pinButton.frame.width,
                                         y: padding + (captionHeight - pinButton.frame.height) / 2)
        addSubview(pinButton)

        label.frame = NSRect(x: padding + 2, y: padding,
                             width: max(40, pinButton.frame.minX - padding - 8), height: captionHeight)
        label.lineBreakMode = .byTruncatingTail
        addSubview(label)
    }

    @objc private func pinPressed() {
        onPin?()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        if pinButton.frame.contains(local) { return pinButton }
        return frame.contains(point) ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }
}
