import SwiftUI
import AndesiteCore
import UniformTypeIdentifiers

/// Every vault in one list: the local ones (folders in Files › On My
/// iPhone › Andesite) and the server's (kept by the app and synced).
struct VaultListView: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model
    @State private var prompt: NamePrompt?
    @State private var deleting: VaultLibrary.LocalVault?
    @State private var removingCopy: String?
    @State private var importsFolder = false

    var body: some View {
        List {
            localSection
            serverSection
        }
        .navigationTitle("Vaults")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { state.showsSettings = true } label: { Label("Settings", systemImage: "gearshape") }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { prompt = .newVault } label: { Label("New Vault", systemImage: "folder.badge.plus") }
                    Button { importsFolder = true } label: { Label("Import Folder…", systemImage: "square.and.arrow.down") }
                    if model.cloud.isConnected {
                        Button { prompt = .newServerVault } label: { Label("New Server Vault", systemImage: "externaldrive.badge.plus") }
                    }
                } label: {
                    Label("Add Vault", systemImage: "plus")
                }
            }
        }
        .refreshable {
            state.library.reload()
            await model.cloud.refresh()
        }
        .fileImporter(isPresented: $importsFolder, allowedContentTypes: [.folder]) { result in
            guard case .success(let url) = result else { return }
            do {
                let folder = try state.library.importFolder(url)
                Task { await state.open(.local(folder.lastPathComponent)) }
            } catch {
                model.errorMessage = String(localized: "The folder couldn’t be imported. \(error.localizedDescription)")
            }
        }
        .namePrompt($prompt) { prompt, name in await commit(prompt, name) }
        .confirmationDialog("Delete “\(deleting?.name ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button("Delete Vault and Its Notes", role: .destructive) {
                guard let vault = deleting else { return }
                Task { await delete(vault) }
            }
        } message: {
            Text("The folder and every note and attachment in it are removed from this device. This can’t be undone.")
        }
        .confirmationDialog("Remove “\(removingCopy ?? "")” from this device?", isPresented: Binding(get: { removingCopy != nil }, set: { if !$0 { removingCopy = nil } }),
                            titleVisibility: .visible) {
            Button("Remove Downloaded Copy", role: .destructive) {
                guard let name = removingCopy else { return }
                Task { await state.removeLocalCopy(ofCloudVault: name) }
            }
        } message: {
            Text("The vault stays on the server. Changes not yet synced are lost.")
        }
    }

    // MARK: Local

    private var localSection: some View {
        Section {
            ForEach(state.library.localVaults) { vault in
                Button { Task { await state.open(.local(vault.name)) } } label: {
                    VaultRow(name: vault.name, systemImage: "folder", isOpen: state.openVault == .local(vault.name),
                             detail: nil)
                }
                .buttonStyle(RowButtonStyle())
                .contextMenu {
                    Button { prompt = .rename(vault) } label: { Label("Rename", systemImage: "pencil") }
                    Button(role: .destructive) { deleting = vault } label: { Label("Delete", systemImage: "trash") }
                }
                .swipeActions {
                    Button(role: .destructive) { deleting = vault } label: { Label("Delete", systemImage: "trash") }
                    Button { prompt = .rename(vault) } label: { Label("Rename", systemImage: "pencil") }
                }
            }
            if state.library.localVaults.isEmpty {
                Button { prompt = .newVault } label: { Label("New Vault", systemImage: "folder.badge.plus") }
            }
        } header: {
            Text(UIDevice.current.userInterfaceIdiom == .pad ? "On This iPad" : "On This iPhone")
        } footer: {
            Text("Also in the Files app, under \(UIDevice.current.userInterfaceIdiom == .pad ? String(localized: "On My iPad") : String(localized: "On My iPhone")) › Andesite.")
        }
    }

    // MARK: Server

    @ViewBuilder private var serverSection: some View {
        let cloud = model.cloud
        Section {
            if !cloud.isConnected {
                Button { state.showsSettings = true } label: {
                    Label("Connect to an Andesite Server…", systemImage: "server.rack")
                }
            } else if let vaults = cloud.vaults {
                ForEach(vaults, id: \.self) { name in
                    Button { Task { await state.open(.cloud(name)) } } label: {
                        VaultRow(name: name, systemImage: "externaldrive.connected.to.line.below",
                                 isOpen: state.openVault == .cloud(name), detail: detail(forCloud: name))
                    }
                    .buttonStyle(RowButtonStyle())
                    .contextMenu {
                        if state.hasLocalCopy(ofCloudVault: name) {
                            Button(role: .destructive) { removingCopy = name } label: {
                                Label("Remove Downloaded Copy", systemImage: "xmark.bin")
                            }
                        }
                    }
                }
                if vaults.isEmpty { Text("The server has no vaults yet.").foregroundStyle(.secondary) }
            } else {
                HStack {
                    ProgressView()
                    Text("Listing vaults…").foregroundStyle(.secondary)
                }
            }
            if let error = cloud.listError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } header: {
            if cloud.isConnected { Text(verbatim: cloud.displayName) } else { Text("Andesite Server") }
        } footer: {
            if cloud.isConnected {
                Text("Server vaults are kept on this device and work offline; changes sync when the server can be reached.")
            }
        }
    }

    /// Whether the vault is on this device yet (it works offline once it is).
    private func detail(forCloud name: String) -> String? {
        state.openVault == .cloud(name) || state.hasLocalCopy(ofCloudVault: name) ? nil : String(localized: "Not downloaded yet")
    }

    // MARK: Actions

    private func commit(_ prompt: NamePrompt, _ name: String) async {
        do {
            switch prompt {
            case .newVault:
                let url = try state.library.create(named: name)
                await state.open(.local(url.lastPathComponent))
            case .rename(let vault):
                guard await state.closeIfOpen(.local(vault.name)) else { return }
                try state.library.rename(vault, to: name)
            case .newServerVault:
                guard let server = model.cloud.server else { return }
                let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                try await model.sync.createRemoteVault(trimmed, server: server, token: model.cloud.token)
                await model.cloud.refresh()
            }
        } catch let error as VaultLibrary.LibraryError {
            model.errorMessage = error.localizedDescription
        } catch {
            model.errorMessage = String(localized: "That didn’t work. \(VaultModel.describe(error))")
        }
    }

    private func delete(_ vault: VaultLibrary.LocalVault) async {
        guard await state.closeIfOpen(.local(vault.name)) else { return }
        do { try state.library.delete(vault) } catch {
            model.errorMessage = "“\(vault.name)” couldn’t be deleted. \(error.localizedDescription)"
        }
    }
}

