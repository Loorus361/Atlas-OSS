import SwiftUI

struct AtlasCalendar: View {
    @Binding var selection: Date
    let lowerBound: Date?
    let upperBound: Date?
    let selected: () -> Void
    @State private var month: CalendarMonth

    init(selection: Binding<Date>, lowerBound: Date?, upperBound: Date?, selected: @escaping () -> Void) {
        _selection = selection
        self.lowerBound = lowerBound
        self.upperBound = upperBound
        self.selected = selected
        _month = State(initialValue: CalendarMonth(containing: selection.wrappedValue))
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text(month.start.formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "de_DE"))))
                    .font(.title3.weight(.semibold))
                Spacer()
                Button { month = month.shifted(-1) } label: { Image(systemName: "chevron.left") }
                    .accessibilityLabel("Vorheriger Monat")
                    .disabled(!month.shifted(-1).intersects(lower: lowerBound, upper: upperBound))
                Button { month = month.shifted(1) } label: { Image(systemName: "chevron.right") }
                    .accessibilityLabel("Nächster Monat")
                    .disabled(!month.shifted(1).intersects(lower: lowerBound, upper: upperBound))
            }.buttonStyle(AtlasButtonStyle(compact: true))
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(38), spacing: 4), count: 7), spacing: 4) {
                ForEach(["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"], id: \.self) { day in
                    Text(day).font(.caption.weight(.medium)).foregroundStyle(Palette.muted).frame(height: 24)
                }
                ForEach(month.days, id: \.self) { day in
                    AtlasCalendarDay(day: day, selected: DayKey.string(day) == DayKey.string(selection),
                        inMonth: month.contains(day), enabled: CalendarMonth.allows(day, lower: lowerBound, upper: upperBound)) {
                        selection = day
                        selected()
                    }
                }
            }
            Divider()
            HStack {
                Text("Datum auswählen").font(.caption).foregroundStyle(Palette.muted)
                Spacer()
                Button("Heute") { selection = DayKey.calendar.startOfDay(for: Date()); selected() }
                    .buttonStyle(AtlasButtonStyle(compact: true))
                    .disabled(!CalendarMonth.allows(Date(), lower: lowerBound, upper: upperBound))
            }
        }.padding(20).frame(width: 330)
    }
}

private struct AtlasCalendarDay: View {
    let day: Date
    let selected: Bool
    let inMonth: Bool
    let enabled: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(DayKey.calendar.component(.day, from: day), format: .number.grouping(.never))
                .font(.system(size: 14, weight: selected ? .semibold : .regular)).monospacedDigit()
                .frame(width: 38, height: 36)
                .foregroundStyle(selected ? Color.white : inMonth ? Palette.ink : Palette.muted)
                .background(selected ? Palette.blue : .clear, in: .rect(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(DayKey.calendar.isDateInToday(day) && !selected ? Palette.blue : .clear) }
                .contentShape(.rect)
        }
        .buttonStyle(.plain).disabled(!enabled).opacity(enabled ? 1 : 0.3)
        .accessibilityLabel(DayKey.display(DayKey.string(day)))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
