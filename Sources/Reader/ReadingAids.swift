import AppKit
import AVFoundation
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

final class ReadingRulerView: NSView {
    var isActive = false {
        didSet {
            guard oldValue != isActive else { return }
            if !isActive { pointerY = nil }
            needsDisplay = true
        }
    }

    private var pointerY: CGFloat?
    private var trackingArea: NSTrackingArea?
    private let bandHeight: CGFloat = 34

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: .zero,
                                  options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        guard isActive else { return }
        pointerY = convert(event.locationInWindow, from: nil).y
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        pointerY = nil
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard isActive, let y = pointerY else { return }
        let top = min(bounds.maxY, y + bandHeight / 2)
        let bottom = max(bounds.minY, y - bandHeight / 2)

        NSColor.black.withAlphaComponent(0.45).setFill()
        NSRect(x: 0, y: top, width: bounds.width, height: bounds.maxY - top).fill()
        NSRect(x: 0, y: 0, width: bounds.width, height: bottom).fill()

        NSColor.controlAccentColor.withAlphaComponent(0.7).setFill()
        NSRect(x: 0, y: bottom, width: bounds.width, height: 1).fill()
    }
}

final class ReaderContainerView: NSView {
    let ruler = ReadingRulerView()

    init(pdfView: PDFView) {
        super.init(frame: .zero)
        wantsLayer = true

        pdfView.frame = bounds
        pdfView.autoresizingMask = [.width, .height]
        addSubview(pdfView)

        ruler.frame = bounds
        ruler.autoresizingMask = [.width, .height]
        ruler.wantsLayer = true
        addSubview(ruler)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }
}

final class SpeechReader: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    var onFinish: (() -> Void)?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func speak(_ text: String) {
        synthesizer.stopSpeaking(at: .immediate)
        synthesizer.speak(AVSpeechUtterance(string: text))
    }

    func stop() {
        onFinish = nil
        synthesizer.stopSpeaking(at: .immediate)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { [weak self] in self?.onFinish?() }
    }
}

enum RecentlyClosed {
    private static var urls: [URL] = []

    static func remember(_ url: URL) {
        urls.removeAll { $0 == url }
        urls.append(url)
        if urls.count > 20 { urls.removeFirst() }
    }

    static func reopenLast() {
        while let url = urls.popLast() {
            if FileManager.default.fileExists(atPath: url.path) {
                PDFOpener.open(url)
                return
            }
        }
        NSSound.beep()
    }
}

