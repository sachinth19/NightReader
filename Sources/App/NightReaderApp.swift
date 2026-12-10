import SwiftUI

@main
struct NightReaderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Window("Library", id: LibraryWindow.id) {
            LibraryView()
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1100, height: 680)
        .defaultPosition(.center)
        .commands { AppCommands() }

        Settings {
            SettingsView()
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var closeObserver: NSObjectProtocol?
    private var defaultsObserver: NSObjectProtocol?

    func applicationWillFinishLaunching(_ notification: Notification) {
        AppTheme.applyCurrent()
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { _ in
            AppTheme.applyCurrent()
        }
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
        false
    }

    @objc func newWindowForTab(_ sender: Any?) {
        NSDocumentController.shared.openDocument(sender)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        urls.filter { $0.pathExtension.lowercased() == "pdf" }.forEach(PDFOpener.open)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { LibraryWindow.show() }
        return true
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
            Updater.shared.checkInBackgroundIfDue()
        }

        closeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: nil, queue: .main
        ) { note in
            guard let closing = note.object as? NSWindow,
                  closing !== LibraryWindow.window,
                  !(closing is NSPanel) else { return }

            if let url = (closing.windowController?.document as? NSDocument)?.fileURL {
                RecentlyClosed.remember(url)
            }

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                let hasVisibleWindow = NSApp.windows.contains {
                    $0.isVisible && !($0 is NSPanel) && $0.styleMask.contains(.titled)
                }
                if NSDocumentController.shared.documents.isEmpty && !hasVisibleWindow {
                    LibraryWindow.show()
                }
            }
        }
    }
}
