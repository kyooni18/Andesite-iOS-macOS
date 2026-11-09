import SwiftUI
import AndesiteCore

/// The last sync's result, and Sync Now.
struct SyncStatusRow: View {
    @Environment(VaultModel.self) private var model

    var body: some View {
        let sync = model.sync
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) { status(sync) }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            Button {
                sync.syncNow()
            } label: {
                if sync.isSyncing {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Syncing…")
                    }
                } else {
                    Text("Sync Now")
                }
            }
            .disabled(sync.isSyncing)
        }
    }

    @ViewBuilder private func status(_ sync: SyncController) -> some View {
        switch sync.lastOutcome {
        case nil:
            Text(sync.isSyncing ? "Syncing for the first time…" : "Not synced yet.")
                .foregroundStyle(.secondary)
        case .succeeded(let date, let report):
            Text("Last synced at \(date.formatted(date: .omitted, time: .shortened)).")
            ForEach(details(report), id: \.self) {
                Text($0).font(.caption).foregroundStyle(.secondary)
            }
        case .failed(let date, let message):
            Label("Couldn’t sync at \(date.formatted(date: .omitted, time: .shortened)).",
                  systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func details(_ r: SyncReport) -> [String] {
        var lines: [String] = []
        if r.received == 0, r.sent == 0 {
            lines.append(String(localized: "Everything was already up to date."))
        } else {
            lines.append(String(localized: "Received \(r.received), sent \(r.sent) changes."))
        }
        if r.conflicts > 0 {
            lines.append("\(r.conflicts) note\(r.conflicts == 1 ? " was" : "s were") edited in both places; both versions are kept as separate notes.")
        }
        if r.pending > 0 {
            lines.append("\(r.pending) note\(r.pending == 1 ? "" : "s") couldn’t sync yet and will be retried.")
        }
        return lines
    }
}
