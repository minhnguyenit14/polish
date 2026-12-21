import AppKit
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private let controller = PolishController()
    private var hotKey: GlobalHotKey?
    private var launchAtLoginItem: NSMenuItem?
    private var polishMenuItem: NSMenuItem?
    private var shortcutMenuItem: NSMenuItem?
    private var shortcut = Shortcut.load()
    private let shortcutSettings = ShortcutSettingsWindowController()
    private let toneSettings = ToneSettingsWindowController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "text.badge.checkmark", accessibilityDescription: "Polish")
        item.button?.image?.isTemplate = true
        statusItem = item

        let menu = NSMenu()
        let clipboard = NSMenuItem(title: "Polish Clipboard", action: #selector(polishClipboard), keyEquivalent: "")
        clipboard.target = self
        polishMenuItem = clipboard
        menu.addItem(clipboard)

        let changeShortcut = NSMenuItem(title: "Change Shortcut…", action: #selector(openShortcutSettings), keyEquivalent: "")
        changeShortcut.target = self
        shortcutMenuItem = changeShortcut
        menu.addItem(changeShortcut)

        let tones = NSMenuItem(title: "Tones…", action: #selector(openToneSettings), keyEquivalent: "")
        tones.target = self
        menu.addItem(tones)

        menu.addItem(.separator())

        let login = NSMenuItem(title: "Launch at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        launchAtLoginItem = login
        menu.addItem(login)

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Polish", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
        item.menu = menu

        shortcutSettings.currentShortcut = { [weak self] in self?.shortcut ?? .default }
        shortcutSettings.onChange = { [weak self] newShortcut in
            self?.changeShortcut(to: newShortcut) ?? false
        }
        shortcutSettings.onRecordingChanged = { [weak self] recording in
            guard let self else { return }
            // Pause the current shortcut while recording so pressing it records it instead of opening Polish.
            if recording {
                self.hotKey?.unregister()
                self.hotKey = nil
            } else if self.hotKey == nil {
                self.registerShortcut(self.shortcut)
            }
        }

        if !registerShortcut(shortcut), shortcut != .default {
            shortcut = .default
            shortcut.save()
            registerShortcut(shortcut)
        }
        updateShortcutDisplay()
        controller.shortcutDisplay = { [weak self] in self?.shortcut.display ?? Shortcut.default.display }

        NSApp.servicesProvider = self
        NSUpdateDynamicServices()

        controller.prewarm()
    }

    @discardableResult
    private func registerShortcut(_ shortcut: Shortcut) -> Bool {
        hotKey?.unregister()
        hotKey = GlobalHotKey(keyCode: shortcut.keyCode, modifiers: shortcut.modifiers) { [weak self] in
            self?.controller.polishClipboard()
        }
        return hotKey != nil
    }

    private func changeShortcut(to newShortcut: Shortcut) -> Bool {
        let previous = shortcut
        guard registerShortcut(newShortcut) else {
            registerShortcut(previous)
            return false
        }
        shortcut = newShortcut
        shortcut.save()
        updateShortcutDisplay()
        return true
    }

    private func updateShortcutDisplay() {
        statusItem?.button?.toolTip = "Polish — copy text with ⌘C, then press \(shortcut.display)"
        shortcutMenuItem?.title = "Change Shortcut (\(shortcut.display))…"

        if shortcut.keyLabel.count == 1 {
            polishMenuItem?.keyEquivalent = shortcut.keyLabel.lowercased()
            polishMenuItem?.keyEquivalentModifierMask = shortcut.menuModifierMask
        } else {
            polishMenuItem?.keyEquivalent = ""
        }
        polishMenuItem?.title = shortcut.keyLabel.count == 1 ? "Polish Clipboard" : "Polish Clipboard (\(shortcut.display))"
    }

    @objc private func openToneSettings() {
        toneSettings.show()
    }

    @objc private func openShortcutSettings() {
        shortcutSettings.show()
    }

    @objc private func polishClipboard() {
        controller.polishClipboard()
    }

    @objc private func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            controller.showMessage("Could not change Launch at Login: \(error.localizedDescription)")
        }
        launchAtLoginItem?.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    /// macOS Services menu: right-click selected text › Services › Polish Text.
    /// macOS passes the selected text here, so this needs no Accessibility permission.
    @objc func polishText(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        guard let text = pasteboard.string(forType: .string),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            error.pointee = "Select some text to polish." as NSString
            return
        }
        controller.polish(text: text)
    }
}
