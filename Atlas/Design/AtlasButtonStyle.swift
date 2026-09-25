import SwiftUI

/// Native bordered buttons in two sizes. Prominent buttons use the app accent.
struct AtlasButtonStyle: PrimitiveButtonStyle {
    var prominent = false
    var compact = false
    @ViewBuilder func makeBody(configuration: Configuration) -> some View {
        let button = Button(role: configuration.role, action: configuration.trigger) { configuration.label }
            .controlSize(compact ? .regular : .large)
        if prominent { button.buttonStyle(.borderedProminent) } else { button.buttonStyle(.bordered) }
    }
}
