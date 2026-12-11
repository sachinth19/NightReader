import AppKit
import PDFKit
import Combine

enum PageLayout: String, CaseIterable, Identifiable {
    case continuous, single, twoUpContinuous, twoUp, book

    var id: String { rawValue }

    var title: String {
        switch self {
        case .continuous: return "Continuous Scroll"
        case .single: return "Single Page"
        case .twoUpContinuous: return "Two Pages (Scroll)"
        case .twoUp: return "Two Pages"
        case .book: return "Book (Cover + Spreads)"
        }
    }

    var pagesAcross: CGFloat {
        switch self {
        case .continuous, .single: return 1
        case .twoUpContinuous, .twoUp, .book: return 2
        }
    }
}

final class PDFController: NSObject, ObservableObject {
    static let zoomPresets = [50, 75, 100, 125, 150, 200, 300, 400]

    let pdfView = ReaderPDFView()
    let document: PDFDocument?
    weak var undoManager: UndoManager?

    @Published private(set) var currentPage = 0
    @Published private(set) var pageCount = 0
    @Published private(set) var zoomPercent = 100
    @Published private(set) var isLocked = false
    @Published private(set) var hasTextSelection = false
    @Published private(set) var markups: [MarkupItem] = []
    @Published private(set) var outline: [OutlineNode] = []
    @Published private(set) var bookmarks: [Int] = []
    @Published private(set) var searchResults: [SearchResult] = []
    @Published private(set) var searchStatus: String?
    @Published private(set) var isSearching = false
    @Published private(set) var isPasswordProtected = false
    @Published var isReadingAloud = false
    @Published var isFocusMode = false
    @Published var isSnapshotMode = false
    var snapshots: [SnapshotWindowController] = []
    var recognizedTextSources: [PDFDocument] = []
    @Published var readingTimeLeft: String?
    @Published var readingTimeDetail: String?
    @Published var caseSensitive = false {
        didSet { if oldValue != caseSensitive { rerunSearch() } }
    }
    @Published var includeNotes = true {
        didSet { if oldValue != includeNotes { rerunSearch() } }
    }
    @Published var layout: PageLayout = .continuous {
        didSet { applyLayout() }
    }

    lazy var thumbnailView: PDFThumbnailView = {
        let view = PDFThumbnailView()
        view.pdfView = pdfView
        view.thumbnailSize = CGSize(width: 110, height: 150)
        view.backgroundColor = .clear
        view.allowsMultipleSelection = true
        view.wantsLayer = true
        view.layerUsesCoreImageFilters = true
        view.menu = makePageMenu()
        return view
    }()

    var onEdit: (() -> Void)?
    var wordCounts: [Int] = []
    lazy var speech = SpeechReader()
    lazy var containerView = ReaderContainerView(pdfView: pdfView)
    private(set) var markupsLoaded = false
    private let stateKey: String?
    private var stateRestored = false
    private var password: String?
    private var matches: [PDFSelection] = []
    private var pendingMatches: [PDFSelection] = []
    private var flushScheduled = false
    private var matchIndex = 0
    private var lastQuery = ""
    private var observers: [NSObjectProtocol] = []

