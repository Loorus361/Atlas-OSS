import SwiftUI
import Combine

struct AtlasRoot: View {
    @State private var workspace = FeedingWorkspace()
    @State private var demo = DemoSession()
    @Environment(\.scenePhase) private var phase
    private let midnightCheck = Timer.publish(every: 60, on: .main, in: .common).autoconnect()
    @State private var lastToday = DayKey.string(Date())
    var body: some View {
        WorkspaceLayout(session: demo, style: .focus, feedingWorkspace: workspace)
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
    private func refreshDay() {
        let today = workspace.today
        guard today != lastToday else { return }
        if workspace.selectedDay == lastToday { workspace.select(today) }
        lastToday = today
    }
}
