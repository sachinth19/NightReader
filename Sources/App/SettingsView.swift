import SwiftUI

struct SettingsView: View {
    @AppStorage(Prefs.mode) private var mode: ReadingMode = .auto
    @AppStorage(Prefs.brightness) private var brightness = 0.0
    @AppStorage(Prefs.contrast) private var contrast = 1.0
    @AppStorage(NightSchedule.enabledKey) private var nightScheduleEnabled = false
    @AppStorage(NightSchedule.startKey) private var nightStart = NightSchedule.defaultStart
    @AppStorage(NightSchedule.endKey) private var nightEnd = NightSchedule.defaultEnd
    @AppStorage(Updater.autoCheckKey) private var autoCheckForUpdates = true
    @AppStorage(LinkPreview.enabledKey) private var hoverPreviews = true
    @AppStorage(HighlightSync.enabledKey) private var syncHighlights = false
    @ObservedObject private var updater = Updater.shared

    var body: some View {
        Form {
            Section("Pages") {
                Picker("Reading mode", selection: $mode) {
                    ForEach(ReadingMode.allCases) { Text($0.title).tag($0) }
                }
                LabeledContent("Brightness") {
                    Slider(value: $brightness, in: -0.3...0.3)
                }
                LabeledContent("Contrast") {
                    Slider(value: $contrast, in: 0.6...1.4)
                }
                Button("Reset Brightness and Contrast") {
                    brightness = 0
                    contrast = 1
                }
                .disabled(brightness == 0 && contrast == 1)
            }

            Section("Night schedule") {
                Toggle("Use dark pages at night", isOn: $nightScheduleEnabled)
                Picker("From", selection: $nightStart) {
                    ForEach(0..<24, id: \.self) { Text(NightSchedule.hourLabel($0)).tag($0) }
                }
                .disabled(!nightScheduleEnabled)
                Picker("Until", selection: $nightEnd) {
                    ForEach(0..<24, id: \.self) { Text(NightSchedule.hourLabel($0)).tag($0) }
                }
                .disabled(!nightScheduleEnabled)
                Text("Applies when the reading mode is Match System.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Links and citations") {
                Toggle("Preview links, citations and figures on hover", isOn: $hoverPreviews)
                Text("Hover over a reference like [12], “Figure 3”, “Theorem 2.1” or “(3.4)” to see it without leaving the page. Click the preview to go there, or Pin to keep it in a floating window.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Highlights") {
                Toggle("Keep highlights in a Markdown file next to each PDF", isOn: $syncHighlights)
                Text("Each time you save, “Paper.pdf” gets a “Paper.highlights.md” beside it with every highlight and note, ready for Obsidian, Notion or any text editor.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Updates") {
                Toggle("Check for updates automatically", isOn: $autoCheckForUpdates)
                LabeledContent("Version \(AppVersion.current)") {
                    Button(updater.isChecking ? "Checking…" : "Check Now") {
                        updater.check(userInitiated: true)
                    }
                    .disabled(updater.isChecking || updater.isInstalling)
                }
                if let lastChecked = updater.lastChecked {
                    Text("Last checked \(lastChecked.formatted(.relative(presentation: .named))).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Signature") {
                Button("Delete Saved Signature") { SignatureStore.clear() }
            }

            Text("⇧⌘D toggles dark pages in any window. The app theme is under View → Theme.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
        .frame(width: 460)
    }
}