    init(document: PDFDocument?, undoManager: UndoManager?, stateKey: String?) {
        self.document = document
        self.undoManager = undoManager
        self.stateKey = stateKey
        super.init()

        pdfView.controller = self
        pdfView.autoScales = true
        pdfView.displayDirection = .vertical
        pdfView.displaysPageBreaks = true
        pdfView.wantsLayer = true
        pdfView.layerUsesCoreImageFilters = true
        applyLayout()

        isLocked = document?.isLocked ?? false
        if !isLocked { load() }

        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .PDFViewPageChanged, object: pdfView, queue: .main) { [weak self] _ in
            self?.syncPage()
        })
        observers.append(center.addObserver(forName: .PDFViewScaleChanged, object: pdfView, queue: .main) { [weak self] _ in
            self?.syncScale()
        })
        observers.append(center.addObserver(forName: .PDFViewSelectionChanged, object: pdfView, queue: .main) { [weak self] _ in
            self?.syncSelection()
        })
        observers.append(center.addObserver(forName: NSText.didChangeNotification, object: nil, queue: .main) { [weak self] note in
            guard let self, let view = note.object as? NSView, view.isDescendant(of: self.pdfView) else { return }
            self.onEdit?()
        })
        observers.append(center.addObserver(forName: .PDFViewAnnotationHit, object: pdfView, queue: .main) { [weak self] note in
            guard let annotation = note.userInfo?["PDFAnnotationHit"] as? PDFAnnotation,
                  annotation.type?.replacingOccurrences(of: "/", with: "") == "Widget",
                  annotation.widgetFieldType == .button || annotation.widgetFieldType == .choice else { return }
            self?.onEdit?()
        })
    }

    deinit {
        speech.stop()
        document?.cancelFindString()
        observers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    private func load() {
        pdfView.document = document
        pageCount = document?.pageCount ?? 0
        outline = document.map(OutlineNode.tree(for:)) ?? []
        if let stateKey, let saved = ReadingStateStore.shared.state(for: stateKey) {
            bookmarks = saved.bookmarks.filter { $0 < pageCount }
        }
        syncPage()
        syncScale()
        loadWordCounts()
    }

    func restoreReadingStateIfNeeded() {
        guard !stateRestored, !isLocked else { return }
        defer { stateRestored = true }
        guard let stateKey, let saved = ReadingStateStore.shared.state(for: stateKey) else { return }

        if let scale = saved.scale {
            pdfView.autoScales = false
            pdfView.scaleFactor = CGFloat(scale)
        }
        if saved.page > 0 { go(toPage: saved.page) }
    }

    private func saveReadingState() {
        guard stateRestored, let stateKey else { return }
        let page = currentPage
        let scale = pdfView.autoScales ? nil : Double(pdfView.scaleFactor)
        let marks = bookmarks
        let count = pageCount
        ReadingStateStore.shared.update(stateKey) {
            $0.page = page
            $0.pageCount = count
            $0.scale = scale
            $0.bookmarks = marks
        }
    }

    private func syncPage() {
        guard let document, let page = pdfView.currentPage else { return }
        currentPage = document.index(for: page)
        saveReadingState()
        updateReadingTime()
    }

    private func syncScale() {
        zoomPercent = Int((pdfView.scaleFactor * 100).rounded())
        saveReadingState()
    }

    private func syncSelection() {
        let text = pdfView.currentSelection?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        hasTextSelection = !text.isEmpty
    }

    func unlock(with password: String) -> Bool {
        guard let document, document.unlock(withPassword: password) else { return false }
        self.password = password
        isPasswordProtected = true
        isLocked = false
        load()
        return true
    }

    func setPassword(_ newPassword: String?) {
        let previous = password
        password = newPassword
        isPasswordProtected = newPassword != nil
        undoManager?.registerUndo(withTarget: self) { $0.setPassword(previous) }
        undoManager?.setActionName(newPassword == nil ? "Remove Password" : "Set Password")
    }

    func documentStructureDidChange() {
        pdfView.linkPreview.reset()
        wordCounts = []
        readingTimeLeft = nil
        pageCount = document?.pageCount ?? 0
        bookmarks = bookmarks.filter { $0 < pageCount }
        clearSearch()
        reloadMarkupsIfLoaded()
        syncPage()
        saveReadingState()
    }

    func dataForSaving() -> Data? {
        guard let document else { return nil }
        guard let password else { return document.dataRepresentation() }
        return document.dataRepresentation(options: [
            PDFDocumentWriteOption.userPasswordOption: password,
            PDFDocumentWriteOption.ownerPasswordOption: password
        ])
    }

    func pageLabel(for index: Int) -> String {
        guard let label = document?.page(at: index)?.label, !label.isEmpty, label != "\(index + 1)" else {
            return "\(index + 1)"
        }
        return "\(label) (\(index + 1))"
    }
}

extension PDFController {
    func go(toPage index: Int) {
        guard let document, document.pageCount > 0 else { return }
        let clamped = min(max(index, 0), document.pageCount - 1)
        if let page = document.page(at: clamped) { pdfView.go(to: page) }
    }

    func go(to node: OutlineNode) {
        if let destination = node.destination {
            pdfView.go(to: destination)
        } else if let index = node.pageIndex {
            go(toPage: index)
        }
    }

    func nextPage() { pdfView.goToNextPage(nil) }
    func previousPage() { pdfView.goToPreviousPage(nil) }
    func firstPage() { pdfView.goToFirstPage(nil) }
    func lastPage() { pdfView.goToLastPage(nil) }

    var isCurrentPageBookmarked: Bool {
        bookmarks.contains(currentPage)
    }

    func toggleBookmark() {
        toggleBookmark(at: currentPage)
    }

