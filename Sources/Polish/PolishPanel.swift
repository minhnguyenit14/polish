import AppKit
import Carbon
import Combine
import SwiftUI

@MainActor
final class PanelModel: ObservableObject {
    enum State: Equatable {
        case loading
        case options([PolishOption])
        case error(String)
        case message(String)
        case copied(PolishOption)
    }

    @Published var state: State = .loading
    @Published var original = ""
    @Published var highlighted = 0
    @Published var showOriginal = false

    var options: [PolishOption] {
        if case .options(let options) = state { return options }
        return []
    }
}

final class KeyPanel: NSPanel {
    var onKey: ((NSEvent) -> Bool)?
    var canBecomeMainPanel = false

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { canBecomeMainPanel }

    override func keyDown(with event: NSEvent) {
        if onKey?(event) == true { return }
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        _ = onKey?(NSEvent())
    }
}

@MainActor
final class PolishPanelController: NSObject, NSWindowDelegate {
    let model = PanelModel()
    var onChoose: ((PolishOption) -> Void)?
    var onRegenerate: (() -> Void)?
    var onDismiss: (() -> Void)?

    private var panel: KeyPanel!
    private var shortcutKeys: [GlobalHotKey] = []
    private var hidingProgrammatically = false
    private var hosting: NSHostingView<PolishPanelView>!
    private var modelObserver: AnyCancellable?
    private var contentHeight: CGFloat = 0
    private var resizeScheduled = false
    private let panelWidth: CGFloat = 460

    var isVisible: Bool { panel?.isVisible ?? false }
    var isKey: Bool { panel?.isKeyWindow ?? false }
    var isShowingOptions: Bool {
        switch model.state {
        case .loading, .options: true
        default: false
        }
    }

