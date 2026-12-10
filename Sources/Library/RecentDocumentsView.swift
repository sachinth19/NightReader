import SwiftUI
import UniformTypeIdentifiers

struct RecentDocumentsView: View {
    let recents: [URL]
    let onClear: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Recent")
                    .font(.headline)
                Spacer()
                if !recents.isEmpty {
                    Button("Clear", action: onClear)
                        .buttonStyle(.link)
                        .font(.callout)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 38)
            .padding(.bottom, 10)

            if recents.isEmpty {
                EmptyState(systemImage: "clock.arrow.circlepath",
                           title: "No Recent Documents",
                           message: "PDFs you open will appear here.")
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(recents, id: \.self) { RecentDocumentRow(url: $0) }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 12)
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .surface(.sidebar)
    }
}

struct RecentDocumentRow: View {
    let url: URL

    @ObservedObject private var library = LibraryStore.shared
    @ObservedObject private var readingStates = ReadingStateStore.shared
    @State private var thumbnail: NSImage?
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 12) {
            PDFThumbnail(image: thumbnail, url: url)
                .frame(width: 34, height: 44)

            VStack(alignment: .leading, spacing: 2) {
                Text(url.deletingPathExtension().lastPathComponent)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(url.deletingLastPathComponent().abbreviatedPath)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.head)
                if let progress = readingStates.progress(for: url) {
                    HStack(spacing: 6) {
                        ReadingProgressBar(fraction: progress.fraction)
                            .frame(width: 56)
                        Text(progress.percentLabel)
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 2)
                    .help(progress.label)
                }
            }
            Spacer(minLength: 0)

            if isHovering || library.isFavorite(url) {
                FavoriteToggle(url: url)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isHovering ? Color.primary.opacity(0.07) : .clear)
        )
        .contentShape(Rectangle())
        .onTapGesture { PDFOpener.open(url) }
        .onHover { isHovering = $0 }
        .onDrag { NSItemProvider(object: url as NSURL) }
        .help(url.path)
        .contextMenu { LibraryMenuItems(url: url) }
        .task(id: url) {
            thumbnail = await ThumbnailCache.shared.image(for: url, size: CGSize(width: 68, height: 88))
        }
    }
}
