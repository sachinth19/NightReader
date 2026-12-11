import SwiftUI

enum AppLinks {
    static let repo = URL(string: "https://github.com/sachinth19/NightReader")!
    static let releases = URL(string: "https://github.com/sachinth19/NightReader/releases")!
    static let newIssue = URL(string: "https://github.com/sachinth19/NightReader/issues/new/choose")!
}

struct AppCommands: Commands {
    @AppStorage(Prefs.mode) private var mode: ReadingMode = .auto
    @AppStorage(MarkupColor.defaultsKey) private var markupColor: MarkupColor = .yellow
    @AppStorage(AppTheme.defaultsKey) private var theme: AppTheme = .dark
    @AppStorage("showSidebar") private var showSidebar = true
    @AppStorage("readingRuler") private var showsRuler = false
    @AppStorage(RibbonTab.visibleKey) private var showRibbon = true

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Open…") { NSDocumentController.shared.openDocument(nil) }
                .keyboardShortcut("o")
            Button("Show Library") { LibraryWindow.show() }
                .keyboardShortcut("l", modifiers: [.command, .shift])
            Button("Reopen Closed Document") { RecentlyClosed.reopenLast() }
                .keyboardShortcut("t", modifiers: [.command, .shift])
        }

        CommandGroup(replacing: .saveItem) {
            Button("Save") { send(#selector(NSDocument.save(_:))) }
                .keyboardShortcut("s")
            Button("Save As…") { send(#selector(NSDocument.saveAs(_:))) }
                .keyboardShortcut("s", modifiers: [.command, .shift])

            Divider()

            Button("Export Selected Pages…") { send(#selector(ReaderDocument.exportPages(_:))) }
            Button("Split PDF…") { send(#selector(ReaderDocument.splitDocument(_:))) }
            Button("Combine PDFs…") { PDFFileTools.combinePDFs() }

            Divider()

            Button("Set Password…") { send(#selector(ReaderDocument.setDocumentPassword(_:))) }
            Button("Remove Password") { send(#selector(ReaderDocument.removeDocumentPassword(_:))) }
        }

        CommandMenu("Pages") {
            Button("Rotate Left") { send(#selector(ReaderDocument.rotatePagesLeft(_:))) }
                .keyboardShortcut("l")
            Button("Rotate Right") { send(#selector(ReaderDocument.rotatePagesRight(_:))) }
                .keyboardShortcut("r")

            Divider()

            Button("Move Page Up") { send(#selector(ReaderDocument.movePageUp(_:))) }
            Button("Move Page Down") { send(#selector(ReaderDocument.movePageDown(_:))) }
            Button("Move Page To…") { send(#selector(ReaderDocument.movePageToPosition(_:))) }

            Divider()

            Button("Insert Blank Page") { send(#selector(ReaderDocument.insertBlankPage(_:))) }
            Button("Insert Pages from File…") { send(#selector(ReaderDocument.insertPagesFromFile(_:))) }

            Divider()

            Button("Recognize Text in Scanned Pages…") { send(#selector(ReaderDocument.recognizeText(_:))) }

            Divider()

            Button("Delete Pages…") { send(#selector(ReaderDocument.deletePages(_:))) }
        }

        CommandMenu("Annotate") {
            Button("Highlight") { send(#selector(ReaderDocument.highlightSelection(_:))) }
                .keyboardShortcut("h", modifiers: [.command, .control])
            Button("Underline") { send(#selector(ReaderDocument.underlineSelection(_:))) }
                .keyboardShortcut("u", modifiers: [.command, .control])
            Button("Strikethrough") { send(#selector(ReaderDocument.strikethroughSelection(_:))) }
                .keyboardShortcut("s", modifiers: [.command, .control])
            Button("Replace Text…") { send(#selector(ReaderDocument.replaceText(_:))) }
                .keyboardShortcut("e", modifiers: [.command, .control])

            Divider()

            Button("Add Text") { send(#selector(ReaderDocument.addTextBox(_:))) }
                .keyboardShortcut("t", modifiers: [.command, .control])
            Menu("Add Shape") {
                Button("Rectangle") { send(#selector(ReaderDocument.addRectangle(_:))) }
                Button("Oval") { send(#selector(ReaderDocument.addOval(_:))) }
                Button("Line") { send(#selector(ReaderDocument.addLine(_:))) }
                Button("Arrow") { send(#selector(ReaderDocument.addArrow(_:))) }
            }
            Button("Add Signature…") { send(#selector(ReaderDocument.addSignature(_:))) }
                .keyboardShortcut("g", modifiers: [.command, .control])
            Button("Add Saved Signature") { send(#selector(ReaderDocument.addSavedSignature(_:))) }

            Divider()

            Button("Export Highlights and Notes…") { send(#selector(ReaderDocument.exportHighlights(_:))) }

            Divider()

            Picker("Color", selection: $markupColor) {
                ForEach(MarkupColor.allCases) { Text($0.title).tag($0) }
            }
        }

        CommandMenu("Reading") {
            Picker("Reading Mode", selection: $mode) {
                ForEach(ReadingMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)

            Divider()

            Toggle("Reading Ruler", isOn: $showsRuler)
                .keyboardShortcut("r", modifiers: [.command, .option])
            Button("Focus Mode") { send(#selector(ReaderDocument.toggleFocusMode(_:))) }
                .keyboardShortcut("f", modifiers: [.command, .shift])
            Button("Read Aloud") { send(#selector(ReaderDocument.toggleReadAloud(_:))) }
                .keyboardShortcut("p", modifiers: [.command, .control])
            Button("Take Snapshot") { send(#selector(ReaderDocument.toggleSnapshotMode(_:))) }
                .keyboardShortcut("n", modifiers: [.command, .option])

            Divider()

            Button("Toggle Dark Mode") {
                mode = ReadingMode.toggled(from: mode, systemDark: SystemAppearance.shared.prefersDarkPages)
            }
            .keyboardShortcut("d", modifiers: [.command, .shift])
        }

        CommandGroup(replacing: .sidebar) {
            Button(showSidebar ? "Hide Sidebar" : "Show Sidebar") { showSidebar.toggle() }
                .keyboardShortcut("s", modifiers: [.command, .option])
            Button(showRibbon ? "Hide Ribbon" : "Show Ribbon") { showRibbon.toggle() }
                .keyboardShortcut("b", modifiers: [.command, .option])
        }

        CommandGroup(after: .toolbar) {
            Divider()
            Picker("Theme", selection: $theme) {
                ForEach(AppTheme.allCases) { Text($0.title).tag($0) }
            }
            Divider()
            Button("Actual Size") { send(#selector(ReaderDocument.zoomToActualSize(_:))) }
                .keyboardShortcut("0")
            Button("Zoom In") { send(#selector(ReaderDocument.zoomInDocument(_:))) }
                .keyboardShortcut("=")
            Button("Zoom Out") { send(#selector(ReaderDocument.zoomOutDocument(_:))) }
                .keyboardShortcut("-")
            Button("Fit Width") { send(#selector(ReaderDocument.zoomToFitWidth(_:))) }
                .keyboardShortcut("9")
            Button("Fit Page") { send(#selector(ReaderDocument.zoomToFitPage(_:))) }
                .keyboardShortcut("9", modifiers: [.command, .option])
        }

        CommandMenu("Go") {
            Button("Previous Page") { send(#selector(ReaderDocument.showPreviousPage(_:))) }
                .keyboardShortcut(.upArrow, modifiers: [.command, .option])
            Button("Next Page") { send(#selector(ReaderDocument.showNextPage(_:))) }
                .keyboardShortcut(.downArrow, modifiers: [.command, .option])
            Divider()
            Button("First Page") { send(#selector(ReaderDocument.showFirstPage(_:))) }
                .keyboardShortcut(.home, modifiers: [.command])
            Button("Last Page") { send(#selector(ReaderDocument.showLastPage(_:))) }
                .keyboardShortcut(.end, modifiers: [.command])
            Divider()
            Button("Bookmark Page") { send(#selector(ReaderDocument.toggleBookmark(_:))) }
                .keyboardShortcut("d")
        }

        // Wrapped in Group: a Commands body allows at most 10 top-level items.
        Group {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { Updater.shared.check(userInitiated: true) }
            }

            CommandGroup(after: .pasteboard) {
                Button("Copy as Quote") { send(#selector(ReaderDocument.copyAsQuote(_:))) }
                    .keyboardShortcut("c", modifiers: [.command, .option])
                Button("Look Up") { send(#selector(ReaderDocument.lookUpSelection(_:))) }
                    .keyboardShortcut("d", modifiers: [.command, .control])
            }

            CommandGroup(after: .textEditing) {
                Button("Find Next") { send(#selector(ReaderDocument.findNextMatch(_:))) }
                    .keyboardShortcut("g")
                Button("Find Previous") { send(#selector(ReaderDocument.findPreviousMatch(_:))) }
                    .keyboardShortcut("g", modifiers: [.command, .shift])
            }
        }

        CommandGroup(replacing: .help) {
            Button("Night Reader on GitHub") { NSWorkspace.shared.open(AppLinks.repo) }
            Button("Release Notes") { NSWorkspace.shared.open(AppLinks.releases) }
            Divider()
            Button("Report an Issue…") { NSWorkspace.shared.open(AppLinks.newIssue) }
        }
    }

    private func send(_ action: Selector) {
        _ = NSApp.sendAction(action, to: nil, from: nil)
    }
}
