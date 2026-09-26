import SwiftUI

struct RosieWorkspaceContent: View {
    let workspace: FeedingWorkspace
    let page: WorkspacePage
    let navigate: (WorkspacePage) -> Void
    var body: some View {
        Group {
            switch page {
            case .overview:
                PageScroll {
                    ActiveFeedingSection(workspace: workspace, navigate: navigate)
                    MedicationTodayCard(workspace: workspace)
                }
            case .rosie(.feeding):
                PageScroll {
                    ActiveFeedingSection(workspace: workspace, navigate: navigate)
                    FeedingPlanSection(workspace: workspace)
                    FeedingDayHistory(workspace: workspace)
                }
            case .rosie(.history):
                PageScroll {
                    FeedingDayHistory(workspace: workspace)
                    MedicationHistory(workspace: workspace)
                }
                .toolbar { FeedingDayNavigation(workspace: workspace) }
            case .rosie(.medications):
                PageScroll { MedicationPage(workspace: workspace) }
            case .rosie(.walks), .rosie(.appointments), .rosie(.insurance), .notes, .trash:
                ContentUnavailableView("Noch nicht eingerichtet", systemImage: page.symbol,
                    description: Text("Für diesen Bereich sind noch keine Funktionen eingerichtet."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Palette.canvas)
            }
        }
        .id(page)
    }
}
