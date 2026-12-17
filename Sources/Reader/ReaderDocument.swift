import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

@objc(ReaderDocument)
final class ReaderDocument: NSDocument {
    private var pdf: PDFDocument?
    private(set) var controller: PDFController?
    private var windowObservers: [NSObjectProtocol] = []

    override class var autosavesInPlace: Bool { false }

    override class func canConcurrentlyReadDocuments(ofType typeName: String) -> Bool { true }

    override func read(from url: URL, ofType typeName: String) throws {
        guard let document = PDFDocument(url: url) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        pdf = document
    }

    override func data(ofType typeName: String) throws -> Data {
        guard let data = controller?.dataForSaving() ?? pdf?.dataRepresentation() else {
            throw CocoaError(.fileWriteUnknown)
        }
        return data
    }

    override func makeWindowControllers() {
        let controller = PDFController(document: pdf, undoManager: undoManager, stateKey: fileURL?.standardizedFileURL.path)
        controller.onEdit = { [weak self] in self?.updateChangeCount(.changeDone) }
        self.controller = controller

        let hosting = NSHostingController(rootView: ReaderView(document: self, controller: controller))
        hosting.sceneBridgingOptions = [.toolbars]

        let window = NSWindow(contentViewController: hosting)
        // No .fullSizeContentView: the PDF stays below the toolbar, which keeps the standard
        // translucent macOS look instead of showing the page area through it.
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.toolbarStyle = .unified
        window.setContentSize(NSSize(width: 1180, height: 820))
        window.minSize = NSSize(width: 760, height: 520)
        window.tabbingMode = .preferred
        window.tabbingIdentifier = "NightReaderDocument"
        window.center()

        let windowController = NSWindowController(window: window)
        windowController.shouldCascadeWindows = true
        addWindowController(windowController)

        windowObservers.append(NotificationCenter.default.addObserver(
            forName: NSWindow.didExitFullScreenNotification, object: window, queue: .main
        ) { [weak self, weak window] _ in
            guard let controller = self?.controller, controller.isFocusMode else { return }
            controller.isFocusMode = false
            window?.toolbar?.isVisible = true
        })
    }

    override func save(to url: URL, ofType typeName: String, for saveOperation: NSDocument.SaveOperationType,
                       completionHandler: @escaping (Error?) -> Void) {
        super.save(to: url, ofType: typeName, for: saveOperation) { [weak self] error in
            if error == nil, saveOperation != .autosaveElsewhereOperation, saveOperation != .autosaveInPlaceOperation {
                self?.controller?.syncHighlightsFile(nextTo: url)
            }
            completionHandler(error)
        }
    }

    override func close() {
        controller?.stopReadingAloud()
        controller?.closeSnapshots()
        windowObservers.forEach { NotificationCenter.default.removeObserver($0) }
        windowObservers = []
        super.close()
    }

    override func canClose(withDelegate delegate: Any, shouldClose shouldCloseSelector: Selector?, contextInfo: UnsafeMutableRawPointer?) {
        guard isDocumentEdited, let window = windowControllers.first?.window else {
            super.canClose(withDelegate: delegate, shouldClose: shouldCloseSelector, contextInfo: contextInfo)
            return
        }

        let reply: (Bool) -> Void = { [weak self] shouldClose in
            guard let self else { return }
            Self.reply(to: delegate, selector: shouldCloseSelector, document: self,
                       shouldClose: shouldClose, contextInfo: contextInfo)
        }

        let alert = NSAlert()
        alert.messageText = "Do you want to save the changes made to “\(displayName ?? "this document")”?"
        alert.informativeText = "Your highlights and notes will be lost if you don’t save them."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Save As…")
        let discard = alert.addButton(withTitle: "Don’t Save")
        discard.keyEquivalent = "d"
        discard.keyEquivalentModifierMask = .command
        let cancel = alert.addButton(withTitle: "Cancel")
        cancel.keyEquivalent = "\u{1b}"

        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self else { return }
            switch response {
            case .alertFirstButtonReturn:
                self.saveInPlace(completion: reply)
            case .alertSecondButtonReturn:
                self.saveCopy(from: window, completion: reply)
            case .alertThirdButtonReturn:
                reply(true)
            default:
                reply(false)
            }
        }
    }

    private func saveInPlace(completion: @escaping (Bool) -> Void) {
        guard let fileURL, let fileType else {
            saveCopy(from: windowControllers.first?.window, completion: completion)
            return
        }
        save(to: fileURL, ofType: fileType, for: .saveOperation) { [weak self] error in
            if let error { _ = self?.presentError(error) }
            completion(error == nil)
        }
    }

    private func saveCopy(from window: NSWindow?, completion: @escaping (Bool) -> Void) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.canCreateDirectories = true
        panel.directoryURL = fileURL?.deletingLastPathComponent()
        panel.nameFieldStringValue = suggestedCopyName

        let handle: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard let self, response == .OK, let url = panel.url else {
                completion(false)
                return
            }
            self.save(to: url, ofType: self.fileType ?? UTType.pdf.identifier, for: .saveAsOperation) { error in
                if let error { _ = self.presentError(error) }
                completion(error == nil)
            }
        }

        if let window {
            panel.beginSheetModal(for: window, completionHandler: handle)
        } else {
            handle(panel.runModal())
        }
    }

    private var suggestedCopyName: String {
        let base = fileURL?.deletingPathExtension().lastPathComponent ?? displayName ?? "Document"
        return "\(base) (annotated).pdf"
    }

    private static func reply(to delegate: Any, selector: Selector?, document: NSDocument,
                              shouldClose: Bool, contextInfo: UnsafeMutableRawPointer?) {
        guard let selector, let target = delegate as? NSObject, target.responds(to: selector) else { return }
        typealias Callback = @convention(c) (NSObject, Selector, NSDocument, Bool, UnsafeMutableRawPointer?) -> Void
        let callback = unsafeBitCast(target.method(for: selector), to: Callback.self)
        callback(target, selector, document, shouldClose, contextInfo)
    }
}

