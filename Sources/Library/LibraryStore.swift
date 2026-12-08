import AppKit
import Combine

struct PDFRef: Codable, Identifiable, Hashable {
    var id: UUID
    var bookmark: Data?
    var path: String
    var added: Date

    init(url: URL, id: UUID = UUID(), added: Date = Date()) {
        self.id = id
        self.added = added
        self.path = url.standardizedFileURL.path
        self.bookmark = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    var name: String {
        URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
    }
}

struct PDFCollection: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var items: [PDFRef] = []
}

private struct LibraryFile: Codable {
    var favorites: [PDFRef]
    var collections: [PDFCollection]
}

final class LibraryStore: ObservableObject {
    static let shared = LibraryStore()

    @Published private(set) var favorites: [PDFRef] = []
    @Published private(set) var collections: [PDFCollection] = []

    private let fileURL: URL

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = support.appendingPathComponent("Night Reader", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("Library.json")
        load()
    }

    func url(for ref: PDFRef) -> URL? {
        if let data = ref.bookmark {
            var stale = false
            if let url = try? URL(resolvingBookmarkData: data, options: [.withoutUI, .withoutMounting],
                                  relativeTo: nil, bookmarkDataIsStale: &stale),
               FileManager.default.fileExists(atPath: url.path) {
                if stale || url.standardizedFileURL.path != ref.path {
                    DispatchQueue.main.async { self.relocate(ref, to: url) }
                }
                return url
            }
        }
        let fallback = URL(fileURLWithPath: ref.path)
        return FileManager.default.fileExists(atPath: fallback.path) ? fallback : nil
    }

    func relocate(_ ref: PDFRef, to url: URL) {
        updateRefs(id: ref.id) { $0 = PDFRef(url: url, id: $0.id, added: $0.added) }
    }

    private func isSameFile(_ ref: PDFRef, _ url: URL) -> Bool {
        let target = url.standardizedFileURL.path
        return ref.path == target || self.url(for: ref)?.standardizedFileURL.path == target
    }

    func isFavorite(_ url: URL) -> Bool {
        favorites.contains { isSameFile($0, url) }
    }

    func toggleFavorite(_ url: URL) {
        if let ref = favorites.first(where: { isSameFile($0, url) }) {
            removeFavorite(ref)
        } else {
            addFavorites([url])
        }
    }

    func addFavorites(_ urls: [URL]) {
        for url in urls where !isFavorite(url) { favorites.append(PDFRef(url: url)) }
        save()
    }

    func removeFavorite(_ ref: PDFRef) {
        favorites.removeAll { $0.id == ref.id }
        save()
    }

    func collection(_ id: UUID) -> PDFCollection? {
        collections.first { $0.id == id }
    }

    @discardableResult
    func createCollection(named name: String, with urls: [URL] = []) -> UUID {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let collection = PDFCollection(name: trimmed.isEmpty ? uniqueName("New Collection") : trimmed)
        collections.append(collection)
        add(urls, to: collection.id)
        save()
        return collection.id
    }

    func renameCollection(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let i = collections.firstIndex(where: { $0.id == id }) else { return }
        collections[i].name = trimmed
        save()
    }

    func deleteCollection(_ id: UUID) {
        collections.removeAll { $0.id == id }
        save()
    }

    func contains(_ url: URL, in id: UUID) -> Bool {
        collection(id)?.items.contains { isSameFile($0, url) } ?? false
    }

    func add(_ urls: [URL], to id: UUID) {
        guard let i = collections.firstIndex(where: { $0.id == id }) else { return }
        for url in urls where !collections[i].items.contains(where: { isSameFile($0, url) }) {
            collections[i].items.append(PDFRef(url: url))
        }
        save()
    }

    func remove(_ ref: PDFRef, from id: UUID) {
        guard let i = collections.firstIndex(where: { $0.id == id }) else { return }
        collections[i].items.removeAll { $0.id == ref.id }
        save()
    }

    private func uniqueName(_ base: String) -> String {
        let names = Set(collections.map(\.name))
        if !names.contains(base) { return base }
        var n = 2
        while names.contains("\(base) \(n)") { n += 1 }
        return "\(base) \(n)"
    }

    private func updateRefs(id: UUID, _ change: (inout PDFRef) -> Void) {
        for i in favorites.indices where favorites[i].id == id { change(&favorites[i]) }
        for c in collections.indices {
            for i in collections[c].items.indices where collections[c].items[i].id == id {
                change(&collections[c].items[i])
            }
        }
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let library = try? JSONDecoder().decode(LibraryFile.self, from: data) else { return }
        favorites = library.favorites
        collections = library.collections
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(LibraryFile(favorites: favorites, collections: collections)) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
