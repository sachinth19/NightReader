import AppKit
import PDFKit
import UniformTypeIdentifiers

extension PDFController {
    var canEditPages: Bool {
        document != nil && !isLocked
    }

    var targetPages: [PDFPage] {
        guard let document else { return [] }
        let selected = (thumbnailView.selectedPages ?? []).filter { document.index(for: $0) != NSNotFound }
        if !selected.isEmpty {
            return selected.sorted { document.index(for: $0) < document.index(for: $1) }
        }
        return pdfView.currentPage.map { [$0] } ?? []
    }

    func rotateTargetPages(by degrees: Int) {
        let pages = targetPages
        guard canEditPages, !pages.isEmpty else { return }
        rotate(pages, by: degrees)
        undoManager?.setActionName(degrees < 0 ? "Rotate Left" : "Rotate Right")
    }

    private func rotate(_ pages: [PDFPage], by degrees: Int) {
        pages.forEach { $0.rotation = (($0.rotation + degrees) % 360 + 360) % 360 }
        undoManager?.registerUndo(withTarget: self) { $0.rotate(pages, by: -degrees) }
        pdfView.layoutDocumentView()
        thumbnailView.needsDisplay = true
    }

    func deleteTargetPages() {
        guard canEditPages, let document else { return }
        let pages = targetPages
        guard !pages.isEmpty else { return }

        guard pages.count < document.pageCount else {
            NSSound.beep()
            return
        }

        let alert = NSAlert()
        alert.messageText = pages.count == 1 ? "Delete this page?" : "Delete \(pages.count) pages?"
        alert.informativeText = "You can undo this with ⌘Z. The file changes only when you save."
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        remove(pages)
        undoManager?.setActionName(pages.count == 1 ? "Delete Page" : "Delete Pages")
    }

    func insertBlankPage() {
        guard canEditPages, let document else { return }
        let reference = pdfView.currentPage ?? document.page(at: 0)
        let size = reference?.bounds(for: .mediaBox).size ?? CGSize(width: 612, height: 792)

        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.white.setFill()
            rect.fill()
            return true
        }
        guard let page = PDFPage(image: image) else { return }