    func toggleBookmark(at index: Int) {
        if let position = bookmarks.firstIndex(of: index) {
            bookmarks.remove(at: position)
        } else {
            bookmarks.append(index)
            bookmarks.sort()
        }
        saveReadingState()
    }

    func previewText(forPage index: Int, length: Int = 90) -> String {
        let text = document?.page(at: index)?.string ?? ""
        let flattened = text.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return flattened.count > length ? String(flattened.prefix(length)) + "…" : flattened
    }
}

extension PDFController {
    func zoomIn() { pdfView.zoomIn(nil) }
    func zoomOut() { pdfView.zoomOut(nil) }

    func fitWidth() {
        pdfView.autoScales = true
    }

    func fitPage() {
        guard let page = pdfView.currentPage else { return }
        let box = page.bounds(for: pdfView.displayBox)
        let rotated = page.rotation % 180 != 0
        let pageSize = rotated ? CGSize(width: box.height, height: box.width) : box.size
        let available = pdfView.bounds.insetBy(dx: 16, dy: 16).size
        guard pageSize.width > 0, pageSize.height > 0, available.width > 0, available.height > 0 else { return }

        let scale = min(available.width / (pageSize.width * layout.pagesAcross), available.height / pageSize.height)
        pdfView.autoScales = false
        pdfView.scaleFactor = max(pdfView.minScaleFactor, min(scale, pdfView.maxScaleFactor))
        pdfView.go(to: page)
    }

    func setZoom(percent: Int) {
        pdfView.autoScales = false
        pdfView.scaleFactor = CGFloat(percent) / 100
    }

    func actualSize() {
        setZoom(percent: 100)
    }

    private func applyLayout() {
        pdfView.displaysAsBook = false
        switch layout {
        case .continuous: pdfView.displayMode = .singlePageContinuous
        case .single: pdfView.displayMode = .singlePage
        case .twoUpContinuous: pdfView.displayMode = .twoUpContinuous
        case .twoUp: pdfView.displayMode = .twoUp
        case .book:
            pdfView.displayMode = .twoUpContinuous
            pdfView.displaysAsBook = true
        }
        pdfView.autoScales = true
    }
}

extension PDFController: PDFDocumentDelegate {
    func search(_ query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let document, !isLocked else { clearSearch(); return }
        if trimmed == lastQuery, !matches.isEmpty, !isSearching { findNext(); return }

        document.cancelFindString()
        lastQuery = trimmed
        matches = []
        pendingMatches = []
        matchIndex = 0
        searchResults = includeNotes ? noteResults(for: trimmed) : []
        pdfView.highlightedSelections = nil
        isSearching = true
        searchStatus = "Searching…"

        document.delegate = self
        document.beginFindString(trimmed, withOptions: searchOptions)
    }

    func findNext() {
        guard !matches.isEmpty else { return }
        matchIndex = (matchIndex + 1) % matches.count
        showMatch(at: matchIndex)
    }

    func findPrevious() {
        guard !matches.isEmpty else { return }
        matchIndex = (matchIndex - 1 + matches.count) % matches.count
        showMatch(at: matchIndex)
    }

    func show(_ result: SearchResult) {
        switch result.source {
        case .text(let selection):
            if let index = matches.firstIndex(where: { $0 === selection }) {
                matchIndex = index
                showMatch(at: index)
            }
        case .note(let annotation):
            guard let page = annotation.page else { return }
            pdfView.go(to: annotation.bounds.insetBy(dx: 0, dy: -40), on: page)
        }
    }

    func clearSearch() {
        document?.cancelFindString()
        matches = []
        pendingMatches = []
        searchResults = []
        lastQuery = ""
        isSearching = false
        searchStatus = nil
        pdfView.highlightedSelections = nil
        pdfView.clearSelection()
    }

    func didMatchString(_ instance: PDFSelection) {
        if Thread.isMainThread {
            enqueue(instance)
        } else {
            DispatchQueue.main.async { [weak self] in self?.enqueue(instance) }
        }
    }

