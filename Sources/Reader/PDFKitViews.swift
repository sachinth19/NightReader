import SwiftUI
import PDFKit

final class AppearanceCoordinator {
    var appliedKey: String?
}

struct PDFKitView: NSViewRepresentable {
    let controller: PDFController
    let appearance: ReadingAppearance
    let showsRuler: Bool

    func makeCoordinator() -> AppearanceCoordinator { AppearanceCoordinator() }

    func makeNSView(context: Context) -> ReaderContainerView {
        let controller = controller
        DispatchQueue.main.async { controller.restoreReadingStateIfNeeded() }
        return controller.containerView
    }

    func updateNSView(_ view: ReaderContainerView, context: Context) {
        view.ruler.isActive = showsRuler
        guard context.coordinator.appliedKey != appearance.key else { return }
        context.coordinator.appliedKey = appearance.key
        controller.pdfView.contentFilters = appearance.filters
        controller.pdfView.backgroundColor = appearance.gapColor
        controller.applySnapshotAppearance()
    }
}

struct ThumbnailSidebar: NSViewRepresentable {
    let controller: PDFController
    let appearance: ReadingAppearance

    func makeCoordinator() -> AppearanceCoordinator { AppearanceCoordinator() }

    func makeNSView(context: Context) -> PDFThumbnailView { controller.thumbnailView }

    func updateNSView(_ view: PDFThumbnailView, context: Context) {
        guard context.coordinator.appliedKey != appearance.key else { return }
        context.coordinator.appliedKey = appearance.key
        view.contentFilters = appearance.filters
    }
}
