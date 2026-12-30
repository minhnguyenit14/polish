import AppKit
import Carbon

enum ShortcutRole: String {
    case polish
    case translate

    var `default`: Shortcut {
        switch self {
        case .polish:
            Shortcut(keyCode: UInt32(kVK_ANSI_P), modifiers: UInt32(controlKey | optionKey), keyLabel: "P")
        case .translate:
            Shortcut(keyCode: UInt32(kVK_ANSI_T), modifiers: UInt32(controlKey | optionKey), keyLabel: "T")
        }
    }

    /// Polish keeps the original keys so an existing shortcut is preserved.
    var keyPrefix: String {
        switch self {
        case .polish: "shortcut"
        case .translate: "translate.shortcut"
        }
    }

    var windowTitle: String {
        switch self {
        case .polish: "Polish Shortcut"
        case .translate: "Translate Shortcut"
        }
    }

    var prompt: String {
        switch self {
        case .polish: "Shortcut to polish the copied text"
        case .translate: "Shortcut to translate the copied text"
        }
    }
}

struct Shortcut: Equatable {
    var keyCode: UInt32
    /// Carbon modifier flags: cmdKey, optionKey, controlKey, shiftKey.
    var modifiers: UInt32
    var keyLabel: String

    static let `default` = ShortcutRole.polish.default
    static let translateDefault = ShortcutRole.translate.default

    static func load(_ role: ShortcutRole = .polish) -> Shortcut {
        let defaults = UserDefaults.standard
        let keyCodeKey = "\(role.keyPrefix).keyCode"
        let modifiersKey = "\(role.keyPrefix).modifiers"
        let labelKey = "\(role.keyPrefix).keyLabel"
        guard defaults.object(forKey: keyCodeKey) != nil,
              let label = defaults.string(forKey: labelKey) else {
            return role.default
        }
        return Shortcut(
            keyCode: UInt32(defaults.integer(forKey: keyCodeKey)),
            modifiers: UInt32(defaults.integer(forKey: modifiersKey)),
            keyLabel: label
        )
    }

    func save(_ role: ShortcutRole = .polish) {
        let defaults = UserDefaults.standard
        defaults.set(Int(keyCode), forKey: "\(role.keyPrefix).keyCode")
        defaults.set(Int(modifiers), forKey: "\(role.keyPrefix).modifiers")
        defaults.set(keyLabel, forKey: "\(role.keyPrefix).keyLabel")
    }

    func matches(_ other: Shortcut) -> Bool {
        keyCode == other.keyCode && modifiers == other.modifiers
    }

