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
                    Picker("Font", selection: $fontName) {
                        ForEach(fontChoices(EditorFonts.text, current: fontName), id: \.self) { name in
                            Text(EditorFonts.title(name)).font(name.isEmpty ? .body : .custom(name, size: 17)).tag(name)
                        }
                    }
                    Picker("Code Font", selection: $codeFontName) {
                        ForEach(fontChoices(EditorFonts.code, current: codeFontName), id: \.self) { name in
                            Text(EditorFonts.title(name)).font(name.isEmpty ? .body.monospaced() : .custom(name, size: 17)).tag(name)
                        }
                    }
                    Stepper(value: $fontSize, in: 11...32, step: 1) {
                        LabeledContent("Size", value: "\(Int(fontSize)) pt")
                    }
                    Text("The quick brown fox jumps over the lazy dog. 다람쥐 헌 쳇바퀴에 타고파.")
                        .font(fontName.isEmpty ? .system(size: fontSize) : .custom(fontName, size: fontSize))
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
                                   ? "On My iPad › Andesite" : "On My iPhone › Andesite")
                    LabeledContent("Server vaults", value: "Kept by the app, synced")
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

    /// The offered fonts that are installed, plus the current one.
    private func fontChoices(_ names: [String], current: String) -> [String] {
        var result = names.filter { $0.isEmpty || UIFont(name: $0, size: 12) != nil }
        if !result.contains(current) { result.append(current) }
        return result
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
                LabeledContent("Status") { SyncStatusText() }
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
            model.errorMessage = error.server ?? error.token ?? "The sync setting couldn’t be saved."
        }
    }
}

struct SyncStatusText: View {
    @Environment(VaultModel.self) private var model

    var body: some View {
        let sync = model.sync
        if sync.isSyncing {
            Text("Syncing…")
        } else {
            switch sync.lastOutcome {
            case .succeeded(let date, _)?: Text("Synced \(date.formatted(.relative(presentation: .named)))")
            case .failed(_, let message)?: Text(message).foregroundStyle(.red)
            case nil: Text("Not yet synced")
            }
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
