import SwiftUI
import Combine

struct AtlasRoot: View {
    @State private var workspace = FeedingWorkspace()
    @State private var area = WorkspaceArea.rosie
    @State private var page = WorkspacePage.overview
    @Environment(\.scenePhase) private var phase
    private let midnightCheck = Timer.publish(every: 60, on: .main, in: .common).autoconnect()
    @State private var lastToday = DayKey.string(Date())
    var body: some View {
        WorkspaceLayout(area: area, page: page, selectPage: navigate, selectArea: selectArea) {
            if page == .settings {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        SectionHeading(title: "Einstellungen", eyebrow: "Atlas")
                        FeedingDataPage(workspace: workspace)
                    }.frame(maxWidth: 1080, alignment: .leading).padding(28)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            } else if area == .rosie {
                RosieWorkspaceContent(workspace: workspace, page: page, navigate: navigate)
            } else {
                ContentUnavailableView {
                    Label(area.rawValue, systemImage: area.symbol)
                } description: {
                    Text("Inhalte und Funktionen sind noch nicht festgelegt.")
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
            .environment(\.locale, Locale(identifier: "de_DE"))
            .foregroundStyle(Palette.ink)
            .task { workspace.load() }
            .onReceive(midnightCheck) { _ in refreshDay() }
            .onChange(of: phase) { _, value in if value == .active { refreshDay() } }
            .alert("Daten prüfen", isPresented: Binding(get: { workspace.error != nil }, set: { if !$0 { workspace.clearError() } })) {
                Button("OK") { workspace.clearError() }
            } message: { Text(workspace.error ?? "") }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let text = workspace.notice {
                    HStack {
                        Label(text, systemImage: "checkmark.circle")
                        Spacer()
                        Button("Schließen", systemImage: "xmark") { workspace.clearNotice() }.labelStyle(.iconOnly)
                    }.font(.callout).padding(12).background(.white)
                }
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
