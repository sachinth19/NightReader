import SwiftUI
import PDFKit

enum SidebarMode: String, CaseIterable, Identifiable {
    case pages = "Pages"
    case contents = "Contents"
    case bookmarks = "Bookmarks"
    case highlights = "Highlights"
    case search = "Search"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .pages: return "square.grid.2x2"
        case .contents: return "list.bullet.indent"
        case .bookmarks: return "bookmark"
        case .highlights: return "highlighter"
        case .search: return "magnifyingglass"
        }
    }
}

struct ReaderView: View {
    let document: ReaderDocument
    @ObservedObject private var controller: PDFController
    @ObservedObject private var library = LibraryStore.shared
    @ObservedObject private var system = SystemAppearance.shared

    @AppStorage(Prefs.mode) private var mode: ReadingMode = .auto
    @AppStorage(MarkupColor.defaultsKey) private var markupColor: MarkupColor = .yellow
    @AppStorage(AppTheme.defaultsKey) private var theme: AppTheme = .dark

    @State private var searchText = ""
    @State private var pageInput = 1
    @State private var password = ""
    @State private var passwordFailed = false
    @State private var sidebarMode: SidebarMode = .pages
    @AppStorage("showSidebar") private var showSidebar = true
    @AppStorage("readingRuler") private var showsRuler = false
    @AppStorage(Prefs.brightness) private var brightness = 0.0
    @AppStorage(Prefs.contrast) private var contrast = 1.0
    @State private var showsAdjustments = false

    init(document: ReaderDocument, controller: PDFController) {
        self.document = document
        _controller = ObservedObject(wrappedValue: controller)
    }

    private var fileURL: URL? { document.fileURL }

    private var sidebarVisibility: Binding<NavigationSplitViewVisibility> {
        Binding(
            get: { showSidebar && !controller.isFocusMode ? .all : .detailOnly },
            set: { visibility in
                if !controller.isFocusMode { showSidebar = visibility != .detailOnly }
            }
        )
    }

    private var appearance: ReadingAppearance {
        ReadingAppearance.resolve(mode: mode, systemDark: system.prefersDarkPages,
                                  blackBackground: theme.usesBlackBackground,
                                  adjustments: PageAdjustments(brightness: brightness, contrast: contrast))
    }

    var body: some View {
        Group {
            if controller.document == nil {
                message(icon: "exclamationmark.triangle", text: "This file couldn't be opened as a PDF.")
            } else if controller.isLocked {
                lockedView
            } else {
                readerView
            }
        }
        .frame(minWidth: 720, minHeight: 500)
    }

    private var readerView: some View {
        NavigationSplitView(columnVisibility: sidebarVisibility) {
            VStack(spacing: 0) {
                Picker("Sidebar", selection: $sidebarMode) {
                    ForEach(SidebarMode.allCases) { mode in
                        Image(systemName: mode.systemImage)
                            .help(mode.rawValue)
                            .tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal, 10)
                .padding(.top, 8)

                Text(sidebarMode.rawValue)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.top, 6)
                    .padding(.bottom, 4)

                switch sidebarMode {
                case .pages:
                    ThumbnailSidebar(controller: controller, appearance: appearance)
                case .contents:
                    OutlineListView(controller: controller)
                case .bookmarks:
                    BookmarkListView(controller: controller)
                case .highlights:
                    MarkupListView(controller: controller)
                case .search:
                    SearchResultsView(controller: controller)
                }
            }
            .surface(.content)
            .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 360)
        } detail: {
            PDFKitView(controller: controller, appearance: appearance, showsRuler: showsRuler)
        }
        .toolbar(removing: .sidebarToggle)
        .toolbar { toolbarContent }
        .toolbarBackground(theme.usesBlackBackground ? .visible : .automatic, for: .windowToolbar)
        .toolbarBackground(theme.usesBlackBackground ? AnyShapeStyle(Color.black) : AnyShapeStyle(.bar), for: .windowToolbar)
        .searchable(text: $searchText, placement: .toolbar, prompt: "Find in document")
        .onSubmit(of: .search) {
            sidebarMode = .search
            showSidebar = true
            controller.search(searchText)
        }
        .onChange(of: searchText) { _, newValue in
            if newValue.isEmpty { controller.clearSearch() }
        }
        .onReceive(controller.$currentPage) { pageInput = $0 + 1 }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button { showSidebar.toggle() } label: { Image(systemName: "sidebar.left") }
                .help(showSidebar ? "Hide Sidebar (⌥⌘S)" : "Show Sidebar (⌥⌘S)")

            Button { controller.previousPage() } label: { Image(systemName: "chevron.up") }
                .help("Previous Page (⌥⌘↑)")
                .disabled(controller.currentPage == 0)

