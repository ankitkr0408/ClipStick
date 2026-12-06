import AppKit

@main
@MainActor
enum ClipStickApp {
    static func main() {
        if CommandLine.arguments.contains("--selftest") {
            exit(SelfTest.run())
        }
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), CommandLine.arguments.count > i + 1 {
            _ = NSApplication.shared
            exit(Snapshot.run(outputDir: CommandLine.arguments[i + 1]))
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)   // menu-bar only, no Dock icon
        app.run()
        withExtendedLifetime(delegate) {}
    }
}

/// The menu-bar icon and its menu.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private unowned let app: AppDelegate

    private let pauseItem = NSMenuItem()
    private let watchItem = NSMenuItem()
    private let ocrItem = NSMenuItem()
    private let autoCopyTextItem = NSMenuItem()
    private let showItem = NSMenuItem()
    private let screenshotItem = NSMenuItem()
    private let snapTextItem = NSMenuItem()
    private let recordItem = NSMenuItem()
    private let loginItem = NSMenuItem()
    private let autoUpdateItem = NSMenuItem()

    init(app: AppDelegate) {
        self.app = app
        super.init()

        let menu = NSMenu()
        menu.delegate = self

        showItem.action = #selector(show)
        showItem.target = self
        menu.addItem(showItem)

        screenshotItem.title = "Take Screenshot    ⌥S"
        screenshotItem.action = #selector(takeScreenshot)
        screenshotItem.target = self
        menu.addItem(screenshotItem)

        snapTextItem.title = "Snap Text (OCR)    ⌥T"
        snapTextItem.action = #selector(snapText)
        snapTextItem.target = self
        menu.addItem(snapTextItem)

        recordItem.action = #selector(toggleRecord)
        recordItem.target = self
        menu.addItem(recordItem)
        menu.addItem(.separator())

        for (mi, title, sel) in [
            (pauseItem, "Pause Capturing", #selector(togglePause)),
            (watchItem, "Import Screenshots from Folder", #selector(toggleWatch)),
            (ocrItem, "Recognise Text in Screenshots (OCR)", #selector(toggleOCR)),
            (autoCopyTextItem, "Auto-Copy Text from Screenshots", #selector(toggleAutoCopyText)),
            (loginItem, "Launch at Login", #selector(toggleLogin)),
        ] {
            mi.title = title
            mi.action = sel
            mi.target = self
            menu.addItem(mi)
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Open Data Folder", action: #selector(openData), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Clear History…", action: #selector(clearHistory), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Help & Troubleshooting…", action: #selector(openHelp), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Report an Issue / Feedback…", action: #selector(openIssues), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Check for Updates…", action: #selector(checkUpdates), keyEquivalent: "").target = self
        autoUpdateItem.title = "Check for Updates Automatically"
        autoUpdateItem.action = #selector(toggleAutoUpdate)
        autoUpdateItem.target = self
        menu.addItem(autoUpdateItem)
        menu.addItem(withTitle: "About ClipStick", action: #selector(openAbout), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit ClipStick", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        item.menu = menu
        item.button?.toolTip = "ClipStick"
        updateIcon()
    }

    func updateIcon() {
        let name = Preferences.capturePaused ? "pause.circle" : "doc.on.clipboard"
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "ClipStick")
        image?.isTemplate = true
        item.button?.image = image
    }

    func menuWillOpen(_ menu: NSMenu) {
        showItem.title = "Show ClipStick" + (app.hotkeyLabel.isEmpty ? "" : "    \(app.hotkeyLabel)")
        recordItem.title = app.isRecording ? "Stop Recording    ⌥R" : "Record Bug Clip…    ⌥R"
        pauseItem.state = Preferences.capturePaused ? .on : .off
        watchItem.state = Preferences.watchScreenshots ? .on : .off
        ocrItem.state = Preferences.ocrEnabled ? .on : .off
        autoCopyTextItem.state = Preferences.autoCopyScreenshotText ? .on : .off
        loginItem.state = app.launchAtLoginEnabled ? .on : .off
        autoUpdateItem.state = Preferences.autoCheckUpdates ? .on : .off
    }

    @objc private func takeScreenshot() { app.captureScreenshot() }
    @objc private func snapText() { app.snapText() }
    @objc private func toggleRecord() { app.toggleRecording() }
    @objc private func show() { app.showHUD() }
    @objc private func togglePause() { app.setPaused(!Preferences.capturePaused); updateIcon() }
    @objc private func toggleWatch() { app.setWatchScreenshots(!Preferences.watchScreenshots) }
    @objc private func toggleOCR() { Preferences.ocrEnabled.toggle() }
    @objc private func toggleAutoCopyText() { Preferences.autoCopyScreenshotText.toggle() }
    @objc private func toggleLogin() { app.setLaunchAtLogin(!app.launchAtLoginEnabled) }
    @objc private func checkUpdates() { app.checkForUpdates() }
    @objc private func toggleAutoUpdate() { Preferences.autoCheckUpdates.toggle() }
    @objc private func openData() { app.openDataFolder() }
    @objc private func clearHistory() { app.confirmClearHistory() }

    @objc private func openHelp() {
        if let url = URL(string: "https://github.com/ankitkr0408/ClipStick/blob/main/SUPPORT_GUIDE.md") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func openIssues() {
        if let url = URL(string: "https://github.com/ankitkr0408/ClipStick/issues") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func openAbout() {
        let alert = NSAlert()
        alert.messageText = "ClipStick v\(UpdateService.currentVersion)"
        alert.informativeText = "Lightweight, native macOS clipboard manager built for developers, designers, and thinkers.\n\n• 100% Offline & Local\n• Zero Tracking & Analytics\n• Open Source under MIT License\n\nGitHub: github.com/ankitkr0408/ClipStick"
        alert.alertStyle = .informational
        if let icon = NSApp.applicationIconImage ?? NSImage(named: "AppIcon") {
            alert.icon = icon
        }
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "View on GitHub")
        let response = alert.runModal()
        if response == .alertSecondButtonReturn {
            if let url = URL(string: "https://github.com/ankitkr0408/ClipStick") {
                NSWorkspace.shared.open(url)
            }
        }
    }
}
