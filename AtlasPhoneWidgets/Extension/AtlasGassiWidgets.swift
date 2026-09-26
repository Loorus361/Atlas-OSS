import SwiftUI
import WidgetKit

@main
struct AtlasGassiWidgets: WidgetBundle {
    var body: some Widget {
        GassiLiveActivityView()
        GassiControlWidget()
    }
}
