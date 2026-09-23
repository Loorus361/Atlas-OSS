import SwiftUI

struct RosieWorkspaceContent: View {
    let workspace: FeedingWorkspace
    let page: WorkspacePage
    let navigate: (WorkspacePage) -> Void
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                switch page {
                case .overview:
                    SectionHeading(title: "Übersicht", eyebrow: "Rosie · \(DayKey.display(workspace.today))")
                    ActiveFeedingSection(workspace: workspace, navigate: navigate)
                    MedicationTodayCard(workspace: workspace)
                case .rosie(.feeding):
                    HStack {
                        SectionHeading(title: "Futter", eyebrow: "Heute · \(DayKey.display(workspace.today))")
                        Spacer()
                        Button("Verlauf", systemImage: "clock") { navigate(.rosie(.history)) }
                            .buttonStyle(AtlasButtonStyle(compact: true))
                    }
                    ActiveFeedingSection(workspace: workspace, navigate: navigate)
                    FeedingPlanSection(workspace: workspace)
                    FeedingDayHistory(workspace: workspace)
                case .rosie(.history):
                    FeedingDayHeader(workspace: workspace)
                    FeedingDayHistory(workspace: workspace)
                    MedicationHistory(workspace: workspace)
                case .rosie(.medications):
                    MedicationPage(workspace: workspace)
                case .rosie(.walks), .rosie(.appointments), .rosie(.insurance):
                    ContentUnavailableView("Noch nicht eingerichtet", systemImage: page.symbol,
                        description: Text("Für diesen Bereich sind noch keine Funktionen eingerichtet."))
                case .settings:
                    EmptyView() // Settings are composed by AtlasRoot.
                }
            }.frame(maxWidth: 1080, alignment: .leading).padding(28).frame(maxWidth: .infinity, alignment: .topLeading)
        }.id(page)
    }
}
