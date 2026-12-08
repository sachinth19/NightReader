import SwiftUI
import PDFKit

struct OutlineListView: View {
    @ObservedObject var controller: PDFController

    var body: some View {
        if controller.outline.isEmpty {
            EmptyState(
                systemImage: "list.bullet.indent",
                title: "No Table of Contents",
                message: "This PDF doesn’t include chapters or sections."
            )
        } else {
            List(controller.outline, children: \.children) { node in
                HStack(spacing: 8) {
                    Text(node.title)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    if let index = node.pageIndex {
                        Text("\(index + 1)")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { controller.go(to: node) }
            }
            .listStyle(.sidebar)
            .clearListBackgroundIfNeeded()
        }
    }
}

struct BookmarkListView: View {
    @ObservedObject var controller: PDFController

    var body: some View {
        VStack(spacing: 0) {
            Button {
                controller.toggleBookmark()
            } label: {
                Label(controller.isCurrentPageBookmarked ? "Remove Bookmark" : "Bookmark This Page",
                      systemImage: controller.isCurrentPageBookmarked ? "bookmark.slash" : "bookmark")
                    .frame(maxWidth: .infinity)
            }
            .controlSize(.small)
            .padding(.horizontal, 10)
            .padding(.bottom, 6)

            if controller.bookmarks.isEmpty {
                EmptyState(
                    systemImage: "bookmark",
                    title: "No Bookmarks",
                    message: "Press ⌘D to bookmark the page you’re reading."
                )
            } else {
                List(controller.bookmarks, id: \.self) { index in
                    VStack(alignment: .leading, spacing: 3) {
                        Label("Page \(controller.pageLabel(for: index))", systemImage: "bookmark.fill")
                            .font(.callout.weight(.medium))
                        Text(controller.previewText(forPage: index))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
                    .onTapGesture { controller.go(toPage: index) }
                    .contextMenu {
                        Button("Remove Bookmark", role: .destructive) { controller.toggleBookmark(at: index) }
                    }
                }
                .listStyle(.sidebar)
                .clearListBackgroundIfNeeded()
            }
        }
    }
}

private struct ResultPage: Identifiable {
    let index: Int
    let results: [SearchResult]

    var id: Int { index }
}

struct SearchResultsView: View {
    @ObservedObject var controller: PDFController

    private var pages: [ResultPage] {
        Dictionary(grouping: controller.searchResults, by: \.pageIndex)
            .sorted { $0.key < $1.key }
            .map { ResultPage(index: $0.key, results: $0.value) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Toggle("Match Case", isOn: $controller.caseSensitive)
                Toggle("Include Notes", isOn: $controller.includeNotes)
                if let status = controller.searchStatus {
                    HStack(spacing: 6) {
                        if controller.isSearching {
                            ProgressView().controlSize(.mini)
                        }
                        Text(status)
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .toggleStyle(.checkbox)
            .font(.callout)
            .padding(.horizontal, 12)
            .padding(.bottom, 8)

            Divider()

            if controller.searchResults.isEmpty {
                EmptyState(
                    systemImage: "magnifyingglass",
                    title: controller.searchStatus == nil ? "Search This Document" : "No Results",
                    message: "Type in the search field above and press Return."
                )
            } else {
                List {
                    ForEach(pages) { page in
                        Section("Page \(controller.pageLabel(for: page.index))") {
                            ForEach(page.results) { result in
                                SearchResultRow(result: result)
                                    .contentShape(Rectangle())
                                    .onTapGesture { controller.show(result) }
                            }
                        }
                    }
                }
                .listStyle(.sidebar)
                .clearListBackgroundIfNeeded()
            }
        }
    }
}

private struct SearchResultRow: View {
    let result: SearchResult

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if result.isNote {
                Image(systemName: "note.text")
                    .foregroundStyle(.secondary)
            }
            Text("\(Text(result.before))\(Text(result.match).bold().foregroundStyle(.primary))\(Text(result.after))")
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(3)
        }
        .padding(.vertical, 2)
    }
}

private struct ClearListBackground: ViewModifier {
    @AppStorage(AppTheme.defaultsKey) private var theme: AppTheme = .dark

    func body(content: Content) -> some View {
        content.scrollContentBackground(theme.usesBlackBackground ? .hidden : .automatic)
    }
}

extension View {
    func clearListBackgroundIfNeeded() -> some View {
        modifier(ClearListBackground())
    }
}
