import AppKit

@MainActor
final class PolishController {
    private let panel = PolishPanelController()
    private var generationTask: Task<Void, Never>?
    private var confirmationTask: Task<Void, Never>?
    private var draft = ""
    private var requestID = 0
    var shortcutDisplay: () -> String = { Shortcut.default.display }

    init() {
        panel.onChoose = { [weak self] option in
            self?.copy(option)
        }
        panel.onRegenerate = { [weak self] in
            self?.generate()
        }
        panel.onDismiss = { [weak self] in
            self?.generationTask?.cancel()
            self?.confirmationTask?.cancel()
        }
    }

    func prewarm() {
        Polisher.prewarm()
    }

    /// Polishes the text currently on the clipboard, which the user copied with ⌘C.
    func polishClipboard() {
        if panel.isVisible && panel.isShowingOptions {
            return
        }
        guard let text = NSPasteboard.general.string(forType: .string),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            showMessage("The clipboard has no text. Select your text, press ⌘C to copy it, then press \(shortcutDisplay()).")
            return
        }
        polish(text: text)
    }

    func polish(text: String) {
        confirmationTask?.cancel()
        draft = text
        panel.show(original: text, anchor: NSEvent.mouseLocation)
        generate()
    }

    func showMessage(_ message: String) {
        panel.showMessage(message, anchor: NSEvent.mouseLocation)
    }

    func hide() {
        generationTask?.cancel()
        confirmationTask?.cancel()
        panel.hide()
    }

    private func generate() {
        generationTask?.cancel()
        requestID += 1
        let currentRequest = requestID
        let text = draft
        panel.showLoading()
        generationTask = Task { @MainActor in
            do {
                let options = try await Polisher.polish(text, tones: ToneStore.activeTones())
                guard !Task.isCancelled, currentRequest == requestID else { return }
                panel.show(options: options)
            } catch {
                guard !Task.isCancelled, currentRequest == requestID else { return }
                panel.showError(error.localizedDescription)
            }
        }
    }

    private func copy(_ option: PolishOption) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(option.text, forType: .string)

        panel.showCopied(option)
        confirmationTask?.cancel()
        confirmationTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1400))
            guard !Task.isCancelled else { return }
            panel.hide()
        }
    }
}
