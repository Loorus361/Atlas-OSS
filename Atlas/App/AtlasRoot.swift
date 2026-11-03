import SwiftUI
import AppKit
import Combine

struct AtlasRoot: View {
    let workspace: FeedingWorkspace
    @State private var area = WorkspaceArea.rosie
    @State private var page = WorkspacePage.overview
    @State private var noteArea: NoteArea?
    @Environment(\.scenePhase) private var phase
    @Environment(CareModel.self) private var care
    @Environment(PrivateModel.self) private var personal
    @Environment(HealthModel.self) private var health
    private let midnightCheck = Timer.publish(every: 60, on: .main, in: .common).autoconnect()
    @State private var lastToday = DayKey.string(Date())
    var body: some View {
        WorkspaceLayout(area: area, page: page, subtitle: subtitle, selectPage: navigate, selectArea: selectArea) {
            Group {
                if page == .overview {
                    AtlasDashboard(workspace: workspace, navigate: navigate, openNotes: { selected in
                        noteArea = selected; page = .notes
                    })
                } else if page == .notes {
                    NotesPage(area: $noteArea)
                } else if page == .trash {
                    TrashPage()
                } else if area == .rosie {
                    RosieWorkspaceContent(workspace: workspace, page: page, navigate: navigate)
                } else if case .personal(let destination) = page {
                    PrivateWorkspaceContent(page: destination)
                } else if case .health(let destination) = page {
                    HealthWorkspaceContent(page: destination)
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
            .task {
                workspace.load()
                #if DEBUG
                await openCheckPage()
                #endif
            }
            .onReceive(midnightCheck) { _ in refreshDay() }
            .onChange(of: phase) { _, value in if value == .active { refreshDay() } }
            .alert("Daten prüfen", isPresented: Binding(get: { workspace.error != nil }, set: { if !$0 { workspace.clearError() } })) {
                Button("OK") { workspace.clearError() }
            } message: { Text(workspace.error ?? "") }
    }
    private var subtitle: String {
        switch page {
        case .overview: DayKey.display(workspace.today)
        case .notes: noteArea?.title ?? "Alle Bereiche"
        case .trash: "Nach \(NoteTrash.retentionDays) Tagen endgültig entfernt"
        case .rosie(.history), .rosie(.medications), .rosie(.walks): "\(area.rawValue) · \(DayKey.display(workspace.selectedDay))"
        default: "\(area.rawValue) · \(DayKey.display(workspace.today))"
        }
    }
    private func navigate(_ destination: WorkspacePage) {
        page = destination
        switch destination {
        case .rosie: area = .rosie
        case .personal: area = .personal
        case .health: area = .health
        case .notes: noteArea = nil
        default: break
        }
        if [.overview, .rosie(.feeding), .rosie(.medications)].contains(destination), !workspace.isToday {
            workspace.select(workspace.today)
        }
    }
    private func selectArea(_ destination: WorkspaceArea) {
        area = destination
        navigate(destination.pages.first ?? .overview)
    }
    #if DEBUG
    /// Prüfhilfe für Bildschirmfotos ohne Klicken: `-atlas-page gassi|verlauf|pflege|gewicht|einnahmen|mein-gewicht|erstattungen|rechnungen`, `-atlas-day JJJJ-MM-TT`,
    /// `-atlas-size BREITExHÖHE` und `-atlas-dark`.
    private func openCheckPage() async {
        let arguments = ProcessInfo.processInfo.arguments
        func value(_ flag: String) -> String? {
            arguments.firstIndex(of: flag).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
        }
        switch value("-atlas-page") {
        case "notizen": navigate(.notes)
        case "gassi": navigate(.rosie(.walks))
        case "verlauf": navigate(.rosie(.history))
        case "pflege": navigate(.rosie(.care))
        case "gewicht": navigate(.rosie(.weight))
        case "einnahmen": area = .personal; navigate(.personal(.intakes))
        case "mein-gewicht": area = .personal; navigate(.personal(.weight))
        case "erstattungen": area = .health; navigate(.health(.overview))
        case "rechnungen": area = .health; navigate(.health(.invoices))
        case "goae": area = .health; navigate(.health(.goae))
        default: break
        }
        if let day = value("-atlas-day"), DayKey.date(day) != nil { workspace.select(day) }
        if arguments.contains("-atlas-dark") { NSApp.appearance = NSAppearance(named: .darkAqua) }
        if let size = value("-atlas-size")?.split(separator: "x").compactMap({ Double($0) }), size.count == 2 {
            // Erst nach der Fensterwiederherstellung, sonst setzt AppKit die gespeicherte Größe zurück.
            try? await Task.sleep(for: .seconds(1))
            NSApp.windows.first { $0.isVisible }?.setContentSize(NSSize(width: size[0], height: size[1]))
        }
    }
    #endif

    private func refreshDay() {
        if CareDay.string(.now) != care.today { care.refreshDay() }
        if PrivateDay.string(.now) != personal.today { personal.refreshDay() }
        health.refreshDay()
        // Futtertag wechselt um 04:00 (Issue #61): Erfassungskarte neu berechnen.
        if workspace.feedingDay != workspace.activeKey { workspace.select(workspace.selectedDay) }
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