private struct VaultRow: View {
    let name: String
    let systemImage: String
    let isOpen: Bool
    let detail: String?

    var body: some View {
        HStack {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).foregroundStyle(.primary)
                    if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
                }
            } icon: {
                Image(systemName: systemImage).foregroundStyle(.tint)
            }
            .foregroundStyle(.primary)
            Spacer()
            if isOpen {
                Image(systemName: "checkmark").foregroundStyle(.tint).accessibilityHidden(true)
            }
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
        // The check marks the open vault: a state, not a second action.
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }
}

/// What a name prompt is for.
enum NamePrompt: Identifiable, Equatable {
    case newVault
    case rename(VaultLibrary.LocalVault)
    case newServerVault

    var id: String {
        switch self {
        case .newVault: "new"
        case .rename(let vault): "rename:" + vault.name
        case .newServerVault: "server"
        }
    }

    var title: String {
        switch self {
        case .newVault: String(localized: "New Vault")
        case .rename: String(localized: "Rename Vault")
        case .newServerVault: String(localized: "New Server Vault")
        }
    }

    var initial: String {
        if case .rename(let vault) = self { return vault.name }
        return ""
    }
}

extension View {
    /// An alert with a text field for naming a vault.
    func namePrompt(_ prompt: Binding<NamePrompt?>, commit: @escaping (NamePrompt, String) async -> Void) -> some View {
        modifier(NamePromptModifier(prompt: prompt, commit: commit))
    }
}

private struct NamePromptModifier: ViewModifier {
    @Binding var prompt: NamePrompt?
    let commit: (NamePrompt, String) async -> Void
    @State private var name = ""

    func body(content: Content) -> some View {
        content
            .alert(prompt?.title ?? "", isPresented: Binding(get: { prompt != nil }, set: { if !$0 { prompt = nil } })) {
                TextField("Name", text: $name)
                Button("Cancel", role: .cancel) { prompt = nil }
                Button("OK") {
                    guard let current = prompt else { return }
                    let value = name
                    prompt = nil
                    Task { await commit(current, value) }
                }
            }
            .onChange(of: prompt) { _, value in name = value?.initial ?? "" }
    }
}
