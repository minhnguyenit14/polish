import AppKit
import SwiftUI

struct Tone: Identifiable, Codable, Equatable {
    var id: UUID
    var name: String
    var description: String
    var isEnabled: Bool

    init(id: UUID = UUID(), name: String, description: String, isEnabled: Bool = true) {
        self.id = id
        self.name = name
        self.description = description
        self.isEnabled = isEnabled
    }

    static let defaults: [Tone] = [
        Tone(
            name: "Clear",
            description: "The draft proofread: fix every spelling, grammar, capitalization, and punctuation error, including capital letters at the start of each sentence. Keep the writer's wording, tone, and greeting."
        ),
        Tone(
            name: "Professional",
            description: "A polite, professional version suitable for sending to a client. Courteous and confident, with complete sentences. Do not make it stiff or overly formal."
        ),
        Tone(
            name: "Concise",
            description: "A shorter version that keeps every important point and the original meaning. It must still be grammatical, polite, and natural to read."
        ),
    ]
}

enum ToneStore {
    private static let key = "tones"

    static func load() -> [Tone] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let tones = try? JSONDecoder().decode([Tone].self, from: data),
              !tones.isEmpty else {
            return Tone.defaults
        }
        return tones
    }

    static func save(_ tones: [Tone]) {
        if let data = try? JSONEncoder().encode(tones) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    /// Tones that are turned on and have both a name and a description.
    static func activeTones() -> [Tone] {
        let active = load().filter {
            $0.isEnabled
                && !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !$0.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return active.isEmpty ? Tone.defaults : active
    }
}

@MainActor
final class ToneListModel: ObservableObject {
    @Published var tones: [Tone] = ToneStore.load() {
        didSet { ToneStore.save(tones) }
    }
    @Published var selectedID: UUID?

    func add() {
        let tone = Tone(name: "New tone", description: "Describe how this version should be written.")
        tones.append(tone)
        selectedID = tone.id
    }

    func deleteSelected() {
        guard let selectedID, tones.count > 1 else { return }
        tones.removeAll { $0.id == selectedID }
        self.selectedID = tones.first?.id
    }

    func moveSelected(by offset: Int) {
        guard let selectedID, let index = tones.firstIndex(where: { $0.id == selectedID }) else { return }
        let destination = index + offset
        guard tones.indices.contains(destination) else { return }
        tones.swapAt(index, destination)
    }

    func restoreDefaults() {
        tones = Tone.defaults
        selectedID = tones.first?.id
    }
}

struct ToneSettingsView: View {
    @ObservedObject var model: ToneListModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Tones")
                .font(.system(size: 15, weight: .semibold))
            Text("Each tone has a name, shown on the option in the panel, and a description that tells Apple Intelligence how to write that version. Turn a tone off to keep it without showing it. Use the arrows to change the order.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 6) {
                    List(selection: $model.selectedID) {
                        ForEach($model.tones) { $tone in
                            HStack(spacing: 8) {
                                Toggle("", isOn: $tone.isEnabled)
                                    .labelsHidden()
                                    .toggleStyle(.checkbox)
                                    .help(tone.isEnabled ? "Shown in the panel" : "Hidden from the panel")
                                Text(tone.name.isEmpty ? "Untitled" : tone.name)
                                    .foregroundStyle(tone.isEnabled ? .primary : .secondary)
                                    .lineLimit(1)
                            }
                            .tag(tone.id)
                        }
                    }
                    .frame(minWidth: 190)
                    .border(Color.primary.opacity(0.12))

                    HStack(spacing: 4) {
                        Button(action: model.add) { Image(systemName: "plus") }
                            .help("Add a tone")
                        Button(action: model.deleteSelected) { Image(systemName: "minus") }
                            .disabled(model.selectedID == nil || model.tones.count <= 1)
                            .help("Delete the selected tone")
                        Spacer()
                        Button { model.moveSelected(by: -1) } label: { Image(systemName: "arrow.up") }
                            .disabled(model.selectedID == nil)
                            .help("Move up")
                        Button { model.moveSelected(by: 1) } label: { Image(systemName: "arrow.down") }
                            .disabled(model.selectedID == nil)
                            .help("Move down")
                    }
                }
                .frame(width: 210)

                editor
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }

            HStack {
                let enabledCount = model.tones.filter(\.isEnabled).count
                Text("\(enabledCount) of \(model.tones.count) tones will appear. More tones take longer to generate.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Restore Defaults", action: model.restoreDefaults)
            }
        }
        .padding(18)
        .frame(minWidth: 640, minHeight: 420)
        .onAppear {
            if model.selectedID == nil {
                model.selectedID = model.tones.first?.id
            }
        }
    }

    @ViewBuilder
    private var editor: some View {
        if let selectedID = model.selectedID,
           let index = model.tones.firstIndex(where: { $0.id == selectedID }) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Name")
                    .font(.system(size: 12, weight: .semibold))
                TextField("Tone name", text: $model.tones[index].name)
                    .textFieldStyle(.roundedBorder)

                Text("Description")
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.top, 6)
                TextEditor(text: $model.tones[index].description)
                    .font(.system(size: 13))
                    .padding(4)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(Color.primary.opacity(0.15))
                    )
                    .frame(minHeight: 180)

                Text("Describe the style, length, and wording you want. For example: “Friendly and warm, like a message to a colleague I know well. Keep it brief.”")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Toggle("Show this tone in the panel", isOn: $model.tones[index].isEnabled)
                    .toggleStyle(.checkbox)
            }
        } else {
            Text("Select a tone to edit it, or click + to add one.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

@MainActor
final class ToneSettingsWindowController {
    private var window: NSWindow?
    private let model = ToneListModel()

    func show() {
        model.tones = ToneStore.load()
        if window == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 680, height: 460),
                styleMask: [.titled, .closable, .resizable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            window.title = "Polish Tones"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: ToneSettingsView(model: model))
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
