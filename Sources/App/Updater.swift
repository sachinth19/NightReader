import AppKit
import CryptoKit

/// Updates Night Reader from its GitHub Releases: checks the latest release, downloads
/// NightReader.zip, verifies it, swaps the app bundle in place and relaunches.
final class Updater: NSObject, ObservableObject {
    static let shared = Updater()

    static let autoCheckKey = "autoCheckForUpdates"
    static let lastCheckKey = "lastUpdateCheck"
    static let skippedKey = "skippedUpdateVersion"

    @Published private(set) var isChecking = false
    @Published private(set) var isInstalling = false
    @Published private(set) var lastChecked = UserDefaults.standard.object(forKey: Updater.lastCheckKey) as? Date

    private let latestReleaseAPI = URL(string: "https://api.github.com/repos/sachinth19/NightReader/releases/latest")!
    private let checkInterval: TimeInterval = 20 * 60 * 60
    private var progressPanel: UpdateProgressPanel?
    private var downloadTask: URLSessionDownloadTask?
    private var progressObservation: NSKeyValueObservation?

    static var autoCheckEnabled: Bool {
        UserDefaults.standard.object(forKey: autoCheckKey) as? Bool ?? true
    }

    // MARK: Checking

    func checkInBackgroundIfDue() {
        guard Self.autoCheckEnabled else { return }
        if let lastChecked, Date().timeIntervalSince(lastChecked) < checkInterval { return }
        check(userInitiated: false)
    }

    func check(userInitiated: Bool) {
        guard !isChecking, !isInstalling else { return }
        isChecking = true

        var request = URLRequest(url: latestReleaseAPI, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("NightReader/\(AppVersion.current)", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            DispatchQueue.main.async {
                self?.handleCheck(data: data, status: status, error: error, userInitiated: userInitiated)
            }
        }.resume()
    }

    private func handleCheck(data: Data?, status: Int, error: Error?, userInitiated: Bool) {
        isChecking = false

        guard error == nil, status == 200, let data,
              let release = try? JSONDecoder().decode(ReleaseInfo.self, from: data) else {
            if userInitiated {
                let reason: String
                if let error {
                    reason = error.localizedDescription
                } else if status == 404 {
                    reason = "No releases have been published yet."
                } else if status == 403 {
                    reason = "GitHub is limiting requests right now. Try again in an hour."
                } else {
                    reason = "GitHub didn't respond as expected (status \(status)). Try again later."
                }
                showMessage("Couldn't Check for Updates", reason)
            }
            return
        }

        let now = Date()
        lastChecked = now
        UserDefaults.standard.set(now, forKey: Self.lastCheckKey)

        guard AppVersion.isNewer(release.version, than: AppVersion.current) else {
            if userInitiated {
                showMessage("You're Up to Date", "Night Reader \(AppVersion.current) is the latest version.")
            }
            return
        }
        if !userInitiated, UserDefaults.standard.string(forKey: Self.skippedKey) == release.version { return }
        offer(release)
    }

    private func offer(_ release: ReleaseInfo) {
        let alert = NSAlert()
        alert.messageText = "Night Reader \(release.version) Is Available"
        alert.informativeText = "You have version \(AppVersion.current). Night Reader will download the update, replace itself and relaunch. Open documents with unsaved changes will ask to be saved first."
        alert.accessoryView = Self.notesView(release.body ?? "")
        alert.addButton(withTitle: "Install and Relaunch")
        alert.addButton(withTitle: "Later")
        alert.addButton(withTitle: "Skip This Version")

        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            install(release)
        case .alertThirdButtonReturn:
            UserDefaults.standard.set(release.version, forKey: Self.skippedKey)
        default:
            break
        }
    }

    // MARK: Installing

