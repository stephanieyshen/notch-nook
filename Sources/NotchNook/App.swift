import AppKit

@main
enum NotchNookApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        // Menu-bar style app: no Dock icon, never steals focus.
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: NotchController?
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let controller = NotchController()
        controller.start()
        self.controller = controller

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.controller?.reposition() }
        }

        setUpStatusItem()
    }

    /// A small menu-bar icon so there is always a way to quit.
    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "music.note", accessibilityDescription: "Notch Nook")
        let menu = NSMenu()
        for (title, action) in [
            ("Edit Moods & Settings…", #selector(editSettings)),
            ("Reload Settings", #selector(reloadSettings)),
            ("Refresh Weather", #selector(refreshWeather)),
        ] {
            menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Notch Nook", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }

    /// Opens config.json (moods, playlists, fallback location, focus length) in the default editor.
    @objc private func editSettings() { controller?.nook.openConfig() }
    @objc private func reloadSettings() { controller?.nook.reloadConfig() }
    @objc private func refreshWeather() { controller?.weather.refresh() }
}
