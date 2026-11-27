import SwiftUI

/// The inline table editor: each cell is a field, with menus on the columns
/// (alignment, insert, delete) and the rows. Done hands the table back; the
/// presenter writes it into the document.
struct TableEditorView: View {
    @State private var table: MarkdownTable
    let onDone: (MarkdownTable) -> Void
    let onCancel: () -> Void

    init(table: MarkdownTable, onDone: @escaping (MarkdownTable) -> Void, onCancel: @escaping () -> Void) {
        _table = State(initialValue: table)
        self.onDone = onDone
        self.onCancel = onCancel
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Text(String(localized: "Edit Table", bundle: .module)).fontWeight(.semibold)
                Spacer()
                Button(String(localized: "Cancel", bundle: .module), action: onCancel)
                Button(String(localized: "Done", bundle: .module)) { onDone(table) }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal)
            .padding(.top, 8)
            Divider()
            VStack(alignment: .leading, spacing: 16) {
                ScrollView([.horizontal, .vertical]) {
                    Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 8) {
                        GridRow {
                            Color.clear.frame(width: 28, height: 28)
                            ForEach(table.header.indices, id: \.self) { column in
                                HStack(spacing: 4) {
                                    TextField(String(localized: "Column \(column + 1)", bundle: .module),
                                              text: headerBinding(column))
                                        .textFieldStyle(.roundedBorder)
                                        .fontWeight(.semibold)
                                    columnMenu(column)
                                }
                                .frame(width: 180)
                            }
                        }
                        ForEach(table.rows.indices, id: \.self) { row in
                            GridRow {
                                rowMenu(row)
                                ForEach(table.header.indices, id: \.self) { column in
                                    TextField("", text: cellBinding(row, column))
                                        .textFieldStyle(.roundedBorder)
                                        .frame(width: 180)
                                }
                            }
                        }
                    }
                    .padding(.horizontal)
                }
                HStack {
                    Button(String(localized: "Add Row", bundle: .module)) { table.insertRow(at: table.rows.count) }
                    Button(String(localized: "Add Column", bundle: .module)) { table.insertColumn(at: table.columnCount) }
                    Spacer()
                }
                .padding(.horizontal)
                .padding(.bottom, 8)
            }
        }
    }

    private func headerBinding(_ column: Int) -> Binding<String> {
        Binding(get: { table.header[column] }, set: { table.header[column] = $0 })
    }

    private func cellBinding(_ row: Int, _ column: Int) -> Binding<String> {
        Binding(get: { table.rows[row][column] }, set: { table.rows[row][column] = $0 })
    }

    private func columnMenu(_ column: Int) -> some View {
        Menu {
            ForEach(MarkdownTable.Alignment.allCases, id: \.self) { alignment in
                Button(alignment.title) { table.alignments[column] = alignment }
            }
            Divider()
            Button(String(localized: "Insert Column Left", bundle: .module)) { table.insertColumn(at: column) }
            Button(String(localized: "Insert Column Right", bundle: .module)) { table.insertColumn(at: column + 1) }
            Button(String(localized: "Delete Column", bundle: .module), role: .destructive) { table.removeColumn(at: column) }
                .disabled(table.columnCount <= 1)
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .fixedSize()
    }

    private func rowMenu(_ row: Int) -> some View {
        Menu {
            Button(String(localized: "Insert Row Above", bundle: .module)) { table.insertRow(at: row) }
            Button(String(localized: "Insert Row Below", bundle: .module)) { table.insertRow(at: row + 1) }
            Button(String(localized: "Delete Row", bundle: .module), role: .destructive) { table.removeRow(at: row) }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .fixedSize()
    }
}

private extension MarkdownTable.Alignment {
    var title: String {
        switch self {
        case .none: String(localized: "Default Alignment", bundle: .module)
        case .left: String(localized: "Align Left", bundle: .module)
        case .center: String(localized: "Align Center", bundle: .module)
        case .right: String(localized: "Align Right", bundle: .module)
        }
    }
}