            HStack(spacing: 4) {
                TextField("Page", value: $pageInput, format: .number)
                    .frame(width: 46)
                    .multilineTextAlignment(.center)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { controller.go(toPage: pageInput - 1) }
                Text("/ \(controller.pageCount)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            Button { controller.nextPage() } label: { Image(systemName: "chevron.down") }
                .help("Next Page (⌥⌘↓)")
                .disabled(controller.currentPage >= controller.pageCount - 1)

            Button { controller.toggleBookmark() } label: {
                Image(systemName: controller.isCurrentPageBookmarked ? "bookmark.fill" : "bookmark")
            }
            .help(controller.isCurrentPageBookmarked ? "Remove Bookmark (⌘D)" : "Bookmark This Page (⌘D)")
        }

        ToolbarItemGroup {
            Menu {
                Picker("Color", selection: $markupColor) {
                    ForEach(MarkupColor.allCases) { color in
                        Label {
                            Text(color.title)
                        } icon: {
                            Image(nsImage: .swatch(color.base))
                        }
                        .tag(color)
                    }
                }
                .pickerStyle(.inline)

                Divider()

                ForEach(MarkupStyle.allCases) { style in
                    Button {
                        controller.applyMarkup(style, color: markupColor)
                    } label: {
                        Label(style.title, systemImage: style.systemImage)
                    }
                    .disabled(!controller.hasTextSelection)
                }
            } label: {
                Label("Highlight", systemImage: "highlighter")
            } primaryAction: {
                controller.applyMarkup(.highlight, color: markupColor)
            }
            .disabled(!controller.canAnnotate)
            .help("Highlight Selection (⌃⌘H)")

            Menu {
                Button { controller.addTextBox() } label: { Label("Text", systemImage: "textbox") }
                Divider()
                ForEach(ShapeKind.allCases) { kind in
                    Button { controller.addShape(kind) } label: { Label(kind.title, systemImage: kind.systemImage) }
                }
                Divider()
                Button { controller.addSignature(useSaved: false) } label: { Label("Signature…", systemImage: "signature") }
                if SignatureStore.hasSaved {
                    Button { controller.addSignature(useSaved: true) } label: { Label("Saved Signature", systemImage: "signature") }
                }
                Divider()
                Button { controller.replaceSelectedText() } label: {
                    Label("Replace Selected Text…", systemImage: "character.cursor.ibeam")
                }
                .disabled(!controller.hasTextSelection)
            } label: {
                Label("Insert", systemImage: "square.and.pencil")
            }
            .disabled(!controller.canAnnotate)
            .help("Add text, shapes or a signature")

            if let fileURL {
                let isFavorite = library.isFavorite(fileURL)
                Button { library.toggleFavorite(fileURL) } label: {
                    Image(systemName: isFavorite ? "star.fill" : "star")
                        .foregroundStyle(isFavorite ? Color.yellow : Color.primary)
                }
                .help(isFavorite ? "Remove from Favorites" : "Add to Favorites")

                Menu {
                    ForEach(library.collections) { collection in
                        Button(collection.name) { library.add([fileURL], to: collection.id) }
                            .disabled(library.contains(fileURL, in: collection.id))
                    }
                    if !library.collections.isEmpty { Divider() }
                    Button("New Collection…") {
                        if let name = CollectionNamePrompt.ask(title: "New Collection", confirm: "Create") {
                            library.createCollection(named: name, with: [fileURL])
                        }
                    }
                    Divider()
                    Button("Show Library") { LibraryWindow.show() }
                } label: {
                    Image(systemName: "folder.badge.plus")
                }
                .help("Add to Collection")
            }
        }

        ToolbarItemGroup {
            if let left = controller.readingTimeLeft {
                Text(left)
                    .font(.callout)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .help(controller.readingTimeDetail ?? left)
            }

            Button { controller.toggleReadAloud() } label: {
                Image(systemName: controller.isReadingAloud ? "stop.circle.fill" : "speaker.wave.2")
            }
            .help(controller.isReadingAloud ? "Stop Reading Aloud" : "Read Aloud (⌃⌘P)")

            Button { showsAdjustments.toggle() } label: { Image(systemName: "sun.max") }
                .help("Brightness and Contrast")
                .popover(isPresented: $showsAdjustments, arrowEdge: .bottom) {
                    PageAdjustmentsView()
                }

            if controller.isPasswordProtected {
                Image(systemName: "lock.fill")
                    .foregroundStyle(.secondary)
                    .help("Password protected")
            }

            if let status = controller.searchStatus {
                Text(status)
                    .font(.callout)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            ControlGroup {
                Button { controller.zoomOut() } label: { Image(systemName: "minus.magnifyingglass") }
                    .help("Zoom Out (⌘−)")

                Menu("\(controller.zoomPercent)%") {
                    Button("Fit Width") { controller.fitWidth() }
                    Button("Fit Page") { controller.fitPage() }
                    Divider()
                    ForEach(PDFController.zoomPresets, id: \.self) { percent in
                        Button("\(percent)%") { controller.setZoom(percent: percent) }
                    }
                }
                .help("Zoom")

                Button { controller.zoomIn() } label: { Image(systemName: "plus.magnifyingglass") }
                    .help("Zoom In (⌘=)")
            }

            Menu {
                Picker("Page Layout", selection: $controller.layout) {
                    ForEach(PageLayout.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
            } label: {
                Image(systemName: "rectangle.split.2x1")
            }
            .help("Page Layout")

            Menu {
                Picker("Reading Mode", selection: $mode) {
                    ForEach(ReadingMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
            } label: {
                Image(systemName: appearance.isDark ? "moon.fill" : "sun.max")
            }
            .help("Reading Mode (⇧⌘D toggles dark)")
        }
    }

    private var lockedView: some View {
        VStack(spacing: 12) {
            Image(systemName: "lock.doc")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            Text("This PDF is password protected").font(.headline)
            SecureField("Password", text: $password)
                .frame(width: 240)
                .onSubmit(unlock)
            if passwordFailed {
                Text("Incorrect password").font(.caption).foregroundStyle(.red)
            }
            Button("Unlock", action: unlock).keyboardShortcut(.defaultAction)
        }
        .padding(40)
    }

    private func unlock() {
        passwordFailed = !controller.unlock(with: password)
        if !passwordFailed { password = "" }
    }

    private func message(icon: String, text: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 40)).foregroundStyle(.secondary)
            Text(text).foregroundStyle(.secondary)
        }
        .padding(40)
    }
}
