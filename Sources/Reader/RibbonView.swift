import SwiftUI
import PDFKit

/// A compact Word/Foxit-style ribbon: tabs, then labelled buttons in groups, all in one slim row.
/// Groups wrap onto extra rows when the window is too narrow to fit them on one line.
enum RibbonTab: String, CaseIterable, Identifiable {
    case home = "Home"
    case annotate = "Annotate"
    case insert = "Insert"
    case pages = "Pages"
    case view = "View"

    var id: String { rawValue }

    static let defaultsKey = "ribbonTab"
    static let expandedKey = "ribbonExpanded"
    static let visibleKey = "showRibbon"
}

struct RibbonView: View {
    let document: ReaderDocument
    @ObservedObject var controller: PDFController
    @Binding var mode: ReadingMode
    @Binding var markupColor: MarkupColor
    @Binding var showsRuler: Bool
    @Binding var showSidebar: Bool
    let blackBackground: Bool
    let showSidebarPanel: (SidebarMode) -> Void

    @AppStorage(RibbonTab.defaultsKey) private var tab: RibbonTab = .home
    @AppStorage(RibbonTab.expandedKey) private var expanded = true
    @AppStorage(HighlightSync.enabledKey) private var syncHighlights = false
    @State private var showsAdjustments = false

    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            RibbonFlowLayout(spacing: 4, lineSpacing: 3) {
                HStack(spacing: 1) {
                    ForEach(RibbonTab.allCases) { item in
                        RibbonTabButton(title: item.rawValue, isSelected: item == tab && expanded) {
                            if item == tab {
                                expanded.toggle()
                            } else {
                                tab = item
                                expanded = true
                            }
                        }
                    }
                }
                if expanded {
                    groups
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button { expanded.toggle() } label: {
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.borderless)
            .help(expanded ? "Show only the tabs" : "Show the buttons")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background {
            // Pitch Black paints the toolbar black; the other themes use the system title bar
            // material, so the ribbon matches the toolbar above it exactly, wallpaper tint included.
            if blackBackground {
                Color.black
            } else {
                TitlebarMaterial()
            }
        }
    }

    @ViewBuilder
    private var groups: some View {
        switch tab {
        case .home: homeGroups
        case .annotate: annotateGroups
        case .insert: insertGroups
        case .pages: pageGroups
        case .view: viewGroups
        }
    }

    // MARK: Home

    @ViewBuilder
    private var homeGroups: some View {
        RibbonGroup("Navigate") {
            RibbonButton("Previous", "chevron.up", help: "Previous Page (⌥⌘↑)") { controller.previousPage() }
                .disabled(controller.currentPage == 0)
            RibbonButton("Next", "chevron.down", help: "Next Page (⌥⌘↓)") { controller.nextPage() }
                .disabled(controller.currentPage >= controller.pageCount - 1)
            RibbonButton("First", "arrow.up.to.line") { document.showFirstPage(nil) }
            RibbonButton("Last", "arrow.down.to.line") { document.showLastPage(nil) }
            RibbonButton("Bookmark", controller.isCurrentPageBookmarked ? "bookmark.fill" : "bookmark",
                         isOn: controller.isCurrentPageBookmarked, help: "Bookmark This Page (⌘D)") {
                controller.toggleBookmark()
            }
        }
        RibbonGroup("Selection") {
            RibbonButton("Highlight", "highlighter", help: "Highlight Selection (⌃⌘H)") {
                controller.applyMarkup(.highlight, color: markupColor)
            }
            .disabled(!controller.canAnnotate || !controller.hasTextSelection)
            RibbonButton("Quote", "quote.opening", help: "Copy as Quote (⌥⌘C)") { controller.copySelectionAsQuote() }
                .disabled(!controller.hasTextSelection)
            RibbonButton("Look Up", "character.book.closed", help: "Look Up (⌃⌘D)") { controller.lookUpSelection() }
                .disabled(!controller.hasTextSelection)
        }
        zoomGroup
        RibbonGroup("Reading") {
            readingModeMenu
            adjustmentsButton
            RibbonButton(controller.isReadingAloud ? "Stop" : "Read Aloud",
                         controller.isReadingAloud ? "stop.circle.fill" : "speaker.wave.2",
                         isOn: controller.isReadingAloud, help: "Read Aloud (⌃⌘P)") { controller.toggleReadAloud() }
            RibbonButton("Focus", "arrow.up.left.and.arrow.down.right", help: "Focus Mode (⇧⌘F)") {
                document.toggleFocusMode(nil)
            }
            snapshotButton
        }
    }

    // MARK: Annotate

    @ViewBuilder
    private var annotateGroups: some View {
        RibbonGroup("Markup") {
            ForEach(MarkupStyle.allCases) { style in
                RibbonButton(style.title, style.systemImage) { controller.applyMarkup(style, color: markupColor) }
                    .disabled(!controller.canAnnotate || !controller.hasTextSelection)
            }
            colorMenu
        }
        RibbonGroup("Edit") {
            RibbonButton("Replace Text", "character.cursor.ibeam", help: "Replace Selected Text (⌃⌘E)") {
                controller.replaceSelectedText()
            }
            .disabled(!controller.canAnnotate || !controller.hasTextSelection)
            RibbonButton("Add Text", "textbox", help: "Add a Text Box (⌃⌘T)") { controller.addTextBox() }
                .disabled(!controller.canAnnotate)
        }
        RibbonGroup("Highlights") {
            RibbonButton("Show All", "list.bullet.rectangle", help: "Show highlights and notes in the sidebar") {
                showSidebarPanel(.highlights)
            }
            RibbonButton("Export", "square.and.arrow.up", help: "Export Highlights and Notes to Markdown") {
                document.exportHighlights(nil)
            }
            RibbonButton("Sync .md", "arrow.triangle.2.circlepath.doc.on.clipboard", isOn: syncHighlights,
                         help: "Keep highlights in a Markdown file next to each PDF, updated every time you save") {
                syncHighlights.toggle()
            }
        }
    }

    // MARK: Insert

    @ViewBuilder
    private var insertGroups: some View {
        RibbonGroup("Text") {
            RibbonButton("Text Box", "textbox", help: "Add a Text Box (⌃⌘T)") { controller.addTextBox() }
        }
        .disabled(!controller.canAnnotate)
        RibbonGroup("Shapes") {
            ForEach(ShapeKind.allCases) { kind in
                RibbonButton(kind.title, kind.systemImage) { controller.addShape(kind) }
            }
        }
        .disabled(!controller.canAnnotate)
        RibbonGroup("Signature") {
            RibbonButton("Sign…", "signature", help: "Draw a Signature (⌃⌘G)") { controller.addSignature(useSaved: false) }
            if SignatureStore.hasSaved {
                RibbonButton("Saved", "signature", help: "Add Your Saved Signature") { controller.addSignature(useSaved: true) }
            }
        }
        .disabled(!controller.canAnnotate)
        RibbonGroup("Pages") {
            RibbonButton("Blank Page", "doc.badge.plus") { document.insertBlankPage(nil) }
            RibbonButton("From File", "doc.on.doc") { document.insertPagesFromFile(nil) }
        }
    }

    // MARK: Pages

    @ViewBuilder
    private var pageGroups: some View {
        RibbonGroup("Rotate") {
            RibbonButton("Left", "rotate.left", help: "Rotate Left (⌘L)") { document.rotatePagesLeft(nil) }
            RibbonButton("Right", "rotate.right", help: "Rotate Right (⌘R)") { document.rotatePagesRight(nil) }
        }
        RibbonGroup("Arrange") {
            RibbonButton("Move Up", "arrow.up.doc") { document.movePageUp(nil) }
            RibbonButton("Move Down", "arrow.down.doc") { document.movePageDown(nil) }
            RibbonButton("Move To…", "arrow.up.arrow.down") { document.movePageToPosition(nil) }
            RibbonButton("Delete", "trash") { document.deletePages(nil) }
        }
        RibbonGroup("Insert") {
            RibbonButton("Blank Page", "doc.badge.plus") { document.insertBlankPage(nil) }
            RibbonButton("From File", "doc.on.doc") { document.insertPagesFromFile(nil) }
        }
        RibbonGroup("Files") {
            RibbonButton("Export", "square.and.arrow.up.on.square", help: "Export Selected Pages") { document.exportPages(nil) }
            RibbonButton("Split", "scissors", help: "Split PDF") { document.splitDocument(nil) }
            RibbonButton("Combine", "square.stack.3d.up", help: "Combine PDFs") { PDFFileTools.combinePDFs() }
        }
        RibbonGroup("Scans") {
            RibbonButton("Recognize Text", "text.viewfinder",
                         help: "Make scanned pages searchable and selectable, using text recognition on this Mac") {
                controller.recognizeText()
            }
        }
        RibbonGroup("Security") {
            RibbonButton("Password", "lock", help: "Set a Password") { document.setDocumentPassword(nil) }
            RibbonButton("Remove", "lock.open", help: "Remove the Password") { document.removeDocumentPassword(nil) }
                .disabled(!controller.isPasswordProtected)
        }
    }

    // MARK: View

    @ViewBuilder
    private var viewGroups: some View {
        RibbonGroup("Page Layout") {
            ForEach(PageLayout.allCases) { layout in
                RibbonButton(layout.shortTitle, layout.systemImage, isOn: controller.layout == layout, help: layout.title) {
                    controller.layout = layout
                }
            }
        }
        RibbonGroup("Reading Mode") {
            ForEach(ReadingMode.allCases) { option in
                RibbonButton(option.shortTitle, option.systemImage, isOn: mode == option, help: option.title) {
                    mode = option
                }
            }
            adjustmentsButton
        }
        zoomGroup
        RibbonGroup("Show") {
            RibbonButton("Sidebar", "sidebar.left", isOn: showSidebar, help: "Show or Hide the Sidebar (⌥⌘S)") {
                showSidebar.toggle()
            }
            RibbonButton("Contents", "list.bullet.indent") { showSidebarPanel(.contents) }
            RibbonButton("Bookmarks", "bookmark") { showSidebarPanel(.bookmarks) }
            RibbonButton("Ruler", "ruler", isOn: showsRuler, help: "Reading Ruler (⌥⌘R)") { showsRuler.toggle() }
            snapshotButton
            RibbonButton("Focus", "arrow.up.left.and.arrow.down.right", help: "Focus Mode (⇧⌘F)") {
                document.toggleFocusMode(nil)
            }
        }
    }

    // MARK: Shared pieces

    private var zoomGroup: some View {
        RibbonGroup("Zoom") {
            RibbonButton("Zoom Out", "minus.magnifyingglass", help: "Zoom Out (⌘−)") { controller.zoomOut() }
            RibbonButton("\(controller.zoomPercent)%", "magnifyingglass", help: "Actual Size (⌘0)") {
                document.zoomToActualSize(nil)
            }
            RibbonButton("Zoom In", "plus.magnifyingglass", help: "Zoom In (⌘=)") { controller.zoomIn() }
            RibbonButton("Fit Width", "arrow.left.and.right", help: "Fit Width (⌘9)") { controller.fitWidth() }
            RibbonButton("Fit Page", "arrow.up.and.down", help: "Fit Page (⌥⌘9)") { controller.fitPage() }
        }
    }

    private var snapshotButton: some View {
        RibbonButton("Snapshot", "camera.viewfinder", isOn: controller.isSnapshotMode,
                     help: "Drag over a figure or equation to keep it in a floating window (⌥⌘N). Esc cancels.") {
            controller.isSnapshotMode.toggle()
        }
        .disabled(!controller.canAnnotate)
    }

    private var readingModeMenu: some View {
        Menu {
            Picker("Reading Mode", selection: $mode) {
                ForEach(ReadingMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            RibbonLabel(title: "Mode", systemImage: mode.systemImage, showsMenuIndicator: true)
        }
        .menuStyle(.button)
        .buttonStyle(RibbonButtonStyle(isOn: false))
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Reading Mode (⇧⌘D toggles dark)")
    }

    private var colorMenu: some View {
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
        } label: {
            HStack(spacing: 4) {
                Circle()
                    .fill(Color(nsColor: markupColor.base))
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.25)))
                    .frame(width: 11, height: 11)
                    .frame(width: 15)
                Text("Color").font(.system(size: 11))
                Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold))
            }
            .frame(height: 16)
        }
        .menuStyle(.button)
        .buttonStyle(RibbonButtonStyle(isOn: false))
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Markup Color")
    }

    private var adjustmentsButton: some View {
        RibbonButton("Brightness", "sun.max", isOn: showsAdjustments, help: "Brightness and Contrast") {
            showsAdjustments.toggle()
        }
        .popover(isPresented: $showsAdjustments, arrowEdge: .bottom) {
            PageAdjustmentsView()
        }
    }
}

