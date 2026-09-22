import SwiftUI

struct NextAppointmentCard: View {
    let appointment: VetAppointment
    let open: () -> Void
    var body: some View {
        Button(action: open) {
            Surface(padding: 20) {
                HStack(alignment: .top, spacing: 18) {
                    Image(systemName: "calendar").font(.system(size: 24)).foregroundStyle(Palette.blue)
                    VStack(alignment: .leading, spacing: 7) {
                        Text("Nächster Tierarzttermin · \(appointment.title)").font(.system(size: 15, weight: .semibold))
                        Text(appointment.date, format: AppointmentFormatting.dateTime).font(.system(size: 13))
                        if !appointment.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(appointment.notes).font(.system(size: 12)).foregroundStyle(Palette.muted).lineLimit(2)
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(Palette.muted)
                }.contentShape(.rect)
            }
        }.buttonStyle(.plain)
    }
}

enum AppointmentFormatting {
    static let dateTime = Date.FormatStyle(date: .complete, time: .shortened,
        locale: Locale(identifier: "de_DE"), timeZone: TimeZone(identifier: "Europe/Berlin")!)

}

struct AppointmentEditorTarget: Identifiable {
    let id = UUID()
    var appointment: VetAppointment?
}

struct AppointmentList: View {
    let book: AppointmentBook
    let open: (UUID) -> Void
    @State private var editor: AppointmentEditorTarget?
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Termine").font(.system(size: 18, weight: .semibold))
                Spacer()
                Button("Termin anlegen", systemImage: "plus") { editor = AppointmentEditorTarget() }
                    .buttonStyle(.bordered)
            }
            ForEach(book.sorted) { appointment in
                Button { open(appointment.id) } label: {
                    Surface(padding: 18) {
                        HStack {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(appointment.title).font(.system(size: 15, weight: .medium))
                                Text(appointment.date, format: AppointmentFormatting.dateTime).font(.system(size: 12)).foregroundStyle(Palette.muted)
                            }
                            Spacer()
                            if appointment.cancelled { Text("Abgesagt").foregroundStyle(Palette.muted) }
                            Image(systemName: "chevron.right").foregroundStyle(Palette.muted)
                        }.contentShape(.rect)
                    }
                }.buttonStyle(.plain)
            }
        }
        .sheet(item: $editor) { target in AppointmentEditor(book: book, appointment: target.appointment) }
    }
}

struct AppointmentDetail: View {
    let book: AppointmentBook
    let id: UUID
    let back: () -> Void
    @State private var editor: AppointmentEditorTarget?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Button("Alle Tierarzttermine", systemImage: "chevron.left", action: back).buttonStyle(.link)
                if let appointment = book.appointments.first(where: { $0.id == id }) {
                    SectionHeading(title: appointment.title, eyebrow: "Rosie · Tierarzttermin")
                    Surface {
                        VStack(alignment: .leading, spacing: 22) {
                            Text(appointment.date, format: AppointmentFormatting.dateTime).font(.system(size: 20, weight: .medium))
                            if appointment.cancelled { Text("Dieser Termin ist abgesagt.").foregroundStyle(Palette.muted) }
                            Divider()
                            Text("Vorbereitung und Notizen").font(.system(size: 15, weight: .semibold))
                            Text(appointment.notes.isEmpty ? "Noch keine Notizen." : appointment.notes)
                                .font(.system(size: 14)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                            HStack {
                                Button("Termin bearbeiten") { editor = AppointmentEditorTarget(appointment: appointment) }
                                    .buttonStyle(.borderedProminent)
                                Button(appointment.cancelled ? "Termin wieder vormerken" : "Termin absagen") {
                                    book.setCancelled(!appointment.cancelled, id: id)
                                }.buttonStyle(.bordered)
                            }
                        }
                    }
                }
            }.padding(28).frame(maxWidth: 1000, alignment: .leading)
        }
        .sheet(item: $editor) { target in AppointmentEditor(book: book, appointment: target.appointment) }
    }
}

private struct AppointmentEditor: View {
    let book: AppointmentBook
    let appointment: VetAppointment?
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var date: Date
    @State private var notes: String
    init(book: AppointmentBook, appointment: VetAppointment?) {
        self.book = book
        self.appointment = appointment
        _title = State(initialValue: appointment?.title ?? "Tierarzttermin")
        _date = State(initialValue: appointment?.date ?? book.referenceDate.addingTimeInterval(7 * 86400))
        _notes = State(initialValue: appointment?.notes ?? "")
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text(appointment == nil ? "Termin anlegen" : "Termin bearbeiten").font(.title2.bold())
            TextField("Anlass", text: $title).textFieldStyle(.roundedBorder).accessibilityLabel("Anlass")
            DatePicker("Datum und Uhrzeit", selection: $date, displayedComponents: [.date, .hourAndMinute])
                .environment(\.locale, Locale(identifier: "de_DE"))
                .environment(\.timeZone, TimeZone(identifier: "Europe/Berlin")!)
            Text("Vorbereitung und Notizen").font(.headline)
            TextEditor(text: $notes).frame(height: 150).border(Palette.line).accessibilityLabel("Terminnotizen")
            HStack {
                Text("Beispieldaten · nur für diese App-Sitzung").font(.caption).foregroundStyle(Palette.muted)
                Spacer()
                Button("Abbrechen") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Speichern") {
                    if book.save(id: appointment?.id, title: title, date: date, notes: notes) != nil { dismiss() }
                }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(28).frame(width: 620)
    }
}
