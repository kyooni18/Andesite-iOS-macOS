import SwiftUI
import UniformTypeIdentifiers
import AndesiteCore

/// The left sidebar: new note, new folder and the sort order on top, then
/// search, recent notes and the vault's files as a tree; the vault (a menu
/// to switch, with the vault's actions) and Settings at the bottom.
struct SidebarPanel: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model
    let isPersistent: Bool
    /// The screen's insets (status bar, home indicator, notch): the panel
    /// itself reaches the edges.
    let safeArea: EdgeInsets
    @State private var importsFiles = false
    @FocusState private var searchFocused: Bool
    private let tree = TreeOptionsStorage()

    var body: some View {
        @Bindable var sidebar = model.sidebar
        VStack(spacing: 0) {
            header
            searchField(text: $sidebar.searchQuery)
            List {
                Group {
                    if !sidebar.searchQuery.isEmpty {
                        SearchResultsList(query: sidebar.searchQuery)
                    } else {
                        RecentNotesSection()
                        Section("Files") {
                            OutlineRows(nodes: model.tree(tree.options), depth: 0)
                            if model.documents.isEmpty && model.files.isEmpty && model.indexState == .ready {
                                Text("No notes yet.").foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                // Flat rows on the panel, as in the Mac's sidebar.
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 12))
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 40)
            .scrollContentBackground(.hidden)
            .overlay { if model.indexState == .indexing && model.documents.isEmpty { IndexingView() } }
            .refreshable { await model.refreshFromDisk() }
            .dropDestination(for: URL.self) { urls, _ in
                Task { await model.importItems(urls, into: "") }
                return !urls.isEmpty
            }
            footer
        }
        .padding(.top, safeArea.top)
        // The home indicator's inset: the window's, which never includes
        // the keyboard (the screen's does while it is up).
        .padding(.bottom, Self.windowBottomInset ?? safeArea.bottom)
        .padding(.leading, safeArea.leading)
        .background {
            // The shadow belongs to the panel, not to every row in it.
            Color(uiColor: .secondarySystemBackground)
                .shadow(color: .black.opacity(isPersistent ? 0.025 : 0.06), radius: isPersistent ? 6 : 12, x: isPersistent ? 1 : 5)
                .ignoresSafeArea()
        }
        .overlay(alignment: .trailing) {
            Rectangle().fill(Color.primary.opacity(0.055)).frame(width: 0.5).ignoresSafeArea()
        }
        .fileImporter(isPresented: $importsFiles, allowedContentTypes: [.item, .folder], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            Task { await model.importItems(urls, into: model.currentFolder) }
        }
    }

    private static var windowBottomInset: CGFloat? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)?.safeAreaInsets.bottom
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 0) {
            BarButton(systemImage: "square.and.pencil", label: "New Note") {
                Task {
                    await model.createUntitledDocument(in: model.currentFolder)
                    state.showEditor()
                }
            }
            BarButton(systemImage: "folder.badge.plus", label: "New Folder") { model.beginNewItem(.folder, in: model.currentFolder) }
            Spacer(minLength: 4)
            SortMenu()
        }
        .padding(.horizontal, 8)
        .padding(.top, 4)
    }

    private func searchField(text: Binding<String>) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search notes or #tags", text: text)
                .focused($searchFocused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !text.wrappedValue.isEmpty {
                Button { text.wrappedValue = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear Search")
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 36)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.bottom, 4)
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 4) {
            VaultSwitcher(importsFiles: $importsFiles)
            Spacer(minLength: 4)
            BarButton(systemImage: "gearshape", label: "Settings") { state.showsSettings = true }
        }
        .padding(.horizontal, 8)
        .overlay(alignment: .top) { Divider() }
    }
}

/// The vault's name; a menu of the vault's actions and every vault (local
/// and on the server) to switch to.
private struct VaultSwitcher: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model
    @Binding var importsFiles: Bool

    var body: some View {
        Menu {
            Section {
                Button { state.showGraph() } label: { Label("Graph", systemImage: "point.3.connected.trianglepath.dotted") }
                Button { importsFiles = true } label: { Label("Import Files…", systemImage: "square.and.arrow.down") }
                if model.sync.isConfigured {
                    Button { model.sync.syncNow() } label: { Label("Sync Now", systemImage: "arrow.triangle.2.circlepath") }
                }
            }
            Section(UIDevice.current.userInterfaceIdiom == .pad ? "On This iPad" : "On This iPhone") {
                ForEach(state.library.localVaults) { vault in
                    vaultButton(.local(vault.name), systemImage: "folder")
                }
            }
            if model.cloud.isConnected, let vaults = model.cloud.vaults, !vaults.isEmpty {
                Section(model.cloud.displayName) {
                    ForEach(vaults, id: \.self) { name in
                        vaultButton(.cloud(name), systemImage: "externaldrive.connected.to.line.below")
                    }
                }
            }
            Section {
                Button { state.showsVaultManager = true } label: { Label("Manage Vaults…", systemImage: "square.stack") }
                Button { Task { await state.closeVault() } } label: { Label("Close Vault", systemImage: "xmark.circle") }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: state.openVault?.isCloud == true ? "externaldrive.connected.to.line.below" : "folder")
                    .foregroundStyle(.secondary)
                Text(model.vaultName ?? state.openVault?.name ?? String(localized: "Vault"))
                    .font(.headline)
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 6)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityLabel("Vault: \(model.vaultName ?? String(localized: "none")). Switch Vault")
    }

    private func vaultButton(_ ref: VaultRef, systemImage: String) -> some View {
        Button { Task { await state.open(ref) } } label: {
            if state.openVault == ref {
                Label(ref.name, systemImage: "checkmark")
            } else {
                Label(ref.name, systemImage: systemImage)
            }
        }
    }
}

/// How the file tree is ordered.
private struct SortMenu: View {
    @AppStorage("treeSort") private var sort = TreeOptions.Sort.name
    @AppStorage("treeReversed") private var reversed = false
    @AppStorage("treeFoldersFirst") private var foldersFirst = true
    @AppStorage("treeShowsOtherFiles") private var showsOtherFiles = false

    var body: some View {
        Menu {
            Picker("Sort By", selection: $sort) {
                ForEach(TreeOptions.Sort.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.inline)
            Section {
                Toggle(sort == .name ? "Z to A" : "Oldest First", isOn: $reversed)
                Toggle("Folders on Top", isOn: $foldersFirst)
                Toggle("Show Other Files", isOn: $showsOtherFiles)
            }
        } label: {
            Image(systemName: "arrow.up.arrow.down")
                .font(.system(size: 17))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityLabel("Sort By")
    }
}