    var display: String {
        var result = ""
        if modifiers & UInt32(controlKey) != 0 { result += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { result += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { result += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { result += "⌘" }
        return result + keyLabel
    }

    var menuModifierMask: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if modifiers & UInt32(controlKey) != 0 { flags.insert(.control) }
        if modifiers & UInt32(optionKey) != 0 { flags.insert(.option) }
        if modifiers & UInt32(shiftKey) != 0 { flags.insert(.shift) }
        if modifiers & UInt32(cmdKey) != 0 { flags.insert(.command) }
        return flags
    }

    var isFunctionKey: Bool {
        Self.functionKeys[keyCode] != nil
    }

    /// Builds a shortcut from a key press. Returns nil for keys that cannot be used.
    static func from(event: NSEvent) -> Shortcut? {
        let keyCode = UInt32(event.keyCode)
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var modifiers: UInt32 = 0
        if flags.contains(.control) { modifiers |= UInt32(controlKey) }
        if flags.contains(.option) { modifiers |= UInt32(optionKey) }
        if flags.contains(.shift) { modifiers |= UInt32(shiftKey) }
        if flags.contains(.command) { modifiers |= UInt32(cmdKey) }

        let label: String
        if let special = specialKeys[keyCode] {
            label = special
        } else if let characters = event.charactersIgnoringModifiers?.uppercased(),
                  let first = characters.first,
                  !first.isWhitespace || keyCode == UInt32(kVK_Space),
                  first.unicodeScalars.allSatisfy({ $0.value >= 0x20 && $0.value < 0xF700 }) {
            label = keyCode == UInt32(kVK_Space) ? "Space" : String(first)
        } else {
            return nil
        }
        return Shortcut(keyCode: keyCode, modifiers: modifiers, keyLabel: label)
    }

    private static let functionKeys: [UInt32: String] = [
        UInt32(kVK_F1): "F1", UInt32(kVK_F2): "F2", UInt32(kVK_F3): "F3", UInt32(kVK_F4): "F4",
        UInt32(kVK_F5): "F5", UInt32(kVK_F6): "F6", UInt32(kVK_F7): "F7", UInt32(kVK_F8): "F8",
        UInt32(kVK_F9): "F9", UInt32(kVK_F10): "F10", UInt32(kVK_F11): "F11", UInt32(kVK_F12): "F12",
        UInt32(kVK_F13): "F13", UInt32(kVK_F14): "F14", UInt32(kVK_F15): "F15", UInt32(kVK_F16): "F16",
        UInt32(kVK_F17): "F17", UInt32(kVK_F18): "F18", UInt32(kVK_F19): "F19", UInt32(kVK_F20): "F20",
    ]

    private static let specialKeys: [UInt32: String] = functionKeys.merging([
        UInt32(kVK_Space): "Space",
        UInt32(kVK_Return): "↩",
        UInt32(kVK_Tab): "⇥",
        UInt32(kVK_Delete): "⌫",
        UInt32(kVK_ForwardDelete): "⌦",
        UInt32(kVK_LeftArrow): "←",
        UInt32(kVK_RightArrow): "→",
        UInt32(kVK_UpArrow): "↑",
        UInt32(kVK_DownArrow): "↓",
        UInt32(kVK_Home): "↖",
        UInt32(kVK_End): "↘",
        UInt32(kVK_PageUp): "⇞",
        UInt32(kVK_PageDown): "⇟",
    ]) { current, _ in current }
}

@MainActor
final class ShortcutSettingsWindowController: NSObject, NSWindowDelegate {
    var onChange: ((Shortcut) -> Bool)?
    var onRecordingChanged: ((Bool) -> Void)?
    var currentShortcut: () -> Shortcut = { .default }
    var reservedShortcut: () -> Shortcut? = { nil }
    var reservedAction = "the other feature"

    private let role: ShortcutRole
    private var window: NSWindow?
    private var recorderButton: NSButton!
    private var statusLabel: NSTextField!
    private var monitor: Any?
    private var isRecording = false

    init(role: ShortcutRole = .polish) {
        self.role = role
        super.init()
        currentShortcut = { role.default }
    }

    func show() {
        if window == nil {
            buildWindow()
        }
        stopRecording()
        refresh()
        NSApp.activate(ignoringOtherApps: true)
        window?.center()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        stopRecording()
    }

    private func buildWindow() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 190),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = role.windowTitle
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.level = .floating

        let title = NSTextField(labelWithString: role.prompt)
        title.font = .systemFont(ofSize: 13, weight: .semibold)

        recorderButton = NSButton(title: "", target: self, action: #selector(toggleRecording))
        recorderButton.bezelStyle = .rounded
        recorderButton.font = .systemFont(ofSize: 15, weight: .medium)
        recorderButton.translatesAutoresizingMaskIntoConstraints = false
        recorderButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 180).isActive = true

        let hint = NSTextField(wrappingLabelWithString: "Click the shortcut, then press the new key combination. Include ⌃, ⌥, or ⌘, or use a function key. Press Esc to cancel.")
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor

        statusLabel = NSTextField(wrappingLabelWithString: "")
        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.textColor = .systemRed

        let reset = NSButton(title: "Restore Default (\(role.default.display))", target: self, action: #selector(restoreDefault))
        reset.bezelStyle = .rounded

        let stack = NSStackView(views: [title, recorderButton, hint, statusLabel, reset])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.setCustomSpacing(14, after: statusLabel)

        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -20),
        ])
        window.contentView = content
        self.window = window
    }

    private func refresh() {
        if !isRecording {
            recorderButton.title = currentShortcut().display
        }
    }

    @objc private func toggleRecording() {
        if isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    private func startRecording() {
        isRecording = true
        statusLabel.stringValue = ""
        recorderButton.title = "Press shortcut…"
        onRecordingChanged?(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self else { return event }
            self.record(event)
            return nil
        }
    }

    private func stopRecording() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        if isRecording {
            isRecording = false
            onRecordingChanged?(false)
        }
        refresh()
    }

    private func record(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.keyCode == UInt16(kVK_Escape), flags.isEmpty {
            stopRecording()
            return
        }
        guard let shortcut = Shortcut.from(event: event) else {
            statusLabel.stringValue = "That key cannot be used. Try another combination."
            return
        }

        let hasCommandModifier = shortcut.modifiers & UInt32(controlKey | optionKey | cmdKey) != 0
        if !hasCommandModifier && !shortcut.isFunctionKey {
            statusLabel.stringValue = "Include ⌃, ⌥, or ⌘ so the shortcut does not interfere with typing."
            return
        }
        apply(shortcut)
    }

    private func apply(_ shortcut: Shortcut) {
        if let reserved = reservedShortcut(), shortcut.matches(reserved) {
            statusLabel.textColor = .systemRed
            statusLabel.stringValue = "\(shortcut.display) is already used to \(reservedAction). Choose a different shortcut."
            return
        }
        if onChange?(shortcut) == true {
            stopRecording()
            statusLabel.textColor = .secondaryLabelColor
            statusLabel.stringValue = "Shortcut changed to \(shortcut.display)."
            refresh()
        } else {
            statusLabel.textColor = .systemRed
            statusLabel.stringValue = "\(shortcut.display) is already used by macOS or another app. Choose a different shortcut."
        }
    }

    @objc private func restoreDefault() {
        stopRecording()
        apply(role.default)
    }
}
