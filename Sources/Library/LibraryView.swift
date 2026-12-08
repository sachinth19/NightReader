import SwiftUI

enum LibraryWindow {
    static let id = "library"
    static var openAction: OpenWindowAction?
    static weak var window: NSWindow?

    static func show() {
        NSApp.activate(ignoringOtherApps: true)
        if let window {
            window.makeKeyAndOrderFront(nil)
        } else {
            openAction?.callAsFunction(id: id)
        }
    }
}

enum LibrarySelection: Hashable {
    case home
    case favorites
    case collection(UUID)
}

struct LibraryView: View {
    @Environment(\.openWindow) private var openWindow
    @ObservedObject private var library = LibraryStore.shared

    @State private var selection: LibrarySelection = .home
    @State private var recents: [URL] = []

    @State private var isCreatingCollection = false
    @State private var newCollectionName = ""
    @State private var renamingCollection: PDFCollection?
    @State private var renameText = ""
    @State private var deletingCollection: PDFCollection?

    var body: some View {
        HStack(spacing: 0) {
            RecentDocumentsView(recents: recents, onClear: clearRecents)
                .frame(width: 280)
            Divider()
            detail
                .frame(minWidth: 460, maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            libraryPane
                .frame(width: 250)
        }
        .frame(minWidth: 1000, minHeight: 600)
        .surface(.content)
        .ignoresSafeArea()
        .background(WindowAccessor { window in
            LibraryWindow.window = window
            window?.tabbingMode = .disallowed
        })
        .onAppear {
            LibraryWindow.openAction = openWindow
            reloadRecents()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            reloadRecents()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { note in
            if (note.object as? NSWindow) === LibraryWindow.window { reloadRecents() }
        }
        .alert("New Collection", isPresented: $isCreatingCollection) {
            TextField("Name", text: $newCollectionName)
            Button("Create") {
                selection = .collection(library.createCollection(named: newCollectionName))
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Group PDFs from anywhere on your Mac. Files stay in their original locations.")
        }
        .alert("Rename Collection", isPresented: isPresent($renamingCollection)) {
            TextField("Name", text: $renameText)
            Button("Rename") {
                if let collection = renamingCollection { library.renameCollection(collection.id, to: renameText) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
            "Delete “\(deletingCollection?.name ?? "")”?",
            isPresented: isPresent($deletingCollection),
            titleVisibility: .visible
        ) {
            Button("Delete Collection", role: .destructive) {
                if let collection = deletingCollection {
                    if selection == .collection(collection.id) { selection = .home }
                    library.deleteCollection(collection.id)
                }
            }
        } message: {
            Text("Only the collection is removed. Your PDF files are not deleted.")
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch selection {
        case .home:
            LibraryHomeView()
        case .favorites:
            ShelfView(
                title: "Favorites",
                systemImage: "star.fill",
                tint: .yellow,
                refs: library.favorites,
                emptyMessage: "Star a PDF to keep it here.",
                removeLabel: "Remove from Favorites",
                onAdd: { library.addFavorites(PDFOpener.pickPDFs(title: "Add to Favorites", prompt: "Add")) },
                onDropURLs: { library.addFavorites($0) },
                onRemove: { library.removeFavorite($0) }
            )
        case .collection(let id):
            if let collection = library.collection(id) {
                ShelfView(
                    title: collection.name,
                    systemImage: "folder.fill",
                    tint: .accentColor,
                    refs: collection.items,
                    emptyMessage: "Add PDFs from anywhere on your Mac. They open from their original location.",
                    removeLabel: "Remove from “\(collection.name)”",
                    onAdd: { library.add(PDFOpener.pickPDFs(title: "Add to \(collection.name)", prompt: "Add"), to: id) },
                    onDropURLs: { library.add($0, to: id) },
                    onRemove: { library.remove($0, from: id) },
                    onRename: { beginRename(collection) },
                    onDelete: { deletingCollection = collection }
                )
            } else {
                LibraryHomeView()
            }
        }
    }

    private var libraryPane: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Library")
                .font(.headline)
                .padding(.horizontal, 12)
                .padding(.top, 38)
                .padding(.bottom, 8)

            SidebarRow(title: "Home", systemImage: "house.fill", tint: .secondary,
                       count: nil, isSelected: selection == .home) { selection = .home }

            SidebarRow(title: "Favorites", systemImage: "star.fill", tint: .yellow,
                       count: library.favorites.count, isSelected: selection == .favorites,
                       action: { selection = .favorites },
                       onDropURLs: { library.addFavorites($0) })

            HStack {
                Text("Collections")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                Spacer()
                Button(action: beginCreate) {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.borderless)
                .help("New Collection")
            }
            .padding(.horizontal, 12)
            .padding(.top, 18)
            .padding(.bottom, 4)

            ScrollView {
                VStack(spacing: 2) {
                    ForEach(library.collections) { collection in
                        SidebarRow(title: collection.name, systemImage: "folder.fill", tint: .accentColor,
                                   count: collection.items.count,
                                   isSelected: selection == .collection(collection.id),
                                   action: { selection = .collection(collection.id) },
                                   onDropURLs: { library.add($0, to: collection.id) })
                            .contextMenu {
                                Button("Rename…") { beginRename(collection) }
                                Button("Delete…", role: .destructive) { deletingCollection = collection }
                            }
                    }
                }
            }

            if library.collections.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Organize PDFs into collections such as “Exam” or “Research”. Files stay where they are in Finder.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("New Collection", action: beginCreate)
                        .controlSize(.small)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 16)
            }
        }
        .padding(.horizontal, 8)
        .frame(maxHeight: .infinity, alignment: .top)
        .surface(.sidebar)
    }

    private func beginCreate() {
        newCollectionName = ""
        isCreatingCollection = true
    }

    private func beginRename(_ collection: PDFCollection) {
        renameText = collection.name
        renamingCollection = collection
    }

    private func reloadRecents() {
        recents = NSDocumentController.shared.recentDocumentURLs
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    private func clearRecents() {
        NSDocumentController.shared.clearRecentDocuments(nil)
        reloadRecents()
    }

    private func isPresent<T>(_ value: Binding<T?>) -> Binding<Bool> {
        Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
    }
}
