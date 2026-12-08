import SwiftUI
import PDFKit

private struct PageMarkups: Identifiable {
    let index: Int
    let items: [MarkupItem]

    var id: Int { index }
}

struct MarkupListView: View {
    @ObservedObject var controller: PDFController
    @AppStorage(AppTheme.defaultsKey) private var theme: AppTheme = .dark

    private var pages: [PageMarkups] {
        Dictionary(grouping: controller.markups, by: \.pageIndex)
            .sorted { $0.key < $1.key }
            .map { PageMarkups(index: $0.key, items: $0.value) }
    }

    var body: some View {
        Group {
            if controller.markups.isEmpty {
                EmptyState(
                    systemImage: "highlighter",
                    title: "No Highlights",
                    message: "Select text, then press ⌃⌘H to highlight it."
                )
            } else {
                List {
                    ForEach(pages) { page in
                        Section("Page \(page.index + 1)") {
                            ForEach(page.items) { item in
                                MarkupRow(item: item)
                                    .contentShape(Rectangle())
                                    .onTapGesture { controller.reveal(item) }
                                    .contextMenu { MarkupMenuItems(annotation: item.annotation, controller: controller) }
                            }
                        }
                    }
                }
                .listStyle(.sidebar)
                .scrollContentBackground(theme.usesBlackBackground ? .hidden : .automatic)
            }
        }
        .onAppear { controller.loadMarkupsIfNeeded() }
    }
}

private struct MarkupRow: View {
    let item: MarkupItem

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(Color(nsColor: item.color))
                .frame(width: 3)

            VStack(alignment: .leading, spacing: 4) {
                Text(item.text.isEmpty ? item.style.title : item.text)
                    .font(.callout)
                    .lineLimit(3)
                    .strikethrough(item.style == .strikethrough)
                    .underline(item.style == .underline)

                if let note = item.note {
                    Label(note, systemImage: "note.text")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        }
        .padding(.vertical, 3)
    }
}

struct MarkupMenuItems: View {
    let annotation: PDFAnnotation
    let controller: PDFController

    var body: some View {
        Menu("Color") {
            ForEach(MarkupColor.allCases) { color in
                Button(color.title) { controller.setColor(color, for: annotation) }
            }
        }
        Button((annotation.contents ?? "").isEmpty ? "Add Note…" : "Edit Note…") {
            controller.editNote(for: annotation)
        }
        Divider()
        Button("Delete", role: .destructive) {
            controller.delete(annotation)
        }
    }
}