    private func enqueue(_ instance: PDFSelection) {
        guard isSearching else { return }
        pendingMatches.append(instance)
        guard !flushScheduled else { return }
        flushScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.flushMatches()
        }
    }

    func documentDidEndDocumentFind(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isSearching, self.document?.isFinding == false else { return }
            self.flushMatches()
            self.isSearching = false
            let count = self.searchResults.count
            self.searchStatus = count == 0 ? "No matches" : (count == 1 ? "1 result" : "\(count) results")
            if !self.matches.isEmpty { self.showMatch(at: 0) }
        }
    }

    private var searchOptions: NSString.CompareOptions {
        caseSensitive ? [] : [.caseInsensitive, .diacriticInsensitive]
    }

    private func rerunSearch() {
        guard !lastQuery.isEmpty else { return }
        let query = lastQuery
        lastQuery = ""
        search(query)
    }

    private func flushMatches() {
        flushScheduled = false
        guard isSearching, !pendingMatches.isEmpty, let document else { return }

        let color = NSColor.systemYellow.withAlphaComponent(0.55)
        let newResults: [SearchResult] = pendingMatches.compactMap { selection in
            guard let page = selection.pages.first else { return nil }
            selection.color = color
            return textResult(for: selection, on: page, in: document)
        }

        matches.append(contentsOf: pendingMatches)
        pendingMatches = []
        searchResults.append(contentsOf: newResults)
        pdfView.highlightedSelections = matches
        searchStatus = "Searching… \(searchResults.count)"
    }

    private func textResult(for selection: PDFSelection, on page: PDFPage, in document: PDFDocument) -> SearchResult {
        let matched = selection.string ?? lastQuery
        var context = matched
        if let extended = selection.copy() as? PDFSelection {
            extended.extend(atStart: 60)
            extended.extend(atEnd: 60)
            context = extended.string ?? matched
        }
        let excerpt = SearchResult.excerpt(of: context, around: matched, caseSensitive: true)
        return SearchResult(source: .text(selection), pageIndex: document.index(for: page),
                            before: excerpt.before, match: excerpt.match, after: excerpt.after)
    }

    private func noteResults(for query: String) -> [SearchResult] {
        loadMarkupsIfNeeded()
        return markups.compactMap { item in
            guard let note = item.note, note.range(of: query, options: searchOptions) != nil else { return nil }
            let excerpt = SearchResult.excerpt(of: note, around: query, caseSensitive: caseSensitive)
            return SearchResult(source: .note(item.annotation), pageIndex: item.pageIndex,
                                before: excerpt.before, match: excerpt.match, after: excerpt.after)
        }
    }

    private func showMatch(at index: Int) {
        guard matches.indices.contains(index) else { return }
        let selection = matches[index]
        pdfView.setCurrentSelection(selection, animate: true)
        pdfView.go(to: selection)
    }
}

extension PDFController {
    var canAnnotate: Bool {
        document != nil && !isLocked
    }

    func applyMarkup(_ style: MarkupStyle, color: MarkupColor) {
        guard canAnnotate, let selection = pdfView.currentSelection else { return }

        var rectsByPage: [PDFPage: [CGRect]] = [:]
        for line in selection.selectionsByLine() {
            for page in line.pages {
                let rect = line.bounds(for: page)
                if rect.width > 0.5, rect.height > 0.5 {
                    rectsByPage[page, default: []].append(rect)
                }
            }
        }
        guard !rectsByPage.isEmpty else { return }

        let created = rectsByPage.map { page, rects in
            (makeAnnotation(style, color: color, rects: rects), page)
        }

        loadMarkupsIfNeeded()
        undoManager?.beginUndoGrouping()
        created.forEach { add($0.0, to: $0.1) }
        undoManager?.endUndoGrouping()
        undoManager?.setActionName(style.title)

        pdfView.clearSelection()
    }

    private func makeAnnotation(_ style: MarkupStyle, color: MarkupColor, rects: [CGRect]) -> PDFAnnotation {
        let bounds = rects.dropFirst().reduce(rects[0]) { $0.union($1) }
        let annotation = PDFAnnotation(bounds: bounds, forType: style.subtype, withProperties: nil)
        annotation.color = color.annotationColor(for: style)
        annotation.quadrilateralPoints = rects.flatMap { rect -> [NSValue] in
            let minX = rect.minX - bounds.minX
            let maxX = rect.maxX - bounds.minX
            let minY = rect.minY - bounds.minY
            let maxY = rect.maxY - bounds.minY
            return [
                NSValue(point: NSPoint(x: minX, y: maxY)),
                NSValue(point: NSPoint(x: maxX, y: maxY)),
                NSValue(point: NSPoint(x: minX, y: minY)),
                NSValue(point: NSPoint(x: maxX, y: minY))
            ]
        }
        annotation.userName = NSFullUserName()
        annotation.modificationDate = Date()
        return annotation
    }

