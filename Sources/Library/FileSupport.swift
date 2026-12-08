import AppKit
import PDFKit
import UniformTypeIdentifiers

enum PDFOpener {
    static func open(_ url: URL) {
        NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
            if let error { NSApp.presentError(error) }
        }
    }

    static func showOpenPanel() {
        pickPDFs(title: "Open PDF", prompt: "Open").forEach(open)
    }

    static func pickPDFs(title: String, prompt: String, multiple: Bool = true) -> [URL] {
        let panel = NSOpenPanel()
        panel.title = title
        panel.prompt = prompt
        panel.allowedContentTypes = [.pdf]
        panel.allowsMultipleSelection = multiple
        panel.canChooseDirectories = false
        return panel.runModal() == .OK ? panel.urls : []
    }
}

enum FileDrop {
    static func pdfURLs(from providers: [NSItemProvider], completion: @escaping ([URL]) -> Void) -> Bool {
        let group = DispatchGroup()
        let lock = NSLock()
        var found: [URL] = []
        var accepted = false

        for provider in providers where provider.canLoadObject(ofClass: URL.self) {
            accepted = true
            group.enter()
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                defer { group.leave() }
                guard let url else { return }
                let pdfs = expand(url)
                lock.lock(); found.append(contentsOf: pdfs); lock.unlock()
            }
        }
        group.notify(queue: .main) { if !found.isEmpty { completion(found) } }
        return accepted
    }

    private static func expand(_ url: URL) -> [URL] {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { return [] }
        if !isDir.boolValue { return url.pathExtension.lowercased() == "pdf" ? [url] : [] }
        let walker = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil,
                                                    options: [.skipsHiddenFiles, .skipsPackageDescendants])
        var result: [URL] = []
        while let next = walker?.nextObject() as? URL {
            if next.pathExtension.lowercased() == "pdf" { result.append(next) }
        }
        return result.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }
}

final class ThumbnailCache {
    static let shared = ThumbnailCache()
    private let cache = NSCache<NSString, NSImage>()

    func image(for url: URL, size: CGSize) async -> NSImage? {
        let key = "\(url.path)|\(Int(size.width))" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let image = await Task.detached(priority: .utility) { () -> NSImage? in
            guard let page = PDFDocument(url: url)?.page(at: 0) else { return nil }
            return page.thumbnail(of: size, for: .cropBox)
        }.value
        if let image { cache.setObject(image, forKey: key) }
        return image
    }
}
