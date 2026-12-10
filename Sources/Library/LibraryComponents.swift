import SwiftUI
import UniformTypeIdentifiers

struct LibraryMenuItems: View {
    let url: URL
    @ObservedObject private var library = LibraryStore.shared

    init(url: URL) {
        self.url = url
    }

    var body: some View {
        Button("Open") { PDFOpener.open(url) }
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        Divider()
        Button(library.isFavorite(url) ? "Remove from Favorites" : "Add to Favorites") {
            library.toggleFavorite(url)
        }
        Menu("Add to Collection") {
            ForEach(library.collections) { collection in
                Button(collection.name) { library.add([url], to: collection.id) }
                    .disabled(library.contains(url, in: collection.id))
            }
            if !library.collections.isEmpty { Divider() }
            Button("New Collection…") {
                if let name = CollectionNamePrompt.ask(title: "New Collection", confirm: "Create") {
                    library.createCollection(named: name, with: [url])
                }
            }
        }
    }
}

struct FavoriteToggle: View {
    let url: URL
    let prominent: Bool
    @ObservedObject private var library = LibraryStore.shared

    init(url: URL, prominent: Bool = false) {
        self.url = url
        self.prominent = prominent
    }

    var body: some View {
        let isFavorite = library.isFavorite(url)
        Button { library.toggleFavorite(url) } label: {
            Image(systemName: isFavorite ? "star.fill" : "star")
                .font(.system(size: prominent ? 12 : 11, weight: .semibold))
                .foregroundStyle(isFavorite ? Color.yellow : Color.secondary)
                .frame(width: 24, height: 24)
                .background(prominent ? AnyShapeStyle(.regularMaterial) : AnyShapeStyle(Color.clear), in: Circle())
        }
        .buttonStyle(.plain)
        .help(isFavorite ? "Remove from Favorites" : "Add to Favorites")
    }
}

struct PDFThumbnail: View {
    let image: NSImage?
    let url: URL?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else if let url {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: "doc.questionmark")
                    .font(.system(size: 28))
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08))
        )
    }
}

struct SidebarRow: View {
    let title: String
    let systemImage: String
    let tint: Color
    let count: Int?
    let isSelected: Bool
    let action: () -> Void
    let onDropURLs: (([URL]) -> Void)?

    @State private var isHovering = false
    @State private var isDropTargeted = false

    init(
        title: String,
        systemImage: String,
        tint: Color,
        count: Int?,
        isSelected: Bool,
        action: @escaping () -> Void,
        onDropURLs: (([URL]) -> Void)? = nil
    ) {
        self.title = title
        self.systemImage = systemImage
        self.tint = tint
        self.count = count
        self.isSelected = isSelected
        self.action = action
        self.onDropURLs = onDropURLs
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                    .foregroundStyle(isSelected ? Color.white : tint)
                    .frame(width: 18)
                Text(title)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                if let count, count > 0 {
                    Text("\(count)")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(isSelected ? Color.white.opacity(0.85) : Color.secondary)
                }
            }
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(background)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            guard let onDropURLs else { return false }
            return FileDrop.pdfURLs(from: providers, completion: onDropURLs)
        }
    }

    private var background: Color {
        if isSelected { return .accentColor }
        if isDropTargeted && onDropURLs != nil { return Color.accentColor.opacity(0.22) }
        return isHovering ? Color.primary.opacity(0.06) : .clear
    }
}

struct EmptyState: View {
    let systemImage: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 30))
                .foregroundStyle(.tertiary)
            Text(title)
                .font(.headline)
                .foregroundStyle(.secondary)
            Text(message)
                .font(.callout)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 280)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct WindowAccessor: NSViewRepresentable {
    let onWindow: (NSWindow?) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { onWindow(view.window) }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { onWindow(nsView.window) }
    }
}

enum CollectionNamePrompt {
    static func ask(title: String, confirm: String, initial: String = "") -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = "Files stay in their original locations."
        alert.addButton(withTitle: confirm)
        alert.addButton(withTitle: "Cancel")

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = "Collection name"
        field.stringValue = initial
        alert.accessoryView = field
        alert.window.initialFirstResponder = field

        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }
}

extension URL {
    var abbreviatedPath: String {
        (path as NSString).abbreviatingWithTildeInPath
    }
}

struct ReadingProgressBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.14))
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: max(3, geometry.size.width * min(max(fraction, 0), 1)))
            }
        }
        .frame(height: 3)
        .accessibilityElement()
        .accessibilityLabel("Reading progress")
        .accessibilityValue("\(Int((fraction * 100).rounded())) percent")
    }
}

struct ContinueReadingSection: View {
    let items: [ReadingProgress]

    private let columns = [GridItem(.adaptive(minimum: 180, maximum: 240), spacing: 12)]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Continue Reading")
                .font(.headline)
            LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                ForEach(items, id: \.url) { ContinueReadingCard(item: $0) }
            }
        }
        .frame(maxWidth: 640, alignment: .leading)
    }
}

struct ContinueReadingCard: View {
    let item: ReadingProgress

    @State private var thumbnail: NSImage?
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 10) {
            PDFThumbnail(image: thumbnail, url: item.url)
                .frame(width: 40, height: 52)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.url.deletingPathExtension().lastPathComponent)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(item.label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ReadingProgressBar(fraction: item.fraction)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(isHovering ? 0.08 : 0.04))
        )
        .contentShape(Rectangle())
        .onTapGesture { PDFOpener.open(item.url) }
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovering)
        .help(item.url.path)
        .contextMenu { LibraryMenuItems(url: item.url) }
        .task(id: item.url) {
            thumbnail = await ThumbnailCache.shared.image(for: item.url, size: CGSize(width: 80, height: 104))
        }
    }
}
