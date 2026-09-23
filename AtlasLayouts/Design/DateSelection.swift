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
            VStack(alignment: .trailing, spacing: 12) {
                DatePicker("Datum", selection: $date,
                    in: (lowerBound ?? .distantPast)...(upperBound ?? .distantFuture), displayedComponents: .date)
                    .datePickerStyle(.graphical).labelsHidden()
                    .environment(\.locale, Locale(identifier: "de_DE"))
                    .environment(\.calendar, DayKey.calendar)
                    .environment(\.timeZone, DayKey.calendar.timeZone)
                Button("Fertig") { showing = false }.keyboardShortcut(.defaultAction)
            }.padding(16)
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

/// A readable time in forms; the native editor stays inside a compact popover.
struct AtlasTimeButton: View {
    @Binding var time: Date
    @State private var showing = false
    var body: some View {
        Button { showing.toggle() } label: {
            Label(DayKey.time(time), systemImage: "clock").monospacedDigit()
        }
        .buttonStyle(AtlasButtonStyle(compact: true))
        .accessibilityLabel("Uhrzeit ändern, \(DayKey.time(time))")
        .popover(isPresented: $showing) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Uhrzeit ändern").font(.headline)
                DatePicker("Uhrzeit", selection: $time, displayedComponents: .hourAndMinute)
                    .labelsHidden().datePickerStyle(.field).controlSize(.large)
                    .environment(\.locale, Locale(identifier: "de_DE"))
                    .environment(\.calendar, DayKey.calendar)
                    .environment(\.timeZone, DayKey.calendar.timeZone)
                Button("Fertig") { showing = false }
                    .buttonStyle(AtlasButtonStyle()).keyboardShortcut(.defaultAction)
            }.padding(20)
        }
    }
}
