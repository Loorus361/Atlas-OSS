import SwiftUI

/// Experimental direct input. The accepted AtlasTimeButton remains available on main.
struct AtlasTimeInput: View {
    @Binding var time: Date
    @Binding var valid: Bool
    @State private var hour = ""
    @State private var minute = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                AtlasTimePart(text: $hour, label: "Stunde", limit: 23)
                Text(":").font(.title2).foregroundStyle(Palette.muted)
                AtlasTimePart(text: $minute, label: "Minute", limit: 59)
                Text("Uhr").font(.callout).foregroundStyle(Palette.muted)
            }.fixedSize(horizontal: true, vertical: false)
            if !valid {
                Text("Gültige Uhrzeit von 00:00 bis 23:59 eingeben.")
                    .font(.caption).foregroundStyle(.red)
            }
        }
        .onAppear { sync() }
        .onChange(of: hour) { _, _ in update() }
        .onChange(of: minute) { _, _ in update() }
        .onChange(of: time) { _, value in
            if TimeEntry.resolve(hour: hour, minute: minute, on: value) != value { sync() }
        }
    }
    private func sync() {
        hour = String(format: "%02d", DayKey.calendar.component(.hour, from: time))
        minute = String(format: "%02d", DayKey.calendar.component(.minute, from: time))
        valid = true
    }
    private func update() {
        guard let value = TimeEntry.resolve(hour: hour, minute: minute, on: time) else { valid = false; return }
        valid = true
        if value != time { time = value }
    }
}

private struct AtlasTimePart: View {
    @Binding var text: String
    let label: String
    let limit: Int
    var body: some View {
        TextField(label, text: $text)
            .labelsHidden()
            .font(.system(size: 22, weight: .medium)).monospacedDigit()
            .multilineTextAlignment(.center).textFieldStyle(.plain)
            .padding(.vertical, 8).frame(width: 54)
            .background(.white, in: .rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.line) }
            .accessibilityLabel(label)
            .onKeyPress(.upArrow) { step(1); return .handled }
            .onKeyPress(.downArrow) { step(-1); return .handled }
    }
    private func step(_ delta: Int) {
        let value = min(limit, max(0, Int(text) ?? 0))
        text = String(format: "%02d", (value + delta + limit + 1) % (limit + 1))
    }
}
