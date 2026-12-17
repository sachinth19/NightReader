import SwiftUI
import AppKit
import PDFKit

/// One toolbar button that holds the less-used tools in submenus, so the window keeps a single,
/// standard toolbar that hides in full screen like any other Mac app.
struct ToolsMenu: View {
    let document: ReaderDocument
    @ObservedObject var controller: PDFController
    @Binding var mode: ReadingMode
    @Binding var markupColor: MarkupColor
    @Binding var showsRuler: Bool
    @Binding var showSidebar: Bool
    let showSidebarPanel: (SidebarMode) -> Void

    @AppStorage(HighlightSync.enabledKey) private var syncHighlights = false

    var body: some View {
        Menu {
            annotateMenu
            insertMenu
            pagesMenu
            viewMenu
        } label: {
            Label("Tools", systemImage: "ellipsis.circle")
        }
        .help("Annotate, insert, page and view tools")
    }

    private var annotateMenu: some View {
        Menu {
            ForEach(MarkupStyle.allCases) { style in
                Button { controller.applyMarkup(style, color: markupColor) } label: {
                    Label(style.title, systemImage: style.systemImage)
                }
                .disabled(!controller.hasTextSelection)
            }
            Picker(selection: $markupColor) {
                ForEach(MarkupColor.allCases) { color in
                    Label { Text(color.title) } icon: { Image(nsImage: .swatch(color.base)) }
                        .tag(color)
                }
            } label: {
                Label("Color", systemImage: "paintpalette")
            }
            .pickerStyle(.menu)

            Divider()

            Button { controller.replaceSelectedText() } label: {
                Label("Replace Selected Text…", systemImage: "character.cursor.ibeam")
            }
            .disabled(!controller.hasTextSelection)

            Divider()

            Button { showSidebarPanel(.highlights) } label: {
                Label("Show Highlights and Notes", systemImage: "list.bullet.rectangle")
            }
            Button { document.exportHighlights(nil) } label: {
                Label("Export Highlights and Notes…", systemImage: "square.and.arrow.up")
            }
            Toggle(isOn: $syncHighlights) {
                Label("Sync Highlights to Markdown on Save", systemImage: "arrow.triangle.2.circlepath")
            }
        } label: {
            Label("Annotate", systemImage: "highlighter")
        }
        .disabled(!controller.canAnnotate)
    }

    private var insertMenu: some View {
        Menu {
            Button { controller.addTextBox() } label: { Label("Text Box", systemImage: "textbox") }
            ForEach(ShapeKind.allCases) { kind in
                Button { controller.addShape(kind) } label: { Label(kind.title, systemImage: kind.systemImage) }
            }

            Divider()

            Button { controller.addSignature(useSaved: false) } label: { Label("Signature…", systemImage: "signature") }
            if SignatureStore.hasSaved {
                Button { controller.addSignature(useSaved: true) } label: {
                    Label("Saved Signature", systemImage: "signature")
                }
            }

            Divider()

            Button { document.insertBlankPage(nil) } label: { Label("Blank Page", systemImage: "doc.badge.plus") }
            Button { document.insertPagesFromFile(nil) } label: {
                Label("Pages from File…", systemImage: "doc.on.doc")
            }
        } label: {
            Label("Insert", systemImage: "plus.square")
        }
        .disabled(!controller.canAnnotate)
    }

    private var pagesMenu: some View {
        Menu {
            Button { document.rotatePagesLeft(nil) } label: { Label("Rotate Left", systemImage: "rotate.left") }
            Button { document.rotatePagesRight(nil) } label: { Label("Rotate Right", systemImage: "rotate.right") }

            Divider()

            Button { document.movePageUp(nil) } label: { Label("Move Page Up", systemImage: "arrow.up.doc") }
            Button { document.movePageDown(nil) } label: { Label("Move Page Down", systemImage: "arrow.down.doc") }
            Button { document.movePageToPosition(nil) } label: {
                Label("Move Page To…", systemImage: "arrow.up.arrow.down")
            }
            Button { document.deletePages(nil) } label: { Label("Delete Page", systemImage: "trash") }

            Divider()

            Button { document.exportPages(nil) } label: {
                Label("Export Pages…", systemImage: "square.and.arrow.up.on.square")
            }
            Button { document.splitDocument(nil) } label: { Label("Split PDF…", systemImage: "scissors") }
            Button { PDFFileTools.combinePDFs() } label: { Label("Combine PDFs…", systemImage: "square.stack.3d.up") }

            Divider()

            Button { controller.recognizeText() } label: {
                Label("Recognize Text in Scanned Pages…", systemImage: "text.viewfinder")
            }

            Divider()

            Button { document.setDocumentPassword(nil) } label: { Label("Set Password…", systemImage: "lock") }
            Button { document.removeDocumentPassword(nil) } label: {
                Label("Remove Password", systemImage: "lock.open")
            }
            .disabled(!controller.isPasswordProtected)
        } label: {
            Label("Pages", systemImage: "doc.on.doc")
        }
        .disabled(!controller.canEditPages)
    }

    private var viewMenu: some View {
        Menu {
            Picker(selection: $controller.layout) {
                ForEach(PageLayout.allCases) { Text($0.title).tag($0) }
            } label: {
                Label("Page Layout", systemImage: "rectangle.split.2x1")
            }
            .pickerStyle(.menu)

            Picker(selection: $mode) {
                ForEach(ReadingMode.allCases) { Text($0.title).tag($0) }
            } label: {
                Label("Reading Mode", systemImage: "moon")
            }
            .pickerStyle(.menu)

            Divider()

            Button { controller.fitWidth() } label: { Label("Fit Width", systemImage: "arrow.left.and.right") }
            Button { controller.fitPage() } label: { Label("Fit Page", systemImage: "arrow.up.and.down") }
            Button { document.zoomToActualSize(nil) } label: { Label("Actual Size", systemImage: "1.magnifyingglass") }

            Divider()

            Button { controller.isSnapshotMode = true } label: {
                Label("Take Snapshot", systemImage: "camera.viewfinder")
            }
            .disabled(!controller.canAnnotate)
            Toggle(isOn: $showsRuler) { Label("Reading Ruler", systemImage: "ruler") }
            Button { document.toggleFocusMode(nil) } label: {
                Label("Focus Mode", systemImage: "arrow.up.left.and.arrow.down.right")
            }

            Divider()

            Toggle(isOn: $showSidebar) { Label("Sidebar", systemImage: "sidebar.left") }
            Button { showSidebarPanel(.contents) } label: { Label("Contents", systemImage: "list.bullet.indent") }
            Button { showSidebarPanel(.bookmarks) } label: { Label("Bookmarks", systemImage: "bookmark") }
        } label: {
            Label("View", systemImage: "eye")
        }
    }
}

// MARK: - Toolbar

/// Reading windows use the standard translucent macOS toolbar in every theme, like Preview or Finder.
/// This undoes the black title bar that earlier versions painted for Pitch Black.
enum WindowChrome {
    static func apply(to window: NSWindow?) {
        guard let window else { return }
        if window.titlebarAppearsTransparent { window.titlebarAppearsTransparent = false }
        if window.backgroundColor != .windowBackgroundColor { window.backgroundColor = .windowBackgroundColor }
    }
}

extension ReadingMode {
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
