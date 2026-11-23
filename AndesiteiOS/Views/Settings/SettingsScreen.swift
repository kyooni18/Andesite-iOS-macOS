import SwiftUI
import AndesiteCore

/// Settings, as a sheet: appearance and the editor, the Andesite server
/// (the same account as on the Mac), the open vault's sync, the graph,
/// and where vaults are kept.
struct SettingsScreen: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage(AppearanceChoice.key) private var appearance = AppearanceChoice.system
    @AppStorage(EditorSettings.fontNameKey) private var fontName = ""
    @AppStorage(EditorSettings.codeFontNameKey) private var codeFontName = ""
    @AppStorage(EditorSettings.fontSizeKey) private var fontSize = EditorSettings.defaultFontSize

    var body: some View {
        NavigationStack {
            Form {
                Section("Appearance") {
                    Picker("Appearance", selection: $appearance) {
                        ForEach(AppearanceChoice.allCases) { Text($0.title).tag($0) }
                    }
                    AccentSettingRow()
                }
                Section {
                    FontChoicePicker(title: "Font", name: $fontName, presets: installed(EditorFonts.text))
                    FontChoicePicker(title: "Code Font", name: $codeFontName, presets: installed(EditorFonts.code), monospaced: true)
                    Stepper(value: $fontSize, in: 11...32, step: 1) {
                        LabeledContent("Size", value: "\(Int(fontSize)) pt")
                    }
                    EditorMenuStyleSetting()
                    EditorPreferencesSettings()
                    NavigationLink("Keyboard Toolbar") { KeyboardToolbarSettingsView() }
                    Text("The quick brown fox jumps over the lazy dog. 다람쥐 헌 쳇바퀴에 타고파.")
                        .font(EditorFonts.resolved(fontName).isEmpty ? .system(size: fontSize) : .custom(EditorFonts.resolved(fontName), size: fontSize))
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Editor")
                } footer: {
                    Text("Text in notes also grows and shrinks with the system text size.")
                }
                ServerAccountSettings()
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if model.vaultURL != nil {
                    VaultSyncSection()
                }
                Section("Graph") {
                    NavigationLink("Graph Defaults") { GraphDefaultsView() }
                }
                Section {
                    LabeledContent("Local vaults", value: UIDevice.current.userInterfaceIdiom == .pad
                                   ? String(localized: "On My iPad › Andesite") : String(localized: "On My iPhone › Andesite"))
                    LabeledContent("Server vaults", value: String(localized: "Kept by the app, synced"))
                } header: {
                    Text("Storage")
                } footer: {
                    Text("Local vaults are folders you can open in the Files app. Copies of server vaults stay inside the app so there is only ever one copy to sync; nothing uses iCloud.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    /// The offered fonts that are installed on this device (System always is).
    private func installed(_ names: [String]) -> [String] {
        names.filter { $0.isEmpty || UIFont(name: $0, size: 12) != nil }
    }
}

/// A font picker with a Custom row. Choosing Custom shows a text field for any
/// installed font name. A stored name that is not a preset (one set on the
/// Mac, say) opens as Custom, so it is shown and can be edited.
private struct FontChoicePicker: View {
    let title: LocalizedStringKey
    @Binding var name: String
    let presets: [String]
    var monospaced = false
    @State private var pickingCustom = false

    private static let customTag = "custom"

    var body: some View {
        let isCustom = pickingCustom || EditorFonts.isCustom(name, presets: presets)
        Picker(title, selection: Binding(
            get: { isCustom ? Self.customTag : EditorFonts.resolved(name) },
            set: { choice in
                if choice == Self.customTag {
                    pickingCustom = true
                    if EditorFonts.macDefaults.contains(name) { name = "" }
                } else {
                    pickingCustom = false
                    name = choice
                }
            })) {
            ForEach(presets, id: \.self) { preset in
                Text(EditorFonts.title(preset)).font(preview(preset)).tag(preset)
            }
            Text("Custom").tag(Self.customTag)
        }
        if isCustom {
            TextField("Font name", text: $name, prompt: Text("e.g. Times New Roman"))
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            if !name.isEmpty, UIFont(name: name, size: 12) == nil {
                Text("“\(name)” isn’t installed on this device, so the system font is used.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func preview(_ font: String) -> Font {
        if font.isEmpty { return monospaced ? .body.monospaced() : .body }
        return .custom(font, size: 17)
    }
}

/// The open vault's sync: how often, its state, and Sync Now.
private struct VaultSyncSection: View {
    @Environment(VaultModel.self) private var model

    var body: some View {
        let sync = model.sync
        Section {
            if let configuration = sync.configuration, sync.isConfigured {
                LabeledContent("Server", value: URL(string: configuration.server)?.host(percentEncoded: false) ?? configuration.server)
                if let vault = configuration.vault { LabeledContent("Server vault", value: vault) }
                Picker("Sync", selection: Binding(get: { configuration.interval }, set: { setInterval($0, configuration) })) {
                    ForEach(SyncInterval.allCases) { Text($0.label).tag($0) }
                }
                Button { sync.syncNow() } label: { Label("Sync Now", systemImage: "arrow.triangle.2.circlepath") }
                    .disabled(sync.isSyncing)
            } else {
                Text(model.isCloudVault ? "Connect to the server above to sync this vault."
                                        : "This vault is kept on this device only.")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("“\(model.vaultName ?? "Vault")”")
        } footer: {
            Text("While Andesite is open, a server vault syncs as you write. In the background, iOS decides when there is time; it always catches up when you come back.")
        }
    }

    private func setInterval(_ interval: SyncInterval, _ configuration: SyncConfiguration) {
        do {
            try model.sync.save(server: configuration.server, token: nil, interval: interval, remoteVault: configuration.vault)
        } catch {
            model.errorMessage = error.server ?? error.token ?? String(localized: "The sync setting couldn’t be saved.")
        }
    }
}

/// The remembered graph settings, outside any one graph.
private struct GraphDefaultsView: View {
    @AppStorage("graph.nodeSize") private var nodeSize = 1.0
    @AppStorage("graph.linkDistance") private var linkDistance = 70.0
    @AppStorage("graph.repulsion") private var repulsion = 260.0
    @AppStorage("graph.centerForce") private var centerForce = 0.05
    @AppStorage("graph.showIsolated") private var showIsolated = true
    @AppStorage("graph.showAttachments") private var showAttachments = false
    @AppStorage("graph.showTags") private var showTags = false
    @AppStorage("graph.showUnresolved") private var showUnresolved = true
    @AppStorage("graph.localDepth") private var localDepth = 1

    var body: some View {
        Form {
            Section("Show") {
                Toggle("Notes Without Links", isOn: $showIsolated)
                Toggle("Tags", isOn: $showTags)
                Toggle("Unresolved Links", isOn: $showUnresolved)
                Toggle("Attachments", isOn: $showAttachments)
                Stepper("Local Graph Depth: \(localDepth)", value: $localDepth, in: 1...3)
            }
            Section("Display") {
                LabeledSlider(title: "Node Size", value: $nodeSize, range: 0.4...3)
            }
            Section("Forces") {
                LabeledSlider(title: "Link Distance", value: $linkDistance, range: 20...250)
                LabeledSlider(title: "Repulsion", value: $repulsion, range: 20...1200)
                LabeledSlider(title: "Centre Force", value: $centerForce, range: 0...0.3)
            }
        }
        .navigationTitle("Graph Defaults")
    }
}