// MARK: - Building blocks

struct RibbonTabButton: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                .padding(.horizontal, 7)
                .frame(height: 22)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isSelected ? Color.primary.opacity(0.10) : (isHovering ? Color.primary.opacity(0.05) : .clear))
                )
                .overlay(alignment: .bottom) {
                    if isSelected {
                        Capsule().fill(Color.accentColor).frame(height: 2).padding(.horizontal, 7)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}

struct RibbonGroup<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        HStack(spacing: 1) {
            Divider()
                .frame(height: 16)
                .padding(.trailing, 3)
            content
        }
        .help(title)
    }
}

struct RibbonLabel: View {
    let title: String
    let systemImage: String
    var showsMenuIndicator = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage)
                .font(.system(size: 12))
                .frame(width: 15)
            Text(title)
                .font(.system(size: 11))
                .lineLimit(1)
            if showsMenuIndicator {
                Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold))
            }
        }
        .frame(height: 16)
    }
}

struct RibbonButtonStyle: ButtonStyle {
    let isOn: Bool

    func makeBody(configuration: Configuration) -> some View {
        RibbonButtonBody(configuration: configuration, isOn: isOn)
    }

    private struct RibbonButtonBody: View {
        let configuration: ButtonStyleConfiguration
        let isOn: Bool
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovering = false

