import SwiftUI

/// Abgleichsanzeige in der Fensterleiste: Farbpunkt mit Text, Klick öffnet die Details (docs/SYNC.md).
struct MacSyncStatus: View {
    @Environment(NotesModel.self) private var model
    @State private var open = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            let s = model.sync.snapshot
            Button { open.toggle() } label: {
                HStack(spacing: 6) {
                    Circle().fill(color(SyncHealth.evaluate(s, now: context.date))).frame(width: 8, height: 8)
                    Text(SyncHealth.label(s, now: context.date)).font(.callout).foregroundStyle(Palette.muted)
                }
            }
            .buttonStyle(.plain)
            .help("System & Synchronisation")
            .accessibilityLabel("Abgleich: \(SyncHealth.label(s, now: context.date))")
        }
        .popover(isPresented: $open, arrowEdge: .bottom) { MacSyncDetail().frame(width: 360) }
    }

    private func color(_ health: SyncHealth) -> Color {
        switch health {
        case .good: .green
        case .attention: .yellow
        case .problem: .red
        }
    }
}

struct MacSyncDetail: View {
    @Environment(NotesModel.self) private var model

    private var sync: SyncEngine { model.sync }

    var body: some View {
        Form {
            Section("Notizen") {
                LabeledContent("Status", value: SyncHealth.label(sync.snapshot, now: .now))
                LabeledContent("Letzter Abgleich", value: sync.snapshot.lastSuccess.map(format) ?? "–")
                LabeledContent("Letzter Versuch", value: sync.lastAttempt.map(format) ?? "–")
                LabeledContent("Ausstehend", value: "\(sync.snapshot.pending)")
                LabeledContent("Konflikte", value: "\(sync.snapshot.conflicts)")
                if let error = sync.lastError {
                    Text(error).font(.callout).foregroundStyle(Palette.muted)
                }
                HStack {
                    Spacer()
                    if sync.isSyncing { ProgressView().controlSize(.small) }
                    Button("Jetzt abgleichen") { Task { await sync.syncNow() } }
                }
            }
            Section("Konto") {
                LabeledContent("Abgleich", value: "iCloud")
                Text("Verwendet das iCloud-Konto, mit dem dieser Mac angemeldet ist.")
                    .font(.callout).foregroundStyle(Palette.muted)
            }
        }
        .formStyle(.grouped)
    }

    private func format(_ date: Date) -> String {
        date.formatted(date: Calendar.current.isDateInToday(date) ? .omitted : .abbreviated, time: .standard)
    }
}
