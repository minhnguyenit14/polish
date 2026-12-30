import AppKit
import Carbon
import Combine
import SwiftUI
import Translation

@MainActor
final class TranslatePanelModel: ObservableObject {
    @Published var sourceText = ""
    @Published var translatedText = ""
    @Published var sourceLanguage: Locale.Language?
    @Published var targetLanguage = Locale.Language(identifier: "en")
    @Published var languages: [TranslateLanguage] = []
    @Published var isTranslating = false
    @Published var errorMessage: String?
    @Published var copied = false
    @Published var clipboardMessage: String?
    @Published var configuration: TranslationSession.Configuration?

    private var requestID = 0
    private var debounceTask: Task<Void, Never>?
    private var sourceEdited = false

    func prepare(text: String) async {
        debounceTask?.cancel()
        sourceEdited = false
        copied = false
        clipboardMessage = nil
        errorMessage = nil
        translatedText = ""
        sourceText = text
        sourceLanguage = Translator.detectLanguage(of: text)
        isTranslating = true

        if languages.isEmpty {
            languages = await Translator.supportedLanguages()
        }
        let supported = languages.map(\.language)
        targetLanguage = Translator.defaultTarget(for: text, supported: supported)
        if let sourceLanguage, let matched = Translator.matching(sourceLanguage, in: supported) {
            self.sourceLanguage = matched
        }
        startTranslation()
    }

    func sourceTextChanged(_ text: String) {
        sourceText = text
        copied = false
        sourceEdited = true
        debounceTask?.cancel()
        debounceTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            sourceLanguage = Translator.detectLanguage(of: text).flatMap { detected in
                Translator.matching(detected, in: languages.map(\.language)) ?? detected
            }
            startTranslation()
        }
    }

    func setTargetLanguage(_ language: Locale.Language) {
        targetLanguage = language
        Translator.saveTarget(language)
        copied = false
        startTranslation()
    }

    func swapLanguages() {
        guard let sourceLanguage else { return }
        let previousTarget = targetLanguage
        targetLanguage = sourceLanguage
        self.sourceLanguage = previousTarget
        Translator.saveTarget(targetLanguage)
        if !translatedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            sourceText = translatedText
            translatedText = ""
        }
        copied = false
        startTranslation()
    }

    func retranslate() {
        copied = false
        startTranslation()
    }

    func startTranslation() {
        debounceTask?.cancel()
        requestID += 1
        errorMessage = nil
        copied = false

        let trimmed = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            translatedText = ""
            isTranslating = false
            configuration = nil
            return
        }
        if Translator.sameLanguage(sourceLanguage, targetLanguage) {
            translatedText = ""
            isTranslating = false
            errorMessage = "Choose a different target language."
            configuration = nil
            return
        }

        isTranslating = true
        if var configuration {
            configuration.source = sourceLanguage
            configuration.target = targetLanguage
            configuration.invalidate()
            self.configuration = configuration
        } else {
            configuration = TranslationSession.Configuration(source: sourceLanguage, target: targetLanguage)
        }
    }

    func performTranslation(_ session: TranslationSession) async {
        let currentRequest = requestID
        let text = sourceText
        do {
            try await session.prepareTranslation()
            let response = try await session.translate(text)
            guard currentRequest == requestID else { return }
            translatedText = response.targetText
            let supported = languages.map(\.language)
            if sourceLanguage == nil || !sourceEdited {
                sourceLanguage = Translator.matching(response.sourceLanguage, in: supported) ?? response.sourceLanguage
            }
            targetLanguage = Translator.matching(response.targetLanguage, in: supported) ?? response.targetLanguage
            isTranslating = false
            errorMessage = nil
        } catch is CancellationError {
            return
        } catch {
            guard currentRequest == requestID else { return }
            isTranslating = false
            translatedText = ""
            errorMessage = error.localizedDescription
        }
    }

    func reset() {
        debounceTask?.cancel()
        requestID += 1
        configuration = nil
        isTranslating = false
        copied = false
        clipboardMessage = nil
    }
}