extension ReaderDocument {
    @objc func highlightSelection(_ sender: Any?) { controller?.applyMarkup(.highlight, color: .current) }
    @objc func underlineSelection(_ sender: Any?) { controller?.applyMarkup(.underline, color: .current) }
    @objc func strikethroughSelection(_ sender: Any?) { controller?.applyMarkup(.strikethrough, color: .current) }

    @objc func zoomInDocument(_ sender: Any?) { controller?.zoomIn() }
    @objc func zoomOutDocument(_ sender: Any?) { controller?.zoomOut() }
    @objc func zoomToActualSize(_ sender: Any?) { controller?.actualSize() }
    @objc func zoomToFitWidth(_ sender: Any?) { controller?.fitWidth() }
    @objc func zoomToFitPage(_ sender: Any?) { controller?.fitPage() }
    @objc func toggleBookmark(_ sender: Any?) { controller?.toggleBookmark() }

    @objc func rotatePagesLeft(_ sender: Any?) { controller?.rotateTargetPages(by: -90) }
    @objc func rotatePagesRight(_ sender: Any?) { controller?.rotateTargetPages(by: 90) }
    @objc func deletePages(_ sender: Any?) { controller?.deleteTargetPages() }
    @objc func insertBlankPage(_ sender: Any?) { controller?.insertBlankPage() }
    @objc func insertPagesFromFile(_ sender: Any?) { controller?.insertPagesFromFile() }
    @objc func movePageUp(_ sender: Any?) { controller?.moveTargetPage(by: -1) }
    @objc func movePageDown(_ sender: Any?) { controller?.moveTargetPage(by: 1) }
    @objc func movePageToPosition(_ sender: Any?) { controller?.moveTargetPageToPosition() }
    @objc func exportPages(_ sender: Any?) { controller?.exportTargetPages() }
    @objc func splitDocument(_ sender: Any?) { controller?.splitDocument() }

    @objc func setDocumentPassword(_ sender: Any?) {
        guard let controller, controller.canEditPages, let password = PasswordPrompt.askForNewPassword() else { return }
        controller.setPassword(password)
    }

    @objc func removeDocumentPassword(_ sender: Any?) {
        guard let controller, controller.isPasswordProtected else {
            NSSound.beep()
            return
        }
        controller.setPassword(nil)
    }

    @objc func addTextBox(_ sender: Any?) { controller?.addTextBox() }
    @objc func addRectangle(_ sender: Any?) { controller?.addShape(.rectangle) }
    @objc func addOval(_ sender: Any?) { controller?.addShape(.oval) }
    @objc func addLine(_ sender: Any?) { controller?.addShape(.line) }
    @objc func addArrow(_ sender: Any?) { controller?.addShape(.arrow) }
    @objc func addSignature(_ sender: Any?) { controller?.addSignature(useSaved: false) }
    @objc func addSavedSignature(_ sender: Any?) { controller?.addSignature(useSaved: true) }
    @objc func replaceText(_ sender: Any?) { controller?.replaceSelectedText() }

    @objc func toggleReadAloud(_ sender: Any?) { controller?.toggleReadAloud() }
    @objc func exportHighlights(_ sender: Any?) { controller?.exportHighlights() }
    @objc func copyAsQuote(_ sender: Any?) { controller?.copySelectionAsQuote() }
    @objc func lookUpSelection(_ sender: Any?) { controller?.lookUpSelection() }

    @objc func toggleFocusMode(_ sender: Any?) {
        guard let controller, let window = windowControllers.first?.window else { return }
        let entering = !controller.isFocusMode
        controller.isFocusMode = entering
        window.toolbar?.isVisible = !entering
        if entering != window.styleMask.contains(.fullScreen) {
            window.toggleFullScreen(nil)
        }
    }

    @objc func showNextPage(_ sender: Any?) { controller?.nextPage() }
    @objc func showPreviousPage(_ sender: Any?) { controller?.previousPage() }
    @objc func showFirstPage(_ sender: Any?) { controller?.firstPage() }
    @objc func showLastPage(_ sender: Any?) { controller?.lastPage() }

    @objc func findNextMatch(_ sender: Any?) { controller?.findNext() }
    @objc func findPreviousMatch(_ sender: Any?) { controller?.findPrevious() }

    @objc func toggleSnapshotMode(_ sender: Any?) { controller?.isSnapshotMode.toggle() }
    @objc func recognizeText(_ sender: Any?) { controller?.recognizeText() }
}