    override init() {
        super.init()
        let panel = KeyPanel(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 300),
            styleMask: [.nonactivatingPanel, .fullSizeContentView, .borderless],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.isMovable = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.animationBehavior = .utilityWindow

        let view = PolishPanelView(
            model: model,
            choose: { [weak self] option in self?.onChoose?(option) },
            copy: { [weak self] option in self?.onChoose?(option) },
            regenerate: { [weak self] in self?.onRegenerate?() },
            close: { [weak self] in self?.dismiss() },
            onHeightChange: { [weak self] height in
                guard let self, height > 0, abs(height - self.contentHeight) > 0.5 else { return }
                self.contentHeight = height
                self.scheduleResize()
            }
        )
        let hosting = NSHostingView(rootView: view)
        // The window size is managed here so it always follows the content.
        hosting.sizingOptions = []
        panel.contentView = hosting
        self.hosting = hosting
        panel.onKey = { [weak self] event in
            self?.handleKey(event) ?? false
        }
        panel.initialFirstResponder = nil
        self.panel = panel

        // Resize whenever the content changes, including when "Original" is shown or hidden.
        modelObserver = model.objectWillChange
            .sink { [weak self] _ in
                self?.scheduleResize()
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

    func show(original: String, anchor: NSPoint) {
        model.original = original
        model.showOriginal = false
        model.highlighted = 0
        model.state = .loading
        present(near: anchor)
    }

    func showMessage(_ message: String, anchor: NSPoint) {
        model.original = ""
        model.state = .message(message)
        present(near: anchor)
    }

    func showLoading() {
        model.state = .loading
        resizeToFit()
    }

    func show(options: [PolishOption]) {
        model.highlighted = 0
        model.state = .options(options)
        resizeToFit()
    }

    func showCopied(_ option: PolishOption) {
        model.state = .copied(option)
        removeShortcuts()
        resizeToFit()
    }

    func showError(_ message: String) {
        model.state = .error(message)
        resizeToFit()
    }

    func hide() {
        hidingProgrammatically = true
        removeShortcuts()
        panel.orderOut(nil)
        hidingProgrammatically = false
    }

    func windowDidResignKey(_ notification: Notification) {
        if panel.isVisible && !hidingProgrammatically {
            dismiss()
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
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(nil)
        installShortcuts()
    }

    private func resizeToFit() {
        hosting.layoutSubtreeIfNeeded()
        // Measure the content at the panel width without limiting its height.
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

    private func choose(_ option: PolishOption) {
        onChoose?(option)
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

        let options = model.options
        if flags.isEmpty || flags == [.numericPad] || flags == [.function] || flags == [.command],
           let number = Int(characters), (1...options.count).contains(number) {
            choose(options[number - 1])
            return true
        }

        switch Int(event.keyCode) {
        case kVK_DownArrow where !options.isEmpty:
            model.highlighted = min(model.highlighted + 1, options.count - 1)
            return true
        case kVK_UpArrow where !options.isEmpty:
            model.highlighted = max(model.highlighted - 1, 0)
            return true
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if options.indices.contains(model.highlighted) {
                choose(options[model.highlighted])
            }
            return true
        default:
            break
        }

        if characters.lowercased() == "c", flags.isEmpty, options.indices.contains(model.highlighted) {
            choose(options[model.highlighted])
            return true
        }
        if characters.lowercased() == "r", flags.isEmpty, !model.original.isEmpty {
            if case .message = model.state { return false }
            onRegenerate?()
            return true
        }
        if characters.lowercased() == "o", flags.isEmpty, !model.original.isEmpty {
            model.showOriginal.toggle()
            return true
        }
        return false
    }

    /// When the panel is visible but another app holds keyboard focus, these shortcuts still work.
    private func installShortcuts() {
        removeShortcuts()
        let keys: [(Int, String)] = [
            (kVK_ANSI_1, "1"), (kVK_ANSI_2, "2"), (kVK_ANSI_3, "3"),
            (kVK_ANSI_4, "4"), (kVK_ANSI_5, "5"), (kVK_ANSI_6, "6"),
            (kVK_ANSI_7, "7"), (kVK_ANSI_8, "8"), (kVK_ANSI_9, "9"),
            (kVK_Escape, "escape"), (kVK_Return, "return"),
            (kVK_UpArrow, "up"), (kVK_DownArrow, "down"),
            (kVK_ANSI_C, "c"), (kVK_ANSI_R, "r"), (kVK_ANSI_O, "o"),
        ]
        for (code, name) in keys {
            if let hotKey = GlobalHotKey(keyCode: UInt32(code), modifiers: 0, handler: { [weak self] in
                self?.handleShortcut(name)
            }) {
                shortcutKeys.append(hotKey)
            }
        }
        for number in 1...9 {
            let codes = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
            if let hotKey = GlobalHotKey(keyCode: UInt32(codes[number - 1]), modifiers: UInt32(cmdKey), handler: { [weak self] in
                self?.handleShortcut("cmd\(number)")
            }) {
                shortcutKeys.append(hotKey)
            }
        }
    }

    private func removeShortcuts() {
        shortcutKeys.forEach { $0.unregister() }
        shortcutKeys.removeAll()
    }

    private func handleShortcut(_ name: String) {
        guard panel.isVisible else { return }
        let options = model.options
        if name.hasPrefix("cmd"), let number = Int(name.dropFirst(3)), options.indices.contains(number - 1) {
            choose(options[number - 1])
            return
        }
        if let number = Int(name), options.indices.contains(number - 1) {
            choose(options[number - 1])
            return
        }
        switch name {
        case "escape":
            dismiss()
        case "return":
            if options.indices.contains(model.highlighted) {
                choose(options[model.highlighted])
            }
        case "up" where !options.isEmpty:
            model.highlighted = max(model.highlighted - 1, 0)
        case "down" where !options.isEmpty:
            model.highlighted = min(model.highlighted + 1, options.count - 1)
        case "c":
            if options.indices.contains(model.highlighted) {
                choose(options[model.highlighted])
            }
        case "r":
            if !model.original.isEmpty { onRegenerate?() }
        case "o":
            if !model.original.isEmpty {
                model.showOriginal.toggle()
            }
        default:
            break
        }
    }
}

private struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

private struct ContentHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct PolishPanelView: View {
    @ObservedObject var model: PanelModel
    var choose: (PolishOption) -> Void
    var copy: (PolishOption) -> Void
    var regenerate: () -> Void
    var close: () -> Void
    var onHeightChange: (CGFloat) -> Void = { _ in }

    var body: some View {
        // Scrolls only when the content is taller than the screen allows the panel to grow.
        ScrollViewReader { proxy in
        ScrollView(.vertical) {
        VStack(alignment: .leading, spacing: 10) {
                header

                if model.showOriginal && !model.original.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Original")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Text(model.original.trimmingCharacters(in: .whitespacesAndNewlines))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                }

                content

                footer
            }
            .padding(14)
            .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .background(
            GeometryReader { proxy in
                Color.clear.preference(key: ContentHeightKey.self, value: proxy.size.height)
            }
        )
        .onPreferenceChange(ContentHeightKey.self) { height in
            onHeightChange(height)
        }
        }
        .onChange(of: model.highlighted) { _, index in
            if model.options.indices.contains(index) {
                withAnimation(.easeOut(duration: 0.15)) {
                    proxy.scrollTo(model.options[index].id, anchor: .center)
                }
            }
        }
        }
        .frame(width: 460, alignment: .top)
        .background(VisualEffectBackground())
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        )
        // Drag from any part of the panel that is not a button or selectable text to move it.
        .simultaneousGesture(WindowDragGesture())
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "sparkles")
                .foregroundStyle(.tint)
            Text("Polish")
                .font(.system(size: 13, weight: .semibold))
            Text("On-device · Apple Intelligence")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Spacer()
            if !model.original.isEmpty {
                Button {
                    model.showOriginal.toggle()
                } label: {
                    Text(model.showOriginal ? "Hide original" : "Original")
                        .font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .focusable(false)
                .focusEffectDisabled()
                .help("Show the original text (O)")
            }
            Button(action: close) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
            .focusable(false)
            .focusEffectDisabled()
            .help("Close (Esc)")
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                Text("Polishing your text…")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity)
        case .options(let options):
            VStack(spacing: 6) {
                ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                    OptionRow(
                        option: option,
                        isHighlighted: index == model.highlighted,
                        isUnchanged: option.text.trimmingCharacters(in: .whitespacesAndNewlines)
                            == model.original.trimmingCharacters(in: .whitespacesAndNewlines),
                        choose: { choose(option) },
                        copy: { copy(option) },
                        hover: { model.highlighted = index }
                    )
                    .id(option.id)
                }
            }
        case .error(let message):
            VStack(alignment: .leading, spacing: 10) {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.system(size: 13))
                    .fixedSize(horizontal: false, vertical: true)
                if !model.original.isEmpty {
                    Button("Try again", action: regenerate)
                        .focusable(false)
                        .focusEffectDisabled()
                }
            }
            .padding(.vertical, 6)
        case .message(let message):
            Text(message)
                .font(.system(size: 13))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 6)
        case .copied(let option):
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text("Copied **\(option.title)**. Press **⌘V** to paste it.")
                    .font(.system(size: 13))
                Spacer()
            }
            .padding(.vertical, 8)
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if case .options = model.state {
                hint(numberHint, "Copy version")
                hint("R", "Again")
                Text("then paste with ⌘V")
            }
            Spacer()
            hint("Esc", "Close")
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
    }

    private var numberHint: String {
        let count = min(model.options.count, 9)
        if count <= 1 { return "1" }
        if model.options.count > 9 { return "1–9 or ↑↓" }
        return "1–\(count)"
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

private struct OptionRow: View {
    let option: PolishOption
    let isHighlighted: Bool
    let isUnchanged: Bool
    var choose: () -> Void
    var copy: () -> Void
    var hover: () -> Void

    @State private var isHovering = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(option.id)")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .frame(width: 22, height: 22)
                .background(isHighlighted ? Color.accentColor : Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                .foregroundStyle(isHighlighted ? Color.white : Color.primary)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(option.title)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    if isUnchanged {
                        Text("Same as original")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                    }
                }
                Text(option.text.trimmingCharacters(in: .whitespacesAndNewlines))
                    .font(.system(size: 13))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Button(action: copy) {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .focusable(false)
            .focusEffectDisabled()
            .opacity(isHovering ? 1 : 0.35)
            .help("Copy this version")
        }
        .padding(9)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isHighlighted ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isHighlighted ? Color.accentColor.opacity(0.45) : Color.clear, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 10))
        .onTapGesture(perform: choose)
        .onHover { hovering in
            isHovering = hovering
            if hovering { hover() }
        }
    }
}
