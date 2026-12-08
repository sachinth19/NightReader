<p align="center">
  <img src="docs/banner.png" alt="Night Reader: comfortable dark-mode PDF reading for macOS" width="100%">
</p>

<p align="center">
  <a href="https://github.com/sachinth19/NightReader/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/sachinth19/NightReader?style=flat-square&color=6c5ce7"></a>
  <a href="https://github.com/sachinth19/NightReader/actions/workflows/build.yml"><img alt="Build" src="https://img.shields.io/github/actions/workflow/status/sachinth19/NightReader/build.yml?branch=main&style=flat-square"></a>
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-black?style=flat-square&logo=apple">
  <img alt="Swift" src="https://img.shields.io/badge/Swift-SwiftUI%20%2B%20PDFKit-F05138?style=flat-square&logo=swift&logoColor=white">
  <a href="LICENSE"><img alt="MIT License" src="https://img.shields.io/github/license/sachinth19/NightReader?style=flat-square"></a>
</p>

<p align="center">
  <a href="https://github.com/sachinth19/NightReader/releases/latest/download/NightReader.zip"><b>⬇ Download for Mac</b></a>
  &nbsp;·&nbsp; <a href="https://sachinth19.github.io/NightReader/"><b>Website</b></a>
  &nbsp;·&nbsp; <a href="#features">Features</a>
  &nbsp;·&nbsp; <a href="#installation">Installation</a>
  &nbsp;·&nbsp; <a href="#keyboard-shortcuts">Shortcuts</a>
  &nbsp;·&nbsp; <a href="#building-from-source">Build from source</a>
</p>

---

Night Reader is a small, native PDF reader that brings the document-level dark mode to the Mac. Pages are recoloured on the GPU as they're drawn.

## Features

**Reading**
- Smart Invert dark mode that keeps photos and charts in their real colours
- Night and Sepia reading modes
- Brightness and contrast sliders for the pages
- Focus Mode: full screen with the toolbar and sidebar hidden
- App themes: Dark (default), Pitch Black and Light
- Zoom, fit width, fit page, and single, two-page or book layout
- Reopens each PDF where you left off
- Tabs for several PDFs in one window

**Organising**
- Library with recent files, Favorites and Collections
- Collections link to your files without copying them
- Sidebar with thumbnails, contents, bookmarks and highlights
- Fast search with page numbers and Match Case

**Editing**
- Highlight, underline and strikethrough, with notes
- Add text, shapes, arrows and your signature
- Fill in PDF forms
- Rotate, delete, reorder, insert, split and combine pages
- Replace Text (the original text stays hidden underneath)
- Undo everything with ⌘Z

**Saving and security**
- Changes save into the PDF, so they show in Preview and Acrobat
- Add or remove passwords

**Lightweight**
- Native Mac app built with SwiftUI and PDFKit
- Under 5 MB, no network access, no tracking

## Installation

1. **[Download NightReader.zip](https://github.com/sachinth19/NightReader/releases/latest/download/NightReader.zip)** from the latest release.
2. Unzip it and drag **Night Reader** into your **Applications** folder.
3. Open it. Night Reader isn't notarized by Apple yet, so the first time macOS will say it *can't verify the developer*:
   - Click **Done**, open **System Settings → Privacy & Security**, scroll down and click **Open Anyway**. You only need to do this once.
   - Or run this in Terminal: `xattr -dr com.apple.quarantine "/Applications/Night Reader.app"`

**Make it your default PDF app:** right-click any PDF, choose **Get Info**, set **Open with** to Night Reader, and click **Change All…**

> Requires **macOS 14 Sonoma or later**. A single universal build runs natively on Apple Silicon and Intel Macs.

## Reading modes

| Mode | How it works |
|---|---|
| **Match System** | Dark when macOS is in Dark Mode, original pages otherwise |
| **Dark (Smart Invert)** | Inverts brightness, rotates hue back 180° so colours stay true, and softens the extremes |
| **Night** | Maps paper to `#1E1F22` and ink to `#D4D4D4`|
| **Sepia** | Warm paper with brown ink |

## Highlights and notes

1. Select text in any PDF.
2. Press **⌃⌘H** or click the highlighter in the toolbar. Its arrow lets you pick a color, **underline** (⌃⌘U) or **strikethrough** (⌃⌘S).
3. Right-click a highlight to change its color, **add a note**, or delete it.
4. Open **Highlights** at the top of the sidebar to see every highlight and note. Click one to jump to it.

Highlights are standard PDF annotations. Press **⌘S** to save them into the file, or **⇧⌘S** to save an annotated copy and keep the original untouched.

## Keyboard shortcuts

| Action | Shortcut |
|---|---|
| Open PDF | ⌘O |
| Show Library | ⇧⌘L |
| Save / Save As | ⌘S / ⇧⌘S |
| Highlight / Underline / Strikethrough | ⌃⌘H / ⌃⌘U / ⌃⌘S |
| Undo / Redo | ⌘Z / ⇧⌘Z |
| Toggle dark mode | ⇧⌘D |
| Settings | ⌘, |
| Zoom in / out | ⌘= / ⌘− |
| Actual size / Fit width / Fit page | ⌘0 / ⌘9 / ⌥⌘9 |
| Bookmark page | ⌘D |
| Hide / show sidebar | ⌥⌘S |
| Add text / signature | ⌃⌘T / ⌃⌘G |
| Replace selected text | ⌃⌘E |
| Rotate page left / right | ⌘L / ⌘R |
| Next / previous page | ⌥⌘↓ / ⌥⌘↑ |
| First / last page | ⌘Home / ⌘End |
| Find next / previous | ⌘G / ⇧⌘G |

## Building from source

You need the free **Xcode Command Line Tools** (`xcode-select --install`) on macOS 14 or later. The full Xcode app isn't required.

```bash
git clone https://github.com/sachinth19/NightReader.git
cd NightReader
./build.sh --install        # build, copy to /Applications and launch
```

| Command | Result |
|---|---|
| `./build.sh` | Builds `build/Night Reader.app` for your Mac |
| `./build.sh --universal` | Builds for both Apple Silicon and Intel |
| `./build.sh --universal --zip` | Packages `build/NightReader.zip`, the same file that's attached to releases |

Every push is compiled by [GitHub Actions](.github/workflows/build.yml). Publishing a GitHub Release automatically builds the universal app and attaches `NightReader.zip` to it.

Favorites and collections are stored as macOS bookmarks in `~/Library/Application Support/Night Reader/Library.json`. PDFs are never copied or moved.

### How the dark mode works

`PDFView` is layer-backed, and each reading mode is a chain of Core Image filters set as the view's `contentFilters`. Because recolouring happens in the compositor, scrolling stays smooth, switching modes is instant, and the PDF itself is never modified. Each chain runs on gamma-encoded values (`CILinearToSRGBToneCurve` … `CISRGBToneCurveToLinear`) so grey text and anti-aliased edges look natural instead of washed out.

## Roadmap

- [ ] Drag pages to reorder them in the sidebar
- [ ] Text recognition (OCR) for scanned PDFs
- [ ] Notarized builds

Ideas and bug reports are welcome. [Open an issue](https://github.com/sachinth19/NightReader/issues/new/choose).

## Contributing

Pull requests are welcome! See [CONTRIBUTING.md](CONTRIBUTING.md) for how to build, test and submit changes.

## License

Night Reader is released under the [MIT License](LICENSE).
