import AppKit

@MainActor
final class TranslateController {
    private let panel = TranslatePanelController()
    private var confirmationTask: Task<Void, Never>?
    var shortcutDisplay: () -> String = { Shortcut.translateDefault.display }

    init() {
        panel.onCopy = { [weak self] in
            self?.copyTranslation()
        }
        panel.onDismiss = { [weak self] in
            self?.confirmationTask?.cancel()
        }
    }

    var isVisible: Bool { panel.isVisible }

    /// Translates the text currently on the clipboard, which the user copied with ⌘C.
    func translateClipboard() {
        if panel.isVisible && panel.model.clipboardMessage == nil && !panel.model.sourceText.isEmpty {
            panel.takeFocus()
            return
        }
        guard let text = NSPasteboard.general.string(forType: .string),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            showMessage("The clipboard has no text. Select your text, press ⌘C to copy it, then press \(shortcutDisplay()).")
            return
        }
        translate(text: text)
    }

    func translate(text: String) {
        confirmationTask?.cancel()
        panel.show(text: text, anchor: NSEvent.mouseLocation)
    }

    func showMessage(_ message: String) {
        panel.showMessage(message, anchor: NSEvent.mouseLocation)
    }

    func hide() {
        confirmationTask?.cancel()
        panel.hide()
    }

    private func copyTranslation() {
        let text = panel.model.translatedText
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)

        panel.showCopied()
        confirmationTask?.cancel()
        confirmationTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1400))
            guard !Task.isCancelled else { return }
            panel.hide()
        }
    }
}