        let index = reference.map { document.index(for: $0) + 1 } ?? 0
        insert([(page: page, index: index)])
        undoManager?.setActionName("Insert Blank Page")
        pdfView.go(to: page)
    }

    func insertPagesFromFile() {
        guard canEditPages, let document else { return }
        guard let url = PDFOpener.pickPDFs(title: "Insert Pages from PDF", prompt: "Insert", multiple: false).first,
              let source = PDFDocument(url: url) else { return }

        guard !source.isLocked else {
            presentProblem("“\(url.lastPathComponent)” is password protected. Open it and remove the password first.")
            return
        }

        let start = pdfView.currentPage.map { document.index(for: $0) + 1 } ?? document.pageCount
        let pages = (0..<source.pageCount).compactMap { source.page(at: $0)?.copy() as? PDFPage }
        guard !pages.isEmpty else { return }

        insert(pages.enumerated().map { (page: $0.element, index: start + $0.offset) })
        undoManager?.setActionName("Insert Pages")
        pdfView.go(to: pages[0])
    }

    func moveTargetPage(by offset: Int) {
        guard canEditPages, let document, let page = targetPages.first else { return }
        let index = document.index(for: page)
        let destination = index + offset
        guard destination >= 0, destination < document.pageCount else {
            NSSound.beep()
            return
        }
        exchange(index, destination)
        undoManager?.setActionName(offset < 0 ? "Move Page Up" : "Move Page Down")
        pdfView.go(to: page)
    }

    func moveTargetPageToPosition() {
        guard canEditPages, let document, let page = targetPages.first else { return }
        let index = document.index(for: page)
        guard let position = NumberPrompt.ask(
            title: "Move Page",
            message: "Move page \(index + 1) to position (1–\(document.pageCount)):",
            initial: index + 1,
            range: 1...document.pageCount,
            confirm: "Move"
        ) else { return }

        move(from: index, to: position - 1)
        undoManager?.setActionName("Move Page")
        pdfView.go(to: page)
    }

    func exportTargetPages() {
        let pages = targetPages
        guard canEditPages, !pages.isEmpty else { return }

        let output = PDFDocument()
        pages.enumerated().forEach { offset, page in
            if let copy = page.copy() as? PDFPage { output.insert(copy, at: offset) }
        }

        let base = documentBaseName
        let suffix = pages.count == 1 ? "Page \(pageNumber(of: pages[0]))" : "\(pages.count) Pages"
        guard let url = PDFFileTools.askForDestination(suggestedName: "\(base) - \(suffix).pdf") else { return }
        PDFFileTools.write(output, to: url, thenOpen: true)
    }

    func splitDocument() {
        guard canEditPages, let document, document.pageCount > 1 else { return }
        guard let size = NumberPrompt.ask(
            title: "Split PDF",
            message: "Pages per file (this PDF has \(document.pageCount) pages):",
            initial: max(1, document.pageCount / 2),
            range: 1...max(1, document.pageCount - 1),
            confirm: "Choose Folder…"
        ), let folder = PDFFileTools.askForFolder() else { return }

        let base = documentBaseName
        var written: [URL] = []
        for (part, start) in stride(from: 0, to: document.pageCount, by: size).enumerated() {
            let output = PDFDocument()
            for (offset, index) in (start..<min(start + size, document.pageCount)).enumerated() {
                if let copy = document.page(at: index)?.copy() as? PDFPage { output.insert(copy, at: offset) }
            }
            let url = PDFFileTools.uniqueURL(in: folder, name: "\(base) - Part \(part + 1)")
            if output.write(to: url) { written.append(url) }
        }

        if written.isEmpty {
            presentProblem("The PDF couldn’t be split. Check that you can save files in that folder.")
        } else {
            NSWorkspace.shared.activateFileViewerSelecting(written)
        }
    }

    private var documentBaseName: String {
        (document?.documentURL?.deletingPathExtension().lastPathComponent).flatMap { $0.isEmpty ? nil : $0 } ?? "Document"
    }

    private func pageNumber(of page: PDFPage) -> Int {
        (document?.index(for: page) ?? 0) + 1
    }

    private func insert(_ entries: [(page: PDFPage, index: Int)]) {
        guard let document else { return }
        let ordered = entries.sorted { $0.index < $1.index }
        ordered.forEach { document.insert($0.page, at: min($0.index, document.pageCount)) }
        let pages = ordered.map(\.page)
        undoManager?.registerUndo(withTarget: self) { $0.remove(pages) }
        documentStructureDidChange()
    }

    private func remove(_ pages: [PDFPage]) {
        guard let document else { return }
        let entries = pages
            .map { (page: $0, index: document.index(for: $0)) }
            .filter { $0.index != NSNotFound }
            .sorted { $0.index > $1.index }
        entries.forEach { document.removePage(at: $0.index) }
        undoManager?.registerUndo(withTarget: self) { $0.insert(entries) }
        documentStructureDidChange()
    }

    private func exchange(_ first: Int, _ second: Int) {
        document?.exchangePage(at: first, withPageAt: second)
        undoManager?.registerUndo(withTarget: self) { $0.exchange(first, second) }
        documentStructureDidChange()
    }

    private func move(from source: Int, to destination: Int) {
        guard let document, source != destination, let page = document.page(at: source) else { return }
        document.removePage(at: source)
        document.insert(page, at: destination)
        undoManager?.registerUndo(withTarget: self) { $0.move(from: destination, to: source) }
        documentStructureDidChange()
    }

    func makePageMenu() -> NSMenu {
        let menu = NSMenu()
        let items: [NSMenuItem] = [
            ActionMenuItem(title: "Rotate Left", image: "rotate.left") { [weak self] in self?.rotateTargetPages(by: -90) },
            ActionMenuItem(title: "Rotate Right", image: "rotate.right") { [weak self] in self?.rotateTargetPages(by: 90) },
            .separator(),
            ActionMenuItem(title: "Move Up", image: "arrow.up") { [weak self] in self?.moveTargetPage(by: -1) },
            ActionMenuItem(title: "Move Down", image: "arrow.down") { [weak self] in self?.moveTargetPage(by: 1) },
            ActionMenuItem(title: "Move To…", image: "arrow.up.arrow.down") { [weak self] in self?.moveTargetPageToPosition() },
            .separator(),
            ActionMenuItem(title: "Insert Blank Page", image: "doc.badge.plus") { [weak self] in self?.insertBlankPage() },
            ActionMenuItem(title: "Insert Pages from File…", image: "doc.on.doc") { [weak self] in self?.insertPagesFromFile() },
            ActionMenuItem(title: "Export Selected Pages…", image: "square.and.arrow.up") { [weak self] in self?.exportTargetPages() },
            .separator(),
            ActionMenuItem(title: "Delete", image: "trash") { [weak self] in self?.deleteTargetPages() }
        ]
        items.forEach { menu.addItem($0) }
        return menu
    }

    func presentProblem(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "Something went wrong"
        alert.informativeText = message
        alert.runModal()
    }
}

enum PDFFileTools {
    static func combinePDFs() {
        let urls = PDFOpener.pickPDFs(title: "Choose PDFs to Combine", prompt: "Combine")
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        guard urls.count > 1 else {
            if urls.count == 1 { alert("Choose at least two PDFs to combine.") }
            return
        }

        let output = PDFDocument()
        var skipped: [String] = []
        for url in urls {
            guard let source = PDFDocument(url: url), !source.isLocked else {
                skipped.append(url.lastPathComponent)
                continue
            }
            for index in 0..<source.pageCount {
                if let copy = source.page(at: index)?.copy() as? PDFPage {
                    output.insert(copy, at: output.pageCount)
                }
            }
        }

        guard output.pageCount > 0, let destination = askForDestination(suggestedName: "Combined.pdf") else { return }
        write(output, to: destination, thenOpen: true)

        if !skipped.isEmpty {
            alert("These files were skipped because they couldn’t be read or are password protected:\n\(skipped.joined(separator: "\n"))")
        }
    }

    static func askForDestination(suggestedName: String) -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = suggestedName
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func askForFolder() -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Choose a Folder"
        panel.prompt = "Save Here"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func uniqueURL(in folder: URL, name: String) -> URL {
        var url = folder.appendingPathComponent(name).appendingPathExtension("pdf")
        var counter = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(name) \(counter)").appendingPathExtension("pdf")
            counter += 1
        }
        return url
    }

    static func write(_ document: PDFDocument, to url: URL, thenOpen: Bool) {
        guard document.write(to: url) else {
            alert("The PDF couldn’t be saved. Check that you can save files in that folder.")
            return
        }
        if thenOpen { PDFOpener.open(url) }
    }

    private static func alert(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "Night Reader"
        alert.informativeText = message
        alert.runModal()
    }
}