@MainActor
final class TranslatePanelController: NSObject, NSWindowDelegate {
    let model = TranslatePanelModel()
    var onCopy: (() -> Void)?
    var onDismiss: (() -> Void)?

    private var panel: KeyPanel!
    private var hidingProgrammatically = false
    private var hosting: TranslateHostingView!
    private var modelObserver: AnyCancellable?
    private var resignObserver: NSObjectProtocol?
    private var becomeActiveObserver: NSObjectProtocol?
    private var contentHeight: CGFloat = 0
    private var resizeScheduled = false
    private let panelWidth: CGFloat = 480
    private weak var focusedView: NSView?
    private var focusedRange: NSRange?
    private var panelHadFocus = false

    var isVisible: Bool { panel?.isVisible ?? false }

    override init() {
        super.init()
        let panel = KeyPanel(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 360),
            styleMask: [.fullSizeContentView, .borderless],
            backing: .buffered,
            defer: false
        )
        panel.canBecomeMainPanel = true
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = false
        panel.isMovable = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.animationBehavior = .utilityWindow

        let view = TranslatePanelView(
            model: model,
            copy: { [weak self] in self?.onCopy?() },
            close: { [weak self] in self?.dismiss() },
            onHeightChange: { [weak self] height in
                guard let self, height > 0, abs(height - self.contentHeight) > 0.5 else { return }
                self.contentHeight = height
                self.scheduleResize()
            }
        )
        let hosting = TranslateHostingView(rootView: view)
        hosting.sizingOptions = []
        panel.contentView = hosting
        self.hosting = hosting
        panel.onKey = { [weak self] event in
            self?.handleKey(event) ?? false
        }
        panel.initialFirstResponder = nil
        self.panel = panel

