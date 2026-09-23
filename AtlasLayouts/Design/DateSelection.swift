import SwiftUI

/// Calendar stays behind a readable date button instead of exposing date segments.
struct AtlasDateButton: View {
    @Binding var date: Date
    var lowerBound: Date? = nil
    var upperBound: Date? = nil
    var title: String? = nil
    var labelWidth: CGFloat? = nil
    @State private var showing = false
    var body: some View {
        Button { showing.toggle() } label: {
            Label(title ?? DayKey.display(DayKey.string(date)), systemImage: "calendar")
                .frame(width: labelWidth)
        }
        .buttonStyle(AtlasButtonStyle(compact: true))
        .popover(isPresented: $showing) {
            AtlasCalendar(selection: $date, lowerBound: lowerBound, upperBound: upperBound) {
                showing = false
            }
        }
    }
}

struct AtlasInput: ViewModifier {
    func body(content: Content) -> some View {
        content.textFieldStyle(.plain).padding(.horizontal, 12).padding(.vertical, 10)
            .background(.white, in: .rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.line) }
    }
}
