import SwiftUI
import Combine

struct AtlasRoot: View {
    let workspace: FeedingWorkspace
    @State private var area = WorkspaceArea.rosie
    @State private var page = WorkspacePage.overview
    @Environment(\.scenePhase) private var phase
    private let midnightCheck = Timer.publish(every: 60, on: .main, in: .common).autoconnect()
    @State private var lastToday = DayKey.string(Date())
    var body: some View {
        WorkspaceLayout(area: area, page: page, subtitle: subtitle, selectPage: navigate, selectArea: selectArea) {
            Group {
                if page == .notes {
                    NotesPage()
                } else if page == .trash {
                    TrashPage()
                } else if area == .rosie {
                    RosieWorkspaceContent(workspace: workspace, page: page, navigate: navigate)
                } else {
                    ContentUnavailableView {
                        Label(area.rawValue, systemImage: area.symbol)
                    } description: {
                        Text("Inhalte und Funktionen sind noch nicht festgelegt.")
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Palette.canvas)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let text = workspace.notice { NoticeBar(text: text, close: workspace.clearNotice) }
            }
        }
            .environment(\.locale, Locale(identifier: "de_DE"))
            .task { workspace.load() }
            .onReceive(midnightCheck) { _ in refreshDay() }
            .onChange(of: phase) { _, value in if value == .active { refreshDay() } }
            .alert("Daten prüfen", isPresented: Binding(get: { workspace.error != nil }, set: { if !$0 { workspace.clearError() } })) {
                Button("OK") { workspace.clearError() }
            } message: { Text(workspace.error ?? "") }
    }
    private var subtitle: String {
        switch page {
        case .notes: "Alle Bereiche"
        case .trash: "Nach \(NoteTrash.retentionDays) Tagen endgültig entfernt"
        case .rosie(.history), .rosie(.medications): "\(area.rawValue) · \(DayKey.display(workspace.selectedDay))"
        default: "\(area.rawValue) · \(DayKey.display(workspace.today))"
        }
    }
    private func navigate(_ destination: WorkspacePage) {
        page = destination
        if [.overview, .rosie(.feeding), .rosie(.medications)].contains(destination), !workspace.isToday {
            workspace.select(workspace.today)
        }
    }
    private func selectArea(_ destination: WorkspaceArea) {
        area = destination
        navigate(.overview)
    }
    private func refreshDay() {
        let today = workspace.today
        guard today != lastToday else { return }
        if workspace.selectedDay == lastToday { workspace.select(today) }
        lastToday = today
    }
}

/// Confirmation after a successful save, shown below the page content.
private struct NoticeBar: View {
    let text: String
    let close: () -> Void
    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack {
                Label(text, systemImage: "checkmark.circle").foregroundStyle(Palette.green)
                Spacer()
                Button("Schließen", systemImage: "xmark", action: close)
                    .labelStyle(.iconOnly).buttonStyle(.borderless)
            }
            .font(.callout).padding(.horizontal, 16).padding(.vertical, 10)
        }
        .background(.bar)
        // Confirmations are transient; errors use the alert instead.
        .task(id: text) {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { close() }
        }
    }
}