    private func install(_ release: ReleaseInfo) {
        guard let asset = release.zipAsset else {
            NSWorkspace.shared.open(release.htmlURL)
            return
        }

        let appURL = Bundle.main.bundleURL
        let fm = FileManager.default
        guard fm.isWritableFile(atPath: appURL.deletingLastPathComponent().path),
              fm.isWritableFile(atPath: appURL.path) else {
            failed("Night Reader doesn't have permission to replace itself in \(appURL.deletingLastPathComponent().path).",
                   release: release)
            return
        }

        isInstalling = true
        let panel = UpdateProgressPanel(message: "Downloading Night Reader \(release.version)…") { [weak self] in
            self?.downloadTask?.cancel()
        }
        progressPanel = panel
        panel.show()

        let task = URLSession.shared.downloadTask(with: asset.browserDownloadURL) { [weak self] location, response, error in
            // The temporary file is deleted when this handler returns, so keep it first.
            var kept: URL?
            if let location {
                let destination = FileManager.default.temporaryDirectory
                    .appendingPathComponent("NightReader-\(UUID().uuidString).zip")
                if (try? FileManager.default.moveItem(at: location, to: destination)) != nil { kept = destination }
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            DispatchQueue.main.async {
                self?.downloadFinished(kept, status: status, error: error, release: release, asset: asset)
            }
        }
        progressObservation = task.progress.observe(\.fractionCompleted) { [weak panel] progress, _ in
            let fraction = progress.fractionCompleted
            DispatchQueue.main.async { panel?.setProgress(fraction) }
        }
        downloadTask = task
        task.resume()
    }

    private func downloadFinished(_ zip: URL?, status: Int, error: Error?,
                                  release: ReleaseInfo, asset: ReleaseInfo.Asset) {
        progressObservation = nil
        downloadTask = nil

        if let urlError = error as? URLError, urlError.code == .cancelled {
            finishInstalling()
            return
        }
        guard error == nil, status == 200, let zip else {
            finishInstalling()
            failed(error?.localizedDescription ?? "The download failed (status \(status)).", release: release)
            return
        }

        progressPanel?.setWorking("Checking and unpacking the update…")
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try UpdateInstaller.prepare(zip: zip, expectedDigest: asset.digest) }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                switch result {
                case .success(let newApp):
                    self.relaunch(into: newApp, release: release)
                case .failure(let error):
                    self.finishInstalling()
                    self.failed(error.localizedDescription, release: release)
                }
            }
        }
    }

    private func relaunch(into newApp: URL, release: ReleaseInfo) {
        let current = Bundle.main.bundleURL.path
        let backup = FileManager.default.temporaryDirectory
            .appendingPathComponent("NightReader-previous-\(UUID().uuidString).app").path

        // Runs after Night Reader quits: swap the bundles, restore the old one if the swap fails, reopen.
        let script = """
        while /bin/kill -0 "$1" 2>/dev/null; do /bin/sleep 0.3; done
        if /bin/mv "$2" "$4"; then
          if /bin/mv "$3" "$2"; then /bin/rm -rf "$4"; else /bin/mv "$4" "$2"; fi
        fi
        /usr/bin/open "$2"
        """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script, "night-reader-update",
                             String(ProcessInfo.processInfo.processIdentifier), current, newApp.path, backup]
        do {
            try process.run()
        } catch {
            finishInstalling()
            failed(error.localizedDescription, release: release)
            return
        }

        progressPanel?.setWorking("Relaunching…")
        NSApp.terminate(nil)
        // If quitting was cancelled (for example, to keep an unsaved document open),
        // the update is applied the next time Night Reader quits.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.finishInstalling() }
    }

    private func finishInstalling() {
        progressPanel?.close()
        progressPanel = nil
        isInstalling = false
    }

    // MARK: Messages

    private func failed(_ reason: String, release: ReleaseInfo) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "The Update Couldn't Be Installed"
        alert.informativeText = "\(reason)\n\nYou can download Night Reader \(release.version) from its release page instead."
        alert.addButton(withTitle: "Open Release Page")
        alert.addButton(withTitle: "Close")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(release.htmlURL) }
    }

    private func showMessage(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private static func notesView(_ markdown: String) -> NSView {
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 440, height: 220))
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.drawsBackground = false

        let text = NSTextView(frame: NSRect(x: 0, y: 0, width: scroll.contentSize.width, height: 220))
        text.isEditable = false
        text.isSelectable = true
        text.drawsBackground = false
        text.textContainerInset = NSSize(width: 6, height: 8)
        text.minSize = .zero
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        text.isVerticallyResizable = true
        text.isHorizontallyResizable = false
        text.autoresizingMask = [.width]
        text.textContainer?.widthTracksTextView = true
        text.textStorage?.setAttributedString(formattedNotes(markdown))

        scroll.documentView = text
        return scroll
    }

    /// Release notes are Markdown; show headings in bold and list items with bullets.
    private static func formattedNotes(_ markdown: String) -> NSAttributedString {
        let body: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12),
                                                   .foregroundColor: NSColor.labelColor]
        let heading: [NSAttributedString.Key: Any] = [.font: NSFont.boldSystemFont(ofSize: 12.5),
                                                      .foregroundColor: NSColor.labelColor]
        let output = NSMutableAttributedString()

        for raw in markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            var line = raw.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
            var attributes = body
            if line.hasPrefix("#") {
                line = String(line.drop { $0 == "#" || $0 == " " })
                attributes = heading
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                line = "•  " + line.dropFirst(2)
            }
            output.append(NSAttributedString(string: line + "\n", attributes: attributes))
        }

        let trimmed = output.string.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? NSAttributedString(string: "No release notes.", attributes: body) : output
    }
}