        var body: some View {
            configuration.label
                .padding(.horizontal, 5)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(fill)
                )
                .foregroundStyle(isOn ? Color.accentColor : Color.primary)
                .opacity(isEnabled ? 1 : 0.35)
                .contentShape(Rectangle())
                .onHover { isHovering = $0 && isEnabled }
        }

        private var fill: Color {
            if configuration.isPressed { return Color.primary.opacity(0.16) }
            if isOn { return Color.accentColor.opacity(0.18) }
            return isHovering ? Color.primary.opacity(0.08) : .clear
        }
    }
}

struct RibbonButton: View {
    let title: String
    let systemImage: String
    let isOn: Bool
    let helpText: String?
    let action: () -> Void

    init(_ title: String, _ systemImage: String, isOn: Bool = false, help: String? = nil,
         action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.isOn = isOn
        self.helpText = help
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            RibbonLabel(title: title, systemImage: systemImage)
        }
        .buttonStyle(RibbonButtonStyle(isOn: isOn))
        .help(helpText ?? title)
        .accessibilityLabel(title)
    }
}

/// Lays children out left to right and starts a new row when the next one doesn't fit.
struct RibbonFlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(maxWidth: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.reduce(0) { $0 + $1.height } + lineSpacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(maxWidth: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private func arrange(maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if !current.indices.isEmpty, current.width + spacing + size.width > maxWidth {
                rows.append(current)
                current = Row()
            }
            current.width += (current.indices.isEmpty ? 0 : spacing) + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}

/// SwiftUI's toolbar background setting doesn't reach the title bar of document windows,
/// so Pitch Black paints the window itself black and lets it show through the title bar.
enum WindowChrome {
    static func apply(_ theme: AppTheme, to window: NSWindow?) {
        guard let window else { return }
        let black = theme.usesBlackBackground
        if window.titlebarAppearsTransparent != black {
            window.titlebarAppearsTransparent = black
        }
        let background: NSColor = black ? .black : .windowBackgroundColor
        if window.backgroundColor != background {
            window.backgroundColor = background
        }
    }
}

/// The same translucent material macOS draws behind the window's title bar and toolbar.
struct TitlebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .titlebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

// MARK: - Labels and icons for existing types

extension PageLayout {
    var shortTitle: String {
        switch self {
        case .continuous: return "Scroll"
        case .single: return "Single"
        case .twoUpContinuous: return "Two Scroll"
        case .twoUp: return "Two Pages"
        case .book: return "Book"
        }
    }

    var systemImage: String {
        switch self {
        case .continuous: return "scroll"
        case .single: return "doc"
        case .twoUpContinuous: return "rectangle.split.2x1"
        case .twoUp: return "book.pages"
        case .book: return "book"
        }
    }
}

extension ReadingMode {
    var shortTitle: String {
        switch self {
        case .auto: return "Auto"
        case .light: return "Light"
        case .dark: return "Dark"
        case .night: return "Night"
        case .sepia: return "Sepia"
        }
    }

    var systemImage: String {
        switch self {
        case .auto: return "circle.lefthalf.filled"
        case .light: return "sun.max"
        case .dark: return "moon.fill"
        case .night: return "moon.stars"
        case .sepia: return "cup.and.saucer"
        }
    }
}
