import AppKit
import CoreImage
import PDFKit

/// A small floating window that keeps part of a page in view, such as a figure or an equation,
/// while you read on elsewhere in the document. It shows the live page, so zoom and scrolling work.
final class SnapshotWindowController: NSWindowController, NSWindowDelegate {
    private let snapshotView = PDFView()
    private let regionWidth: CGFloat
    var onClose: ((SnapshotWindowController) -> Void)?

    init(document: PDFDocument, page: PDFPage, region: CGRect, filters: [CIFilter], background: NSColor) {
        regionWidth = max(region.width, 40)
        let width = min(max(region.width * 1.2, 280), 640)
        let height = min(max(width * region.height / regionWidth, 110), 560)

        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                            styleMask: [.titled, .closable, .resizable, .utilityWindow],
                            backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.minSize = NSSize(width: 160, height: 80)
        panel.title = SnapshotWindowController.title(for: page, in: document)
        super.init(window: panel)
        panel.delegate = self

        snapshotView.document = document
        snapshotView.displayMode = .singlePageContinuous
        snapshotView.displaysPageBreaks = false
        snapshotView.pageShadowsEnabled = false
        snapshotView.autoScales = false
        snapshotView.wantsLayer = true
        snapshotView.layerUsesCoreImageFilters = true
        apply(filters: filters, background: background)
        panel.contentView = snapshotView
        panel.center()

        let destination = PDFDestination(page: page, at: CGPoint(x: region.minX, y: region.maxY))
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.fitWidth()
            self.snapshotView.go(to: destination)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Keeps the snapshot in the same reading colours as its document window.
    func apply(filters: [CIFilter], background: NSColor) {
        snapshotView.contentFilters = filters
        snapshotView.backgroundColor = background
    }

    private func fitWidth() {
        let width = snapshotView.bounds.width
        guard width > 0 else { return }
        snapshotView.scaleFactor = width / regionWidth
    }

    func windowDidResize(_ notification: Notification) {
        fitWidth()
    }

    func windowWillClose(_ notification: Notification) {
        onClose?(self)
    }

    private static func title(for page: PDFPage, in document: PDFDocument) -> String {
        let name = document.documentURL?.deletingPathExtension().lastPathComponent ?? "Snapshot"
        let label = page.label.flatMap { $0.isEmpty ? nil : $0 } ?? "\(document.index(for: page) + 1)"
        return "\(name) · Page \(label)"
    }
}

extension PDFController {
    func takeSnapshot(of region: CGRect, on page: PDFPage) {
        guard let document, !isLocked else { return }
        let clipped = region.intersection(page.bounds(for: .cropBox))
        guard !clipped.isNull, clipped.width >= 24, clipped.height >= 24 else { return }

        let snapshot = SnapshotWindowController(document: document, page: page, region: clipped,
                                                filters: pdfView.contentFilters,
                                                background: pdfView.backgroundColor)
        snapshot.onClose = { [weak self] closed in
            self?.snapshots.removeAll { $0 === closed }
        }
        if let previous = snapshots.last?.window, let window = snapshot.window {
            let topLeft = NSPoint(x: previous.frame.minX, y: previous.frame.maxY)
            window.setFrameTopLeftPoint(window.cascadeTopLeft(from: topLeft))
        }
        snapshots.append(snapshot)
        snapshot.showWindow(nil)
    }

    /// A snapshot of a band of the page around a point, used when the reader clicks instead of dragging.
    func takeSnapshot(around point: CGPoint, on page: PDFPage) {
        let box = page.bounds(for: .cropBox)
        takeSnapshot(of: CGRect(x: box.minX, y: point.y - 130, width: box.width, height: 260), on: page)
    }

    func applySnapshotAppearance() {
        snapshots.forEach { $0.apply(filters: pdfView.contentFilters, background: pdfView.backgroundColor) }
    }

    func closeSnapshots() {
        let open = snapshots
        snapshots = []
        open.forEach { $0.close() }
    }
}