// MARK: - Release data

struct ReleaseInfo: Decodable {
    struct Asset: Decodable {
        let name: String
        let browserDownloadURL: URL
        let digest: String?

        enum CodingKeys: String, CodingKey {
            case name, digest
            case browserDownloadURL = "browser_download_url"
        }
    }

    let tagName: String
    let body: String?
    let htmlURL: URL
    let assets: [Asset]

    enum CodingKeys: String, CodingKey {
        case body, assets
        case tagName = "tag_name"
        case htmlURL = "html_url"
    }

    var version: String {
        tagName.hasPrefix("v") ? String(tagName.dropFirst()) : tagName
    }

    var zipAsset: Asset? {
        assets.first { $0.name == "NightReader.zip" } ?? assets.first { $0.name.lowercased().hasSuffix(".zip") }
    }
}

enum AppVersion {
    static var current: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    /// Compares dotted version numbers, so 1.10.0 is newer than 1.9.2.
    static func isNewer(_ candidate: String, than installed: String) -> Bool {
        let a = numbers(candidate)
        let b = numbers(installed)
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    private static func numbers(_ version: String) -> [Int] {
        version.split(separator: ".").map { part in
            Int(String(part.prefix { character in character.isNumber })) ?? 0
        }
    }
}

// MARK: - Verifying and unpacking

enum UpdateError: LocalizedError {
    case digestMismatch
    case missingApp
    case wrongApp
    case invalidSignature
    case toolFailed(String)

    var errorDescription: String? {
        switch self {
        case .digestMismatch: return "The download doesn't match the checksum GitHub published for it."
        case .missingApp: return "The download doesn't contain Night Reader."
        case .wrongApp: return "The download contains a different app."
        case .invalidSignature: return "The downloaded app's code signature is damaged."
        case .toolFailed(let tool): return "Unpacking the update failed (\(tool))."
        }
    }
}

enum UpdateInstaller {
    static func prepare(zip: URL, expectedDigest: String?) throws -> URL {
        defer { try? FileManager.default.removeItem(at: zip) }

        if let expected = expectedDigest?.lowercased(), expected.hasPrefix("sha256:") {
            let data = try Data(contentsOf: zip, options: .mappedIfSafe)
            let actual = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard actual == String(expected.dropFirst("sha256:".count)) else { throw UpdateError.digestMismatch }
        }

        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("NightReader-update-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try run("/usr/bin/ditto", ["-x", "-k", zip.path, folder.path])

        let items = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        guard let app = items.first(where: { $0.pathExtension == "app" }) else { throw UpdateError.missingApp }
        guard Bundle(url: app)?.bundleIdentifier == Bundle.main.bundleIdentifier else { throw UpdateError.wrongApp }
        do {
            try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path])
        } catch {
            throw UpdateError.invalidSignature
        }
        try? run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", app.path])
        return app
    }

    private static func run(_ tool: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw UpdateError.toolFailed((tool as NSString).lastPathComponent)
        }
    }
}

// MARK: - Progress window

final class UpdateProgressPanel: NSObject {
    private let panel: NSPanel
    private let label = NSTextField(labelWithString: "")
    private let bar = NSProgressIndicator()
    private let cancelButton = NSButton(title: "Cancel", target: nil, action: nil)
    private let onCancel: () -> Void

    init(title: String = "Updating Night Reader", message: String, onCancel: @escaping () -> Void) {
        self.onCancel = onCancel
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 380, height: 120),
                        styleMask: [.titled], backing: .buffered, defer: false)
        super.init()

        panel.title = title
        panel.isReleasedWhenClosed = false
        panel.level = .floating

        label.stringValue = message
        bar.style = .bar
        bar.isIndeterminate = false
        bar.minValue = 0
        bar.maxValue = 1
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed)
        cancelButton.keyEquivalent = "\u{1b}"

        let stack = NSStackView(views: [label, bar, cancelButton])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 20, bottom: 16, right: 20)
        bar.widthAnchor.constraint(equalToConstant: 340).isActive = true
        panel.contentView = stack
    }

    func show() {
        panel.center()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func setProgress(_ fraction: Double) {
        bar.doubleValue = fraction
    }

    func setMessage(_ message: String) {
        label.stringValue = message
    }

    func setWorking(_ message: String) {
        label.stringValue = message
        cancelButton.isEnabled = false
        bar.isIndeterminate = true
        bar.startAnimation(nil)
    }

    func close() {
        bar.stopAnimation(nil)
        panel.close()
    }

    @objc private func cancelPressed() {
        onCancel()
    }
}
