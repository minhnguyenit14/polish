import AppKit
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private let controller = PolishController()
    private let translateController = TranslateController()
    private var hotKey: GlobalHotKey?
    private var translateHotKey: GlobalHotKey?
    private var launchAtLoginItem: NSMenuItem?
    private var polishMenuItem: NSMenuItem?
    private var translateMenuItem: NSMenuItem?
    private var shortcutMenuItem: NSMenuItem?
    private var translateShortcutMenuItem: NSMenuItem?
    private var shortcut = Shortcut.load(.polish)
    private var translateShortcut = Shortcut.load(.translate)
    private let shortcutSettings = ShortcutSettingsWindowController(role: .polish)
    private let translateShortcutSettings = ShortcutSettingsWindowController(role: .translate)
    private let toneSettings = ToneSettingsWindowController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        installEditMenu()

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "text.badge.checkmark", accessibilityDescription: "Polish")
        item.button?.image?.isTemplate = true
        statusItem = item

        let menu = NSMenu()
        let clipboard = NSMenuItem(title: "Polish Clipboard", action: #selector(polishClipboard), keyEquivalent: "")
        clipboard.target = self
        polishMenuItem = clipboard
        menu.addItem(clipboard)

        let translateClipboard = NSMenuItem(title: "Translate Clipboard", action: #selector(translateClipboardAction), keyEquivalent: "")
        translateClipboard.target = self
        translateMenuItem = translateClipboard
        menu.addItem(translateClipboard)

        let changeShortcut = NSMenuItem(title: "Change Shortcut…", action: #selector(openShortcutSettings), keyEquivalent: "")
        changeShortcut.target = self
        shortcutMenuItem = changeShortcut
        menu.addItem(changeShortcut)

        let changeTranslateShortcut = NSMenuItem(title: "Change Translate Shortcut…", action: #selector(openTranslateShortcutSettings), keyEquivalent: "")
        changeTranslateShortcut.target = self
        translateShortcutMenuItem = changeTranslateShortcut
        menu.addItem(changeTranslateShortcut)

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
        shortcutSettings.reservedShortcut = { [weak self] in self?.translateShortcut }
        shortcutSettings.reservedAction = "translate text"
        shortcutSettings.onChange = { [weak self] newShortcut in
            self?.changeShortcut(to: newShortcut) ?? false
        }
        shortcutSettings.onRecordingChanged = { [weak self] recording in
            self?.setHotKeysPaused(recording)
        }

        translateShortcutSettings.currentShortcut = { [weak self] in self?.translateShortcut ?? .translateDefault }
        translateShortcutSettings.reservedShortcut = { [weak self] in self?.shortcut }
        translateShortcutSettings.reservedAction = "polish text"
        translateShortcutSettings.onChange = { [weak self] newShortcut in
            self?.changeTranslateShortcut(to: newShortcut) ?? false
        }
        translateShortcutSettings.onRecordingChanged = { [weak self] recording in
            self?.setHotKeysPaused(recording)
        }

        if shortcut.matches(translateShortcut), !shortcut.matches(.translateDefault) {
            translateShortcut = .translateDefault
            translateShortcut.save(.translate)
        }

        if !registerShortcut(shortcut), shortcut != .default {
            shortcut = .default
            shortcut.save(.polish)
            registerShortcut(shortcut)
        }
        if !translateShortcut.matches(shortcut) {
            if !registerTranslateShortcut(translateShortcut), translateShortcut != .translateDefault,
               !Shortcut.translateDefault.matches(shortcut) {
                translateShortcut = .translateDefault
                translateShortcut.save(.translate)
                registerTranslateShortcut(translateShortcut)
            }
        }
        updateShortcutDisplay()
        controller.shortcutDisplay = { [weak self] in self?.shortcut.display ?? Shortcut.default.display }
        translateController.shortcutDisplay = { [weak self] in self?.translateShortcut.display ?? Shortcut.translateDefault.display }

        NSApp.servicesProvider = self
        NSUpdateDynamicServices()

        controller.prewarm()
    }

    /// Accessory apps have no menu bar, but text fields still need Edit shortcuts such as ⌘A, ⌘C, and ⌘V.
    private func installEditMenu() {
        let mainMenu = NSMenu()
        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)
        NSApp.mainMenu = mainMenu
    }

    private func setHotKeysPaused(_ paused: Bool) {
        if paused {
            hotKey?.unregister()
            hotKey = nil
            translateHotKey?.unregister()
            translateHotKey = nil
        } else {
            if hotKey == nil {
                registerShortcut(shortcut)
            }
            if translateHotKey == nil, !translateShortcut.matches(shortcut) {
                registerTranslateShortcut(translateShortcut)
            }
        }
    }

    @discardableResult
    private func registerShortcut(_ shortcut: Shortcut) -> Bool {
        hotKey?.unregister()
        hotKey = GlobalHotKey(keyCode: shortcut.keyCode, modifiers: shortcut.modifiers) { [weak self] in
            self?.polishClipboard()
        }
        return hotKey != nil
    }

    @discardableResult
    private func registerTranslateShortcut(_ shortcut: Shortcut) -> Bool {
        translateHotKey?.unregister()
        translateHotKey = GlobalHotKey(keyCode: shortcut.keyCode, modifiers: shortcut.modifiers) { [weak self] in
            self?.translateClipboardAction()
        }
        return translateHotKey != nil
    }

    private func changeShortcut(to newShortcut: Shortcut) -> Bool {
        if newShortcut.matches(translateShortcut) { return false }
        let previous = shortcut
        guard registerShortcut(newShortcut) else {
            registerShortcut(previous)
            return false
        }
        shortcut = newShortcut
        shortcut.save(.polish)
        updateShortcutDisplay()
        return true
    }

    private func changeTranslateShortcut(to newShortcut: Shortcut) -> Bool {
        if newShortcut.matches(shortcut) { return false }
        let previous = translateShortcut
        guard registerTranslateShortcut(newShortcut) else {
            registerTranslateShortcut(previous)
            return false
        }
        translateShortcut = newShortcut
        translateShortcut.save(.translate)
        updateShortcutDisplay()
        return true
    }

    private func updateShortcutDisplay() {
        statusItem?.button?.toolTip = "Polish — ⌘C then \(shortcut.display) to polish, \(translateShortcut.display) to translate"
        shortcutMenuItem?.title = "Change Shortcut (\(shortcut.display))…"
        translateShortcutMenuItem?.title = "Change Translate Shortcut (\(translateShortcut.display))…"

        applyMenuShortcut(polishMenuItem, shortcut: shortcut, title: "Polish Clipboard")
        applyMenuShortcut(translateMenuItem, shortcut: translateShortcut, title: "Translate Clipboard")
    }

    private func applyMenuShortcut(_ item: NSMenuItem?, shortcut: Shortcut, title: String) {
        if shortcut.keyLabel.count == 1 {
            item?.keyEquivalent = shortcut.keyLabel.lowercased()
            item?.keyEquivalentModifierMask = shortcut.menuModifierMask
            item?.title = title
        } else {
            item?.keyEquivalent = ""
            item?.title = "\(title) (\(shortcut.display))"
        }
    }

    @objc private func openToneSettings() {
        toneSettings.show()
    }

    @objc private func openShortcutSettings() {
        shortcutSettings.show()
    }

    @objc private func openTranslateShortcutSettings() {
        translateShortcutSettings.show()
    }

    @objc private func polishClipboard() {
        translateController.hide()
        controller.polishClipboard()
    }

    @objc private func translateClipboardAction() {
        controller.hide()
        translateController.translateClipboard()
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
        translateController.hide()
        controller.polish(text: text)
    }

    /// macOS Services menu: right-click selected text › Services › Translate Text.
    @objc func translateText(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        guard let text = pasteboard.string(forType: .string),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            error.pointee = "Select some text to translate." as NSString
            return
        }
        controller.hide()
        translateController.translate(text: text)
    }
}
