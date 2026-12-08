import SwiftUI
import UniformTypeIdentifiers

struct LibraryHomeView: View {
    @AppStorage(Prefs.mode) private var mode: ReadingMode = .auto
    @State private var isDropTargeted = false
    @State private var isHovering = false

    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 40)

            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 112, height: 112)
                .shadow(color: .black.opacity(0.25), radius: 10, y: 4)

            Text("Night Reader")
                .font(.system(size: 32, weight: .bold, design: .rounded))
                .padding(.top, 12)
            Text("Version \(version)")
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.top, 2)

            Button(action: PDFOpener.showOpenPanel) {
                VStack(spacing: 10) {
                    Image(systemName: "plus")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 56, height: 56)
                        .background(Circle().fill(Color.accentColor))
                        .scaleEffect(isHovering || isDropTargeted ? 1.08 : 1)
                    Text(isDropTargeted ? "Release to Open" : "Open a PDF")
                        .font(.headline)
                    Text("or drop a file here")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: 380)
                .frame(height: 180)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.accentColor.opacity(isDropTargeted ? 0.16 : (isHovering ? 0.08 : 0.04)))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [7, 5]))
                        .foregroundStyle(Color.accentColor.opacity(isDropTargeted ? 0.9 : 0.45))
                )
                .contentShape(RoundedRectangle(cornerRadius: 16))
            }
            .buttonStyle(.plain)
            .onHover { isHovering = $0 }
            .animation(.easeOut(duration: 0.15), value: isHovering)
            .animation(.easeOut(duration: 0.15), value: isDropTargeted)
            .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                FileDrop.pdfURLs(from: providers) { $0.forEach(PDFOpener.open) }
            }
            .help("Choose a PDF in Finder")
            .padding(.top, 30)

            HStack(spacing: 8) {
                Image(systemName: "moon.stars")
                    .foregroundStyle(.secondary)
                Picker("Reading Mode", selection: $mode) {
                    ForEach(ReadingMode.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
            }
            .padding(.top, 20)

            Spacer(minLength: 24)

            Text("⌘O Open   ·   ⇧⌘D Toggle Dark Mode   ·   ⇧⌘L Library   ·   ⌘, Settings")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .padding(.bottom, 18)
        }
        .padding(.horizontal, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
