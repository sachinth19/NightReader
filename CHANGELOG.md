# Changelog

All notable changes to Night Reader are documented in this file.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses [Semantic Versioning](https://semver.org/).

## [1.3.0] - 2026-12-17

### Fixed
- **A standard Mac toolbar.** The toolbar in reading windows was solid black. It's now the translucent macOS toolbar, like Preview's or Finder's, in every theme, Pitch Black included.

### Changed
- **The ribbon is gone.** Its tools now live in a single **Tools** menu (⋯) at the right end of the toolbar, grouped into Annotate, Insert, Pages and View. Reading windows keep one standard toolbar, which hides in full screen like any other Mac app.

## [1.2.0] - 2026-12-11

### Added
- **Theorem and equation previews.** Hover previews now also work for numbered statements such as "Theorem 2.3", "Lemma A.1", "Proposition 4" or "Assumption 2", and for equation numbers such as "(3.44)".
- **Snapshots.** Keep a figure, table or equation in a small floating window while you read on. Click **Snapshot** in the ribbon (or press ⌥⌘N) and drag over the area, click **Pin** on any hover preview, or right-click a page and choose **Snapshot This Area**. Snapshots follow your reading mode, and you can scroll and resize them.
- **Text recognition for scanned PDFs.** **Pages → Recognize Text** reads scanned pages with Apple's on-device text recognition and adds an invisible text layer, so you can search, select, highlight and read them aloud. The pages look the same, nothing leaves your Mac, and Undo removes it.
- **Highlights synced to Markdown.** Turn on **Sync .md** in the Annotate tab (or in Settings) and every save also writes "Paper.highlights.md" beside "Paper.pdf", with all highlights and notes by page, ready for Obsidian, Notion or any editor.

## [1.1.0] - 2026-12-10

### Added
- **Automatic updates.** Night Reader checks GitHub for a new release once a day, shows the release notes, and can download, verify and install it, then relaunch. Use **Night Reader → Check for Updates…** to check now, or turn automatic checks off in Settings.
- **Link, citation and figure previews.** Rest the pointer on a link, a citation like [12], or a reference like "Figure 3" or "Table 2" to see it in a small preview, in your reading colours. Click the preview to go there. Can be turned off in Settings.
- **Ribbon.** Reading windows have a Word-style ribbon with Home, Annotate, Insert, Pages and View tabs, each with labelled buttons in groups. When the window is narrow, groups wrap onto more rows instead of hiding. Click the current tab or the arrow to collapse it, or use **View → Hide Ribbon** (⌥⌘B).
- **Reading progress in the Library.** Recent documents, Favorites and Collections show how far through each PDF you are, and the Library home has a **Continue Reading** row for unfinished documents.

### Fixed
- **Pitch Black** now paints the whole toolbar black in reading windows.

## [1.0.0] - 2026-12-08

First release.

### Reading
- **Smart Invert** dark mode that keeps photos and charts in their real colours, plus **Night** and **Sepia** modes.
- **Brightness and contrast** sliders for the pages (sun button in the toolbar, or Settings).
- **Night schedule**: dark pages automatically between hours you choose.
- **Focus Mode** (⇧⌘F): full screen with the toolbar and sidebar hidden.
- **Reading ruler** (⌥⌘R) and **Read Aloud** (⌃⌘P).
- **Reading time left** in the current chapter.
- App themes: **Dark** (default), **Pitch Black** and **Light**.
- Zoom, fit width, fit page, and single, two-page or book layout. Tabs for several PDFs in one window.
- Reopens each PDF where you left off. **Reopen Closed Document** (⇧⌘T).

### Organising
- Library with recent files, Favorites and Collections. Collections link to your files without copying them.
- Sidebar with thumbnails, table of contents, bookmarks and highlights.
- Search with a results list, page numbers and Match Case.

### Editing
- Highlight, underline and strikethrough, with notes. **Export Highlights and Notes** to Markdown.
- Text boxes, shapes, arrows and a saved signature. Fill in PDF forms.
- Rotate, delete, reorder and insert pages; export, split and combine PDFs.
- Replace Text, **Copy as Quote** (⌥⌘C) and **Look Up** (⌃⌘D).
- Add or remove passwords. Undo everything with ⌘Z.

[1.3.0]: https://github.com/sachinth19/NightReader/releases/tag/v1.3.0
[1.2.0]: https://github.com/sachinth19/NightReader/releases/tag/v1.2.0
[1.1.0]: https://github.com/sachinth19/NightReader/releases/tag/v1.1.0
[1.0.0]: https://github.com/sachinth19/NightReader/releases/tag/v1.0.0
