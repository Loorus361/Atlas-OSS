import SwiftUI

/// Consistent pointer and keyboard buttons; color does not depend on macOS accent settings.
struct AtlasButtonStyle: ButtonStyle {
    var prominent = false
    var compact = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12 : 13, weight: .semibold))
            .padding(.horizontal, compact ? 10 : 15)
            .frame(minHeight: compact ? 30 : 38)
            .foregroundStyle(prominent ? Color.white : Palette.ink)
            .background(prominent ? Palette.blue : Color.white, in: .rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(prominent ? Color.clear : Palette.line) }
            .brightness(configuration.isPressed ? -0.06 : 0)
            .opacity(enabled ? 1 : 0.45)
            .contentShape(.rect(cornerRadius: 8))
    }
}