    func markup(at point: CGPoint, on page: PDFPage) -> PDFAnnotation? {
        page.annotations.reversed().first {
            MarkupStyle(annotation: $0) != nil && $0.bounds.insetBy(dx: -2, dy: -2).contains(point)
        }
    }

    func setColor(_ color: MarkupColor, for annotation: PDFAnnotation) {
        guard let style = MarkupStyle(annotation: annotation) else { return }
        replaceColor(of: annotation, with: color.annotationColor(for: style))
        undoManager?.setActionName("Change Color")
    }

    private func replaceColor(of annotation: PDFAnnotation, with color: NSColor) {
        let previous = annotation.color
        annotation.color = color
        annotation.modificationDate = Date()
        undoManager?.registerUndo(withTarget: self) { $0.replaceColor(of: annotation, with: previous) }
        refresh(annotation)
    }

    func setNote(_ note: String?, for annotation: PDFAnnotation) {
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        replaceNote(of: annotation, with: (trimmed?.isEmpty ?? true) ? nil : trimmed)
        undoManager?.setActionName("Edit Note")
    }

    private func replaceNote(of annotation: PDFAnnotation, with note: String?) {
        let previous = annotation.contents
        annotation.contents = note
        annotation.modificationDate = Date()
        undoManager?.registerUndo(withTarget: self) { $0.replaceNote(of: annotation, with: previous) }
        refresh(annotation)
    }

    func editNote(for annotation: PDFAnnotation) {
        if let note = NoteEditor.edit(note: annotation.contents) {
            setNote(note, for: annotation)
        }
    }

    func delete(_ annotation: PDFAnnotation) {
        guard let page = annotation.page else { return }
        remove(annotation, from: page)
        undoManager?.setActionName("Delete \(MarkupStyle(annotation: annotation)?.title ?? "Markup")")
    }

    func reveal(_ item: MarkupItem) {
        pdfView.go(to: item.annotation.bounds.insetBy(dx: 0, dy: -40), on: item.page)
    }

    private func add(_ annotation: PDFAnnotation, to page: PDFPage) {
        page.addAnnotation(annotation)
        undoManager?.registerUndo(withTarget: self) { $0.remove(annotation, from: page) }
        reloadMarkupsIfLoaded()
    }

    private func remove(_ annotation: PDFAnnotation, from page: PDFPage) {
        page.removeAnnotation(annotation)
        undoManager?.registerUndo(withTarget: self) { $0.add(annotation, to: page) }
        reloadMarkupsIfLoaded()
    }

    private func refresh(_ annotation: PDFAnnotation) {
        if let page = annotation.page { pdfView.annotationsChanged(on: page) }
        reloadMarkupsIfLoaded()
    }

    func loadMarkupsIfNeeded() {
        guard !markupsLoaded else { return }
        markupsLoaded = true
        reloadMarkups()
    }

    private func reloadMarkupsIfLoaded() {
        if markupsLoaded { reloadMarkups() }
    }

    private func reloadMarkups() {
        guard let document, !isLocked else { markups = []; return }

        var items: [MarkupItem] = []
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            for annotation in page.annotations {
                guard let style = MarkupStyle(annotation: annotation) else { continue }
                items.append(MarkupItem(annotation: annotation, page: page, pageIndex: index,
                                        style: style, text: text(of: annotation, on: page)))
            }
        }
        markups = items.sorted {
            $0.pageIndex != $1.pageIndex ? $0.pageIndex < $1.pageIndex : $0.annotation.bounds.maxY > $1.annotation.bounds.maxY
        }
    }

    private func text(of annotation: PDFAnnotation, on page: PDFPage) -> String {
        let points = (annotation.quadrilateralPoints ?? []).map(\.pointValue)
        let origin = annotation.bounds.origin
        var lines: [String] = []

        stride(from: 0, to: points.count - points.count % 4, by: 4).forEach { start in
            let quad = points[start..<start + 4]
            let xs = quad.map(\.x), ys = quad.map(\.y)
            let rect = CGRect(x: origin.x + (xs.min() ?? 0), y: origin.y + (ys.min() ?? 0),
                              width: (xs.max() ?? 0) - (xs.min() ?? 0), height: (ys.max() ?? 0) - (ys.min() ?? 0))
            if let line = page.selection(for: rect)?.string { lines.append(line) }
        }

        if lines.isEmpty, let whole = page.selection(for: annotation.bounds)?.string {
            lines.append(whole)
        }

        return lines.joined(separator: " ")
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}
