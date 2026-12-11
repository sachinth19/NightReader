import AppKit
import CoreText
import PDFKit
import Vision

/// Makes scanned pages searchable: Apple's on-device text recognition (Vision) reads each page,
/// and Night Reader adds the words as an invisible text layer. The page looks exactly the same,
/// but its text can now be found, selected, highlighted and read aloud. Nothing leaves the Mac.
struct RecognizedWord {
    let text: String
    /// In page space, inside the page's crop box.
    let rect: CGRect
}

enum TextRecognizer {
    /// Pages with (almost) no text of their own are scans that need recognising.
    static func needsRecognition(_ page: PDFPage) -> Bool {
        let text = page.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.count < 3
    }

    static func recognize(_ page: PDFPage) -> [RecognizedWord] {
        let box = page.bounds(for: .cropBox)
        guard box.width > 0, box.height > 0 else { return [] }

        // Render with the long side near 3000 pixels: sharp enough for small print, light on memory.
        let scale = min(3000 / max(box.width, box.height), 4)
        let image = page.thumbnail(of: CGSize(width: box.width * scale, height: box.height * scale), for: .cropBox)
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return [] }

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true

        do {
            try VNImageRequestHandler(cgImage: cgImage, options: [:]).perform([request])
        } catch {
            return []
        }

        let wordPattern = try! NSRegularExpression(pattern: #"\S+"#)
        var words: [RecognizedWord] = []

        for observation in request.results ?? [] {
            guard let candidate = observation.topCandidates(1).first else { continue }
            let line = candidate.string
            let nsLine = line as NSString
            var addedWord = false

            // One box per word, so selecting and highlighting follow the words on the page.
            for match in wordPattern.matches(in: line, range: NSRange(location: 0, length: nsLine.length)) {
                guard let range = Range(match.range, in: line),
                      let wordBox = try? candidate.boundingBox(for: range) else { continue }
                words.append(RecognizedWord(text: String(line[range]), rect: pageRect(wordBox.boundingBox, in: box)))
                addedWord = true
            }
            if !addedWord, !line.isEmpty {
                words.append(RecognizedWord(text: line, rect: pageRect(observation.boundingBox, in: box)))
            }
        }
        return words
    }

    /// Vision's boxes are fractions of the image, measured from its bottom-left corner, like PDF page space.
    private static func pageRect(_ normalized: CGRect, in box: CGRect) -> CGRect {
        CGRect(x: box.minX + normalized.minX * box.width,
               y: box.minY + normalized.minY * box.height,
               width: normalized.width * box.width,
               height: normalized.height * box.height)
    }

    /// A copy of the page with the recognized words drawn as invisible text over the original content.
    /// Returns the new page and the document that owns it, which must be kept alive.
    static func pageWithTextLayer(_ page: PDFPage, words: [RecognizedWord]) -> (page: PDFPage, source: PDFDocument)? {
        guard let cgPage = page.pageRef else { return nil }
        var mediaBox = cgPage.getBoxRect(.mediaBox)
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else { return nil }

        context.beginPDFPage(nil)
        // The page's own content, untouched. Annotations aren't drawn; they're moved across separately.
        context.drawPDFPage(cgPage)

        context.setTextDrawingMode(.invisible)
        for word in words where word.rect.width > 1 && word.rect.height > 1 {
            let font = CTFontCreateWithName("Helvetica" as CFString, word.rect.height * 0.9, nil)
            let line = CTLineCreateWithAttributedString(
                NSAttributedString(string: word.text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]))
            let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
            guard width > 0 else { continue }

            context.saveGState()
            context.textMatrix = .identity
            // Sit the baseline a little above the bottom of the box and stretch the word to its width.
            context.translateBy(x: word.rect.minX, y: word.rect.minY + word.rect.height * 0.18)
            context.scaleBy(x: word.rect.width / width, y: 1)
            context.textPosition = .zero
            CTLineDraw(line, context)
            context.restoreGState()
        }

        context.endPDFPage()
        context.closePDF()

        guard let source = PDFDocument(data: data as Data), let newPage = source.page(at: 0) else { return nil }
        newPage.setBounds(page.bounds(for: .cropBox), for: .cropBox)
        newPage.rotation = page.rotation
        return (newPage, source)
    }
}

private final class CancelFlag {
    var isCancelled = false
}

extension PDFController {
    func recognizeText() {
        guard let document, canEditPages else { return }

        let targets = (0..<document.pageCount).filter { index in
            guard let page = document.page(at: index) else { return false }
            return TextRecognizer.needsRecognition(page)
        }

        guard !targets.isEmpty else {
            let alert = NSAlert()
            alert.messageText = "This PDF Already Has Text"
            alert.informativeText = "Every page already contains text you can search and select, so there's nothing to recognize."
            alert.runModal()
            return
        }

        let alert = NSAlert()
        alert.messageText = targets.count == 1
            ? "Recognize Text on 1 Scanned Page?"
            : "Recognize Text on \(targets.count) Scanned Pages?"
        alert.informativeText = "Night Reader reads the pages on this Mac with Apple's text recognition and adds an invisible text layer, so you can search, select and highlight them. The pages look the same. Save the PDF to keep the result; Edit → Undo removes it."
        alert.addButton(withTitle: "Recognize Text")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let flag = CancelFlag()
        let panel = UpdateProgressPanel(title: "Recognizing Text",
                                        message: "Reading page 1 of \(targets.count)…") {
            flag.isCancelled = true
        }
        panel.show()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var results: [(index: Int, words: [RecognizedWord])] = []
            for (position, index) in targets.enumerated() {
                if flag.isCancelled { break }
                DispatchQueue.main.async {
                    panel.setMessage("Reading page \(position + 1) of \(targets.count)…")
                    panel.setProgress(Double(position) / Double(targets.count))
                }
                guard let page = document.page(at: index) else { continue }
                results.append((index, TextRecognizer.recognize(page)))
            }
            DispatchQueue.main.async {
                panel.close()
                guard !flag.isCancelled else { return }
                self?.applyRecognizedText(results)
            }
        }
    }

    private func applyRecognizedText(_ results: [(index: Int, words: [RecognizedWord])]) {
        guard let document else { return }

        var replacements: [(index: Int, page: PDFPage)] = []
        for result in results where !result.words.isEmpty {
            guard let original = document.page(at: result.index),
                  let made = TextRecognizer.pageWithTextLayer(original, words: result.words) else { continue }
            recognizedTextSources.append(made.source)
            replacements.append((result.index, made.page))
        }

        guard !replacements.isEmpty else {
            let alert = NSAlert()
            alert.messageText = "No Text Found"
            alert.informativeText = "Night Reader couldn't find any readable text on the scanned pages."
            alert.runModal()
            return
        }

        swapPages(replacements)
        undoManager?.setActionName("Recognize Text")
    }

    /// Replaces pages in place, carrying their annotations across, and registers the reverse for Undo.
    private func swapPages(_ replacements: [(index: Int, page: PDFPage)]) {
        guard let document else { return }
        var previous: [(index: Int, page: PDFPage)] = []

        for replacement in replacements {
            guard let old = document.page(at: replacement.index) else { continue }
            for annotation in old.annotations {
                old.removeAnnotation(annotation)
                replacement.page.addAnnotation(annotation)
            }
            document.removePage(at: replacement.index)
            document.insert(replacement.page, at: replacement.index)
            previous.append((replacement.index, old))
        }

        undoManager?.registerUndo(withTarget: self) { $0.swapPages(previous) }
        documentStructureDidChange()
        pdfView.layoutDocumentView()
    }
}