extension PDFController {
    var documentTitle: String {
        let attributes = document?.documentAttributes ?? [:]
        if let title = attributes[PDFDocumentAttribute.titleAttribute] as? String,
           !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return title
        }
        return document?.documentURL?.deletingPathExtension().lastPathComponent ?? "Document"
    }

    func toggleReadAloud() {
        isReadingAloud ? stopReadingAloud() : startReadingAloud()
    }

    func startReadingAloud() {
        guard document != nil, !isLocked else { return }
        isReadingAloud = true

        if let selected = pdfView.currentSelection?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
           !selected.isEmpty {
            speech.onFinish = { [weak self] in self?.isReadingAloud = false }
            speech.speak(selected)
        } else {
            speakPage(at: currentPage)
        }
    }

    func stopReadingAloud() {
        isReadingAloud = false
        speech.stop()
    }

    private func speakPage(at index: Int) {
        guard isReadingAloud, let document, index < document.pageCount else {
            stopReadingAloud()
            return
        }

        let text = document.page(at: index)?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !text.isEmpty else {
            speakPage(at: index + 1)
            return
        }

        if index != currentPage { go(toPage: index) }
        speech.onFinish = { [weak self] in self?.speakPage(at: index + 1) }
        speech.speak(text)
    }

    func loadWordCounts() {
        guard let url = document?.documentURL, !isLocked else { return }
        Task.detached(priority: .utility) { [weak self] in
            guard let copy = PDFDocument(url: url), !copy.isLocked else { return }
            let counts = (0..<copy.pageCount).map { index in
                copy.page(at: index)?.string?
                    .split(whereSeparator: { $0.isWhitespace || $0.isNewline })
                    .count ?? 0
            }
            await MainActor.run {
                self?.wordCounts = counts
                self?.updateReadingTime()
            }
        }
    }

    func updateReadingTime() {
        guard !wordCounts.isEmpty, wordCounts.count == pageCount, currentPage < wordCounts.count else {
            if readingTimeLeft != nil { readingTimeLeft = nil }
            return
        }

        let wordsPerMinute = 230.0
        let documentWords = wordCounts[currentPage...].reduce(0, +)
        guard documentWords > 0 else {
            readingTimeLeft = nil
            return
        }

        let documentText = "About \(Self.duration(words: documentWords, wordsPerMinute: wordsPerMinute)) left in this document"
        if let nextChapter = chapterStarts.first(where: { $0 > currentPage }), nextChapter - 1 < wordCounts.count {
            let chapterWords = wordCounts[currentPage...(nextChapter - 1)].reduce(0, +)
            readingTimeLeft = "\(Self.duration(words: chapterWords, wordsPerMinute: wordsPerMinute)) left in chapter"
            readingTimeDetail = documentText
        } else {
            readingTimeLeft = "\(Self.duration(words: documentWords, wordsPerMinute: wordsPerMinute)) left"
            readingTimeDetail = documentText
        }
    }

    private var chapterStarts: [Int] {
        func collect(_ nodes: [OutlineNode]) -> [Int] {
            nodes.flatMap { node in [node.pageIndex].compactMap { $0 } + collect(node.children ?? []) }
        }
        return Array(Set(collect(outline))).sorted()
    }

    private static func duration(words: Int, wordsPerMinute: Double) -> String {
        let minutes = max(1, Int((Double(words) / wordsPerMinute).rounded(.up)))
        guard minutes >= 60 else { return "\(minutes) min" }
        let hours = minutes / 60
        let rest = minutes % 60
        return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
    }

    /// The document's highlights and notes as Markdown, grouped by page, or nil if there are none.
    func highlightsMarkdown() -> String? {
        loadMarkupsIfNeeded()
        guard !markups.isEmpty else { return nil }

        var lines = ["# \(documentTitle)", ""]
        for pageIndex in Set(markups.map(\.pageIndex)).sorted() {
            lines.append("## Page \(pageLabel(for: pageIndex))")
            lines.append("")
            for item in markups where item.pageIndex == pageIndex {
                if !item.text.isEmpty { lines.append("> \(item.text)") }
                if let note = item.note {
                    if !item.text.isEmpty { lines.append("") }
                    lines.append("Note: \(note)")
                }
                lines.append("")
            }
        }
        return lines.joined(separator: "\n")
    }

    /// With the setting on, writes "<name>.highlights.md" beside the PDF each time it's saved.
    func syncHighlightsFile(nextTo pdfURL: URL) {
        guard HighlightSync.isEnabled else { return }
        let url = HighlightSync.fileURL(for: pdfURL)
        let markdown = highlightsMarkdown()
            ?? (FileManager.default.fileExists(atPath: url.path) ? "# \(documentTitle)\n\nNo highlights yet.\n" : nil)
        guard let markdown else { return }
        try? markdown.write(to: url, atomically: true, encoding: .utf8)
    }

    func exportHighlights() {
        guard let markdown = highlightsMarkdown() else {
            let alert = NSAlert()
            alert.messageText = "No highlights yet"
            alert.informativeText = "Highlight some text or add notes first, then export them."
            alert.runModal()
            return
        }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = "\(documentTitle) - Highlights.md"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            try markdown.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            NSApp.presentError(error)
        }
    }

    func copySelectionAsQuote() {
        guard let document, let selection = pdfView.currentSelection,
              let page = selection.pages.first, let raw = selection.string else { return }

        let text = raw.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        guard !text.isEmpty else { return }

        let label = page.label.flatMap { $0.isEmpty ? nil : $0 } ?? "\(document.index(for: page) + 1)"
        let quote = "“\(text)” — \(documentTitle), p. \(label)"

        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(quote, forType: .string)
    }

    func lookUpSelection() {
        guard let selection = pdfView.currentSelection,
              let text = selection.string?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty,
              let page = selection.pages.first else { return }

        let bounds = selection.bounds(for: page)
        let point = pdfView.convert(CGPoint(x: bounds.minX, y: bounds.minY), from: page)
        pdfView.showDefinition(for: NSAttributedString(string: text), at: point)
    }
}

struct PageAdjustmentsView: View {
    @AppStorage(Prefs.brightness) private var brightness = 0.0
    @AppStorage(Prefs.contrast) private var contrast = 1.0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Page Adjustments")
                .font(.headline)

            VStack(alignment: .leading, spacing: 4) {
                Label("Brightness", systemImage: "sun.max")
                    .font(.callout)
                Slider(value: $brightness, in: -0.3...0.3)
            }

            VStack(alignment: .leading, spacing: 4) {
                Label("Contrast", systemImage: "circle.lefthalf.filled")
                    .font(.callout)
                Slider(value: $contrast, in: 0.6...1.4)
            }

            Button("Reset") {
                brightness = 0
                contrast = 1
            }
            .disabled(brightness == 0 && contrast == 1)
        }
        .padding(16)
        .frame(width: 260)
    }
}

enum HighlightSync {
    static let enabledKey = "syncHighlightsMarkdown"

    static var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: enabledKey)
    }

    /// "Paper.pdf" → "Paper.highlights.md" in the same folder.
    static func fileURL(for pdfURL: URL) -> URL {
        pdfURL.deletingPathExtension().appendingPathExtension("highlights").appendingPathExtension("md")
    }
}