        modelObserver = model.objectWillChange
            .sink { [weak self] _ in
                self?.scheduleResize()
            }
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.keepOnTop()
            }
        }
        becomeActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.restoreFocusIfNeeded()
            }
        }
    }

    deinit {
        if let resignObserver {
            NotificationCenter.default.removeObserver(resignObserver)
        }
        if let becomeActiveObserver {
            NotificationCenter.default.removeObserver(becomeActiveObserver)
        }
    }

    private func scheduleResize() {
        guard !resizeScheduled else { return }
        resizeScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.resizeScheduled = false
            self.resizeToFit()
        }
    }

    func show(text: String, anchor: NSPoint) {
        present(near: anchor)
        Task { @MainActor in
            await model.prepare(text: text)
            takeFocus()
        }
    }

    func takeFocus() {
        guard panel.isVisible, !hidingProgrammatically else { return }
        presentFocus()
    }

    func showMessage(_ message: String, anchor: NSPoint) {
        model.reset()
        model.sourceText = ""
        model.translatedText = ""
        model.errorMessage = nil
        model.clipboardMessage = message
        model.isTranslating = false
        present(near: anchor)
    }

    func showCopied() {
        model.copied = true
        resizeToFit()
    }

    func hide() {
        hidingProgrammatically = true
        model.reset()
        panel.orderOut(nil)
        hidingProgrammatically = false
        panelHadFocus = false
        focusedView = nil
        focusedRange = nil
    }

    func windowDidResignKey(_ notification: Notification) {
        rememberFocus()
        keepOnTop()
    }

    func windowDidBecomeKey(_ notification: Notification) {
        restoreFocusIfNeeded()
    }

    private func keepOnTop() {
        guard panel.isVisible, !hidingProgrammatically else { return }
        panel.orderFrontRegardless()
    }

    private func rememberFocus() {
        guard panel.isVisible, !hidingProgrammatically else { return }
        panelHadFocus = panel.isKeyWindow || panelHadFocus || panel.firstResponder is NSTextView
        focusedView = panel.firstResponder as? NSView
        if let textView = panel.firstResponder as? NSTextView {
            focusedRange = textView.selectedRange()
        }
    }

    private func restoreFocusIfNeeded() {
        guard panel.isVisible, !hidingProgrammatically, panelHadFocus else { return }
        if !panel.isKeyWindow {
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
        }
        let current = panel.firstResponder
        let clickedAnotherControl = current is NSTextView || current is NSControl
        let target = clickedAnotherControl ? current as? NSView : (focusedView ?? Self.firstTextView(in: panel.contentView))
        if let target, panel.firstResponder !== target {
            panel.makeFirstResponder(target)
        }
        if let textView = target as? NSTextView,
           textView === focusedView,
           let focusedRange,
           NSMaxRange(focusedRange) <= (textView.string as NSString).length {
            textView.setSelectedRange(focusedRange)
        }
    }

    private func dismiss() {
        guard panel.isVisible else { return }
        onDismiss?()
        hide()
    }

    private func present(near anchor: NSPoint) {
        resizeToFit()
        position(near: anchor)
        panelHadFocus = true
        presentFocus()
    }

    private func presentFocus() {
        NSApp.activate(ignoringOtherApps: true)
        panel.orderFrontRegardless()
        panel.makeKeyAndOrderFront(nil)
        panel.makeMain()
        focusSourceEditor()
        DispatchQueue.main.async { [weak self] in
            self?.focusSourceEditor()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.focusSourceEditor()
        }
    }

    private func focusSourceEditor() {
        guard panel.isVisible, !hidingProgrammatically else { return }
        if !panel.isKeyWindow {
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
        }
        if let textView = Self.firstTextView(in: panel.contentView) {
            panel.makeFirstResponder(textView)
            focusedView = textView
        }
    }

    private static func firstTextView(in view: NSView?) -> NSTextView? {
        guard let view else { return nil }
        if let textView = view as? NSTextView { return textView }
        for subview in view.subviews {
            if let textView = firstTextView(in: subview) { return textView }
        }
        return nil
    }

    private func resizeToFit() {
        hosting.layoutSubtreeIfNeeded()
        let size = CGSize(width: panelWidth, height: contentHeight)
        guard size.height > 0 else { return }

        let screen = panel.screen ?? NSScreen.main
        let maxHeight = (screen?.visibleFrame.height ?? 900) - 16
        let height = min(ceil(size.height), maxHeight)
        let width = panelWidth

        let top = panel.frame.maxY
        let left = panel.frame.minX
        var frame = NSRect(x: left, y: top - height, width: width, height: height)

        if panel.isVisible, let visible = screen?.visibleFrame {
            if frame.minY < visible.minY + 8 {
                frame.origin.y = visible.minY + 8
            }
            if frame.maxY > visible.maxY - 8 {
                frame.origin.y = visible.maxY - 8 - frame.height
            }
        }
        panel.setFrame(frame, display: true)
        hosting.frame = NSRect(origin: .zero, size: frame.size)
    }

    private func position(near anchor: NSPoint) {
        let screen = NSScreen.screens.first { NSMouseInRect(anchor, $0.frame, false) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        let size = panel.frame.size
        var x = anchor.x + 12
        var y = anchor.y - size.height - 16
        if x + size.width > visible.maxX { x = anchor.x - size.width - 12 }
        if y < visible.minY { y = anchor.y + 20 }
        x = min(max(x, visible.minX + 8), visible.maxX - size.width - 8)
        y = min(max(y, visible.minY + 8), visible.maxY - size.height - 8)
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        if event.type != .keyDown {
            dismiss()
            return true
        }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let characters = event.charactersIgnoringModifiers ?? ""

        if event.keyCode == UInt16(kVK_Escape) {
            dismiss()
            return true
        }

        if flags == [.command], characters.lowercased() == "a",
           let textView = panel.firstResponder as? NSTextView {
            textView.selectAll(nil)
            return true
        }

        let editingText = panel.firstResponder is NSTextView
        if event.keyCode == UInt16(kVK_Return) || event.keyCode == UInt16(kVK_ANSI_KeypadEnter) {
            if flags.contains(.command) || !editingText {
                if canCopy { onCopy?() }
                return true
            }
            return false
        }
        if characters.lowercased() == "r", flags.contains(.command) || (!editingText && flags.isEmpty) {
            model.retranslate()
            return true
        }
        return false
    }

    private var canCopy: Bool {
        !model.copied && !model.translatedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

private final class TranslateHostingView: NSHostingView<TranslatePanelView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct TranslateVisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

private struct TranslateContentHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct TranslatePanelView: View {
    @ObservedObject var model: TranslatePanelModel
    var copy: () -> Void
    var close: () -> Void
    var onHeightChange: (CGFloat) -> Void = { _ in }

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 10) {
                header
                if let clipboardMessage = model.clipboardMessage {
                    Text(clipboardMessage)
                        .font(.system(size: 13))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 6)
                } else {
                    languageRow
                    sourceBox
                    translationBox
                    if let errorMessage = model.errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if model.copied {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Text("Copied. Press **⌘V** to paste it.")
                                .font(.system(size: 13))
                            Spacer()
                        }
                    } else {
                        copyButton
                    }
                }
                footer
            }
            .padding(14)
            .frame(width: 480)
            .fixedSize(horizontal: false, vertical: true)
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(key: TranslateContentHeightKey.self, value: proxy.size.height)
                }
            )
            .onPreferenceChange(TranslateContentHeightKey.self) { height in
                onHeightChange(height)
            }
        }
        .frame(width: 480, alignment: .top)
        .background(
            TranslateVisualEffectBackground()
                .gesture(WindowDragGesture())
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        )
        .translationTask(model.configuration) { session in
            await model.performTranslation(session)
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "globe")
                .foregroundStyle(.tint)
            Text("Translate")
                .font(.system(size: 13, weight: .semibold))
            Text("On-device")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Spacer()
            Button(action: close) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
            .focusable(false)
            .focusEffectDisabled()
            .help("Close (Esc)")
        }
        .contentShape(Rectangle())
        .gesture(WindowDragGesture())
    }

    private var languageRow: some View {
        HStack(spacing: 8) {
            Text(Translator.displayName(for: model.sourceLanguage))
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
            Spacer(minLength: 8)
            Button {
                model.swapLanguages()
            } label: {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(.plain)
            .focusable(false)
            .focusEffectDisabled()
            .disabled(model.sourceLanguage == nil)
            .help("Swap languages")
            Spacer(minLength: 8)
            Picker("Target language", selection: targetLanguageBinding) {
                ForEach(model.languages) { language in
                    Text(language.name).tag(language.language)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(maxWidth: 180)
        }
    }

    private var targetLanguageBinding: Binding<Locale.Language> {
        Binding(
            get: { model.targetLanguage },
            set: { model.setTargetLanguage($0) }
        )
    }

    private var sourceBox: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Original")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            TextEditor(text: sourceBinding)
                .font(.system(size: 13))
                .scrollContentBackground(.hidden)
                .frame(minHeight: 88, maxHeight: 160)
        }
        .padding(8)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
    }

    private var sourceBinding: Binding<String> {
        Binding(
            get: { model.sourceText },
            set: { model.sourceTextChanged($0) }
        )
    }

    private var translationBox: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Translation")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            if model.isTranslating && model.translatedText.isEmpty {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Translating…")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(minHeight: 88, alignment: .topLeading)
            } else {
                ScrollView {
                    Text(model.translatedText.isEmpty ? " " : model.translatedText)
                        .font(.system(size: 13))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minHeight: 88, maxHeight: 160)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
    }

    private var copyButton: some View {
        Button(action: copy) {
            Text("Copy translation")
                .font(.system(size: 12, weight: .medium))
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .disabled(model.translatedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        .focusable(false)
        .focusEffectDisabled()
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if !model.sourceText.isEmpty {
                hint("↩", "Copy")
                hint("⌘R", "Again")
                Text("then paste with ⌘V")
            }
            Spacer()
            hint("Esc", "Close")
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .contentShape(Rectangle())
        .gesture(WindowDragGesture())
    }

    private func hint(_ key: String, _ label: String) -> some View {
        HStack(spacing: 4) {
            Text(key)
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))
            Text(label)
        }
    }
}
