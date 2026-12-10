import SwiftUI
import UniformTypeIdentifiers

struct ShelfView: View {
    let title: String
    let systemImage: String
    let tint: Color
    let refs: [PDFRef]
    let emptyMessage: String
    let removeLabel: String
    let onAdd: () -> Void
    let onDropURLs: ([URL]) -> Void
    let onRemove: (PDFRef) -> Void
    let onRename: (() -> Void)?
    let onDelete: (() -> Void)?

    @State private var isDropTargeted = false

    private let columns = [GridItem(.adaptive(minimum: 136, maximum: 168), spacing: 20)]

    init(
        title: String,
        systemImage: String,
        tint: Color,
        refs: [PDFRef],
        emptyMessage: String,
        removeLabel: String,
        onAdd: @escaping () -> Void,
        onDropURLs: @escaping ([URL]) -> Void,
        onRemove: @escaping (PDFRef) -> Void,
        onRename: (() -> Void)? = nil,
        onDelete: (() -> Void)? = nil
    ) {
        self.title = title
        self.systemImage = systemImage
        self.tint = tint
        self.refs = refs
        self.emptyMessage = emptyMessage
        self.removeLabel = removeLabel
        self.onAdd = onAdd
        self.onDropURLs = onDropURLs
        self.onRemove = onRemove
        self.onRename = onRename
        self.onDelete = onDelete
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .font(.system(size: 22))
                    .foregroundStyle(tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.title2.weight(.bold))
                        .lineLimit(1)
                    Text(refs.count == 1 ? "1 PDF" : "\(refs.count) PDFs")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if onRename != nil || onDelete != nil {
                    Menu {
                        Button("Rename…") { onRename?() }
                        Button("Delete Collection…", role: .destructive) { onDelete?() }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                }
                Button(action: onAdd) {
                    Label("Add PDFs", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 28)
            .padding(.top, 38)
            .padding(.bottom, 16)

            Divider()

            if refs.isEmpty {
                EmptyState(systemImage: "tray.and.arrow.down",
                           title: "Drop PDFs or Folders Here",
                           message: emptyMessage)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 24) {
                        ForEach(refs) { ref in
                            PDFCard(ref: ref, removeLabel: removeLabel) { onRemove(ref) }
                        }
                    }
                    .padding(28)
                }
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color.accentColor, lineWidth: 2)
                .padding(6)
                .opacity(isDropTargeted ? 1 : 0)
        )
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            FileDrop.pdfURLs(from: providers, completion: onDropURLs)
        }
    }
}

struct PDFCard: View {
    let ref: PDFRef
    let removeLabel: String
    let onRemove: () -> Void

    @ObservedObject private var library = LibraryStore.shared
    @ObservedObject private var readingStates = ReadingStateStore.shared
    @State private var thumbnail: NSImage?
    @State private var isHovering = false

    var body: some View {
        let url = library.url(for: ref)
        let progress = url.flatMap { readingStates.progress(for: $0) }

        VStack(spacing: 8) {
            ZStack(alignment: .topTrailing) {
                PDFThumbnail(image: thumbnail, url: url)
                    .frame(width: 124, height: 160)
                    .shadow(color: .black.opacity(isHovering ? 0.3 : 0.16), radius: isHovering ? 9 : 4, y: 2)
                    .opacity(url == nil ? 0.4 : 1)
                    .overlay(alignment: .bottom) {
                        if let progress {
                            ReadingProgressBar(fraction: progress.fraction)
                                .padding(.horizontal, 8)
                                .padding(.bottom, 7)
                                .help(progress.label)
                        }
                    }

                if let url, isHovering || library.isFavorite(url) {
                    FavoriteToggle(url: url, prominent: true)
                        .padding(6)
                }
            }
            .scaleEffect(isHovering ? 1.03 : 1)

            Text(ref.name)
                .font(.system(size: 12, weight: .medium))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .frame(width: 136)

            if url == nil {
                Label("Missing", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovering)
        .onTapGesture {
            if let url { PDFOpener.open(url) } else { locate() }
        }
        .onDrag {
            url.map { NSItemProvider(object: $0 as NSURL) } ?? NSItemProvider()
        }
        .help(url?.path ?? "The original file can’t be found. Click to locate it.")
        .contextMenu {
            if let url {
                LibraryMenuItems(url: url)
            } else {
                Button("Locate…", action: locate)
            }
            Divider()
            Button(removeLabel, action: onRemove)
        }
        .task(id: url) {
            guard let url else { return }
            thumbnail = await ThumbnailCache.shared.image(for: url, size: CGSize(width: 248, height: 320))
        }
    }

    private func locate() {
        if let found = PDFOpener.pickPDFs(title: "Locate “\(ref.name)”", prompt: "Choose", multiple: false).first {
            library.relocate(ref, to: found)
        }
    }
}
