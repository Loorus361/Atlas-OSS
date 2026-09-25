import SwiftUI
import MapKit

// iPhone-Designprototyp: abgenommene Gestaltungsgrundlage, noch keine Architektur.
// Alle Werte erfunden, keine Speicherung, keine Verbindung zu Atlas-Daten.
// Startargumente für Prüfansichten: -tab today|history|rosie|personal|search, -walk 1, -sheet feed|walk, -checked 1, -walkstyle a|b

@main
struct AtlasPhoneApp: App {
    var body: some Scene { WindowGroup { RootView() } }
}

enum Tab: String { case today, history, rosie, personal, search }

private func launchArg(_ name: String) -> String? {
    let a = ProcessInfo.processInfo.arguments
    guard let i = a.firstIndex(of: "-\(name)"), i + 1 < a.count else { return nil }
    return a[i + 1]
}

@Observable final class Demo {
    var walkRunning = launchArg("walk") == "1"
    var walkStart = Date().addingTimeInterval(-17 * 60 - 24)
    var meds: [Med] = [
        Med(slot: "Morgens", name: "Prednisolon 5 mg", detail: "½ Tablette", givenAt: "08:12"),
        Med(slot: "Abends", name: "Prednisolon 5 mg", detail: "½ Tablette", givenAt: nil),
    ]
    var walks: [Walk] = [
        Walk(start: "07:05", end: "07:39", minutes: 34, km: 2.1),
        Walk(start: "12:40", end: "12:58", minutes: 18, km: 1.0),
    ]
    /// Während dieses Besuchs abgehakt: bleiben sichtbar und lassen sich zurücknehmen.
    var checkedHere: Set<UUID> = []
    var walkSheet: WalkSheet? = launchArg("sheet") == "walk" ? .running : nil
    var feedings: [Feeding] = [
        Feeding(meal: "Frühstück", time: "07:45", detail: "120 g Nassfutter · 55 g Trockenfutter", kcal: 318),
    ]
    init() {
        if launchArg("checked") == "1" { meds[1].givenAt = "18:40"; checkedHere.insert(meds[1].id) }
    }
    var notes: [Note] = [
        Note(kind: .link, title: "Hundeschule Tempelhof – Kursplan", detail: "hundeschule-beispiel.de", time: "Heute, 16:02"),
        Note(kind: .text, title: "Tierarzt fragen: Kotwasser seit Futterwechsel?", detail: nil, time: "Heute, 11:20"),
        Note(kind: .link, title: "Ikea Kallax Einsätze", detail: "ikea.com", time: "Gestern"),
        Note(kind: .text, title: "Geschenkidee Mama: Kochkurs", detail: nil, time: "Montag"),
    ]
}

struct Med: Identifiable { let id = UUID(); let slot, name, detail: String; var givenAt: String? }
struct Walk: Identifiable { let id = UUID(); let start, end: String; let minutes: Int; let km: Double }
enum WalkSheet: Identifiable {
    case running, past(Walk)
    var id: String { switch self { case .running: "running"; case .past(let w): w.id.uuidString } }
}
struct Feeding: Identifiable { let id = UUID(); let meal, time, detail: String; let kcal: Int }
struct Note: Identifiable {
    enum Kind { case text, link }
    let id = UUID(); let kind: Kind; let title: String; let detail: String?; let time: String
}

struct RootView: View {
    @State private var demo = Demo()
    @State private var tab = Tab(rawValue: launchArg("tab") ?? "") ?? .today
    @State private var feeding = launchArg("sheet") == "feed"

    var body: some View {
        TabView(selection: $tab) {
            SwiftUI.Tab("Heute", systemImage: "sun.max", value: Tab.today) {
                NavigationStack { TodayView(feeding: $feeding) }
            }
            SwiftUI.Tab("Verlauf", systemImage: "clock", value: Tab.history) {
                NavigationStack { HistoryView() }
            }
            SwiftUI.Tab("Rosie", systemImage: "dog", value: Tab.rosie) {
                NavigationStack { RosieView(feeding: $feeding) }
            }
            SwiftUI.Tab("Privat", systemImage: "person", value: Tab.personal) {
                NavigationStack { PersonalView() }
            }
            SwiftUI.Tab(value: Tab.search, role: .search) {
                NavigationStack { SearchView() }
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory(isEnabled: demo.walkRunning) { RunningWalkBar() }
        .sheet(isPresented: $feeding) { FeedingSheet() }
        .sheet(item: $demo.walkSheet) { WalkDetailView(sheet: $0).environment(demo) }
        .environment(demo)
    }
}

// MARK: Gassi

struct RunningWalkBar: View {
    @Environment(Demo.self) private var demo
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "figure.walk").foregroundStyle(.green)
            VStack(alignment: .leading, spacing: 0) {
                Text("Gassi läuft").font(.subheadline.weight(.semibold))
                Text("seit 18:12 · 1,1 km").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(demo.walkStart, style: .timer).font(.body.weight(.semibold)).monospacedDigit()
                .padding(.trailing, 36)
        }
        .contentShape(.rect)
        .onTapGesture { demo.walkSheet = .running }
        .overlay(alignment: .trailing) { stop }
        .padding(.horizontal, 16)
    }
    private var stop: some View {
        HStack {
            Button { withAnimation { demo.walkRunning = false } } label: {
                Image(systemName: "stop.fill")
            }
            .accessibilityLabel("Gassi beenden")
        }
    }
}

struct WalkSection: View {
    @Environment(Demo.self) private var demo
    var body: some View {
        Section {
            if !demo.walkRunning {
                Button { withAnimation { demo.walkRunning = true } } label: {
                    Label("Gassi starten", systemImage: "play.fill").frame(maxWidth: .infinity).padding(.vertical, 2)
                }
                .buttonStyle(.bordered)
            }
            ForEach(demo.walks.reversed()) { walk in
                Button { demo.walkSheet = .past(walk) } label: { WalkRow(walk: walk) }
                    .buttonStyle(.plain)
            }
        } header: {
            Label("Gassi", systemImage: "figure.walk")
        } footer: {
            Text("Heute \(demo.walks.count) Runden · \(demo.walks.map(\.minutes).reduce(0, +)) min · letzte vor 5 Std. 32 min")
        }
    }
}

let walkStyle = launchArg("walkstyle") ?? "b"

struct WalkRow: View {
    let walk: Walk
    var body: some View {
        HStack(spacing: 10) {
            Text(walk.start).monospacedDigit()
            if walkStyle == "b" {
                // Variante B: dünne Zeitlinie, Dauer darüber
                VStack(spacing: 3) {
                    Text("\(walk.minutes) min").font(.caption.weight(.medium)).monospacedDigit().foregroundStyle(.secondary)
                    HStack(spacing: 0) {
                        Circle().fill(.green).frame(width: 6, height: 6)
                        Capsule().fill(LinearGradient(colors: [.green, .green.opacity(0.25)], startPoint: .leading, endPoint: .trailing)).frame(height: 2)
                        Circle().fill(.green.opacity(0.35)).frame(width: 6, height: 6)
                    }
                }
                .frame(maxWidth: .infinity).padding(.bottom, 12)
            } else {
                // Variante A: neutraler Balken ohne Farbe
                Text("\(walk.minutes) min")
                    .font(.subheadline.weight(.medium)).monospacedDigit()
                    .frame(maxWidth: .infinity).padding(.vertical, 4)
                    .background(.fill.tertiary, in: .capsule)
            }
            Text(walk.end).monospacedDigit()
            Text(walk.km.formatted(.number.precision(.fractionLength(1))) + " km")
                .foregroundStyle(.secondary).monospacedDigit().frame(width: 62, alignment: .trailing)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Runde von \(walk.start) bis \(walk.end), \(walk.minutes) Minuten, \(walk.km.formatted()) Kilometer")
    }
}

struct WalkDetailView: View {
    @Environment(Demo.self) private var demo
    @Environment(\.dismiss) private var dismiss
    let sheet: WalkSheet
    private let route: [CLLocationCoordinate2D] = [
        (52.4755, 13.4000), (52.4768, 13.4032), (52.4771, 13.4078), (52.4760, 13.4115),
        (52.4738, 13.4121), (52.4722, 13.4096), (52.4719, 13.4052), (52.4731, 13.4018), (52.4745, 13.4003),
    ].map { CLLocationCoordinate2D(latitude: $0.0, longitude: $0.1) }
    private var running: Bool { if case .running = sheet { demo.walkRunning } else { false } }
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Map(initialPosition: .region(MKCoordinateRegion(center: .init(latitude: 52.4745, longitude: 13.4060),
                                                                  span: .init(latitudeDelta: 0.009, longitudeDelta: 0.012)))) {
                    MapPolyline(coordinates: route).stroke(.green, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                    if let last = route.last { Annotation("", coordinate: last) { Image(systemName: "dog.fill").padding(6).background(.green, in: .circle).foregroundStyle(.white) } }
                }
                .frame(maxHeight: .infinity)
                List {
                    Section {
                        HStack(spacing: 0) {
                            stat("Dauer") {
                                if running { Text(demo.walkStart, style: .timer) } else { Text(past.map { "\($0.minutes) min" } ?? "") }
                            }
                            stat("Strecke") { Text(running ? "1,1 km" : (past.map { $0.km.formatted(.number.precision(.fractionLength(1))) + " km" } ?? "")) }
                            stat("Tempo") { Text("15:40 /km") }
                        }
                        LabeledContent("Start", value: running ? "18:12" : past?.start ?? "")
                        LabeledContent("Ende", value: running ? "läuft" : past?.end ?? "")
                    }
                    if running {
                        Button { withAnimation { demo.walkRunning = false }; dismiss() } label: {
                            Label("Runde beenden", systemImage: "stop.fill").foregroundStyle(.white).frame(maxWidth: .infinity).padding(.vertical, 4)
                        }
                        .buttonStyle(.glassProminent).tint(.red)
                        .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                    }
                }
                .frame(height: running ? 330 : 260)
                .scrollDisabled(true)
            }
            .navigationTitle(running ? "Gassi läuft" : "Runde \(past?.start ?? "")")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "chevron.down") { dismiss() } } }
        }
    }
    private var past: Walk? { if case .past(let w) = sheet { w } else { nil } }
    private func stat<V: View>(_ title: String, @ViewBuilder value: () -> V) -> some View {
        VStack(spacing: 2) {
            value().font(.title3.weight(.semibold)).monospacedDigit()
            Text(title).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity)
    }
}

// MARK: Heute

struct TodayView: View {
    @Environment(Demo.self) private var demo
    @Binding var feeding: Bool
    var body: some View {
        List {
            Section {
                Button { feeding = true } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "fork.knife").font(.title3).foregroundStyle(.tint)
                            .frame(width: 44, height: 44).background(.tint.opacity(0.12), in: .circle)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Abendessen eintragen").font(.headline).foregroundStyle(.primary)
                            Text("vor 10 Std. 45 min").font(.subheadline).foregroundStyle(.secondary)
                            Text("145 g nass · 32 g trocken").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                MedList(onlyOpen: true)
            } header: {
                Text("Jetzt")
            }
            WalkSection()
            Section("Erledigt") {
                ForEach(demo.feedings) { f in
                    DoneRow(time: f.time, title: f.meal, detail: "\(f.kcal) kcal", symbol: "fork.knife", tint: .blue)
                }
                ForEach(demo.meds.filter { $0.givenAt != nil && !demo.checkedHere.contains($0.id) }) { m in
                    DoneRow(time: m.givenAt!, title: m.name, detail: m.slot, symbol: "pills", tint: .purple)
                }
            }
        }
        .navigationTitle("Heute")
        .navigationSubtitle("Donnerstag, 25. September")
        .onDisappear { demo.checkedHere.removeAll() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { QuickNoteButton() }
        }
    }
}

struct QuickNoteButton: View {
    @State private var open = false
    var body: some View {
        Button("Notiz", systemImage: "square.and.pencil") { open = true }
            .sheet(isPresented: $open) { QuickNoteSheet() }
    }
}

struct DoneRow: View {
    let time, title, detail, symbol: String
    let tint: Color
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).foregroundStyle(tint).frame(width: 22)
            Text(title)
            Spacer()
            Text("\(time) · \(detail)").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
        }
    }
}

struct MedList: View {
    @Environment(Demo.self) private var demo
    var onlyOpen = false
    var body: some View {
        @Bindable var demo = demo
        ForEach($demo.meds) { $med in
            if !onlyOpen || med.givenAt == nil || demo.checkedHere.contains(med.id) {
                HStack(spacing: 12) {
                    Button {
                        withAnimation {
                            if med.givenAt == nil { med.givenAt = "18:40"; demo.checkedHere.insert(med.id) }
                            else { med.givenAt = nil; demo.checkedHere.remove(med.id) }
                        }
                    } label: {
                        Image(systemName: med.givenAt == nil ? "circle" : "checkmark.circle.fill")
                            .font(.title2).foregroundStyle(med.givenAt == nil ? Color.secondary : Color.purple)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(med.givenAt == nil ? "\(med.name) als gegeben abhaken" : "\(med.name) gegeben")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(med.name)
                        Text("\(med.slot) · \(med.detail)").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let t = med.givenAt {
                        Text(t).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
            }
        }
    }
}

// MARK: Fütterungsblatt

struct FeedingSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var meal = "Abendessen"
    @State private var time = Calendar.current.date(bySettingHour: 18, minute: 30, second: 0, of: .now)!
    @State private var wet = 145
    @State private var dry = 32
    @State private var wetLocked = false
    private var kcal: Int { Int((Double(wet) * 0.98 + Double(dry) * 3.62).rounded()) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Mahlzeit", selection: $meal) {
                        Text("Mittagessen").tag("Mittagessen")
                        Text("Abendessen").tag("Abendessen")
                    }
                    DatePicker("Uhrzeit", selection: $time, displayedComponents: .hourAndMinute)
                }
                Section {
                    amount("Nassfutter", grams: $wet, locked: wetLocked) { wetLocked = true; dry = max(0, 32 - ($0 - 145) / 4) }
                    amount("Trockenfutter", grams: $dry, locked: false) { _ in }
                } header: {
                    Text("Menge")
                }
                Section {
                    LabeledContent("Diese Mahlzeit", value: "\(kcal) kcal")
                    LabeledContent("Danach heute", value: "\(318 + kcal) / 780 kcal")
                }
                .monospacedDigit()
            }
            .navigationTitle("Fütterung eintragen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", systemImage: "xmark") { dismiss() } }

            }
        }
        .safeAreaInset(edge: .bottom) {
            Button { dismiss() } label: {
                Text("Eintragen").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8)
            }
            .buttonStyle(.glassProminent)
            .padding(.horizontal, 20).padding(.bottom, 8)
        }
        .presentationDetents([.large])
    }

    private func amount(_ name: String, grams: Binding<Int>, locked: Bool, changed: @escaping (Int) -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                if locked { Label("Fixiert", systemImage: "lock.fill").font(.caption).foregroundStyle(.tint) }
            }
            Spacer()
            Stepper(value: Binding(get: { grams.wrappedValue }, set: { grams.wrappedValue = $0; changed($0) }), in: 0...2000, step: 5) {
                Text("\(grams.wrappedValue) g").font(.body.weight(.semibold)).monospacedDigit()
            }
            .fixedSize()
        }
    }
}

// MARK: Verlauf (alle Bereiche)

struct HistoryView: View {
    var body: some View {
        List {
            Section("Heute") {
                row("18:12", "Gassi", "läuft", "figure.walk", .green)
                row("16:02", "Link gespeichert", "Hundeschule Tempelhof", "link", .orange)
                row("12:40", "Gassi", "18 min · 1,0 km", "figure.walk", .green)
                row("11:20", "Notiz", "Tierarzt fragen …", "note.text", .orange)
                row("08:12", "Prednisolon 5 mg", "½ Tablette", "pills", .purple)
                row("07:45", "Frühstück", "318 kcal", "fork.knife", .blue)
                row("07:05", "Gassi", "34 min · 2,1 km", "figure.walk", .green)
            }
            Section("Gestern") {
                row("21:30", "Gassi", "22 min · 1,4 km", "figure.walk", .green)
                row("18:35", "Abendessen", "262 kcal", "fork.knife", .blue)
            }
        }
        .navigationTitle("Verlauf")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Alle Bereiche", systemImage: "checkmark") {}
                    Button("Rosie") {}
                    Button("Privat") {}
                } label: { Label("Filter", systemImage: "line.3.horizontal.decrease") }
            }
            ToolbarItem(placement: .topBarTrailing) { Button("Kalender", systemImage: "calendar") {} }
        }
    }
    private func row(_ time: String, _ title: String, _ detail: String, _ symbol: String, _ tint: Color) -> some View {
        HStack(spacing: 12) {
            Text(time).font(.subheadline).monospacedDigit().foregroundStyle(.secondary).frame(width: 44, alignment: .leading)
            Image(systemName: symbol).foregroundStyle(tint).frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}

// MARK: Rosie

struct RosieView: View {
    @Environment(Demo.self) private var demo
    @Binding var feeding: Bool
    var body: some View {
        List {
            WalkSection()
            Section {
                ForEach(demo.feedings) { f in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack { Text(f.meal); Spacer(); Text("\(f.time) · \(f.kcal) kcal").foregroundStyle(.secondary).monospacedDigit() }
                        Text(f.detail).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Button("Fütterung eintragen", systemImage: "plus") { feeding = true }
            } header: {
                Label("Fütterung", systemImage: "fork.knife")
            } footer: {
                Text("318 / 780 kcal · 2/3 offen")
            }
            Section { MedList() } header: { Label("Medikamente", systemImage: "pills") }
            Section {
                NavigationLink { Text("Tierarzt") } label: { Label("Tierarzt", systemImage: "cross.case") }
                NavigationLink { Text("Versicherung") } label: { Label("Versicherung", systemImage: "doc.text") }
            }
        }
        .navigationTitle("Rosie")
    }
}

// MARK: Privat

struct PersonalView: View {
    @Environment(Demo.self) private var demo
    @State private var draft = ""
    var body: some View {
        List {
            Section("Zuletzt") {
                ForEach(demo.notes) { note in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: note.kind == .link ? "link" : "note.text")
                            .foregroundStyle(.orange).frame(width: 22).padding(.top, 2)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(note.title).lineLimit(2)
                            Text([note.detail, note.time].compactMap { $0 }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Privat")
        .safeAreaBar(edge: .bottom) {
            HStack(spacing: 10) {
                TextField("Notiz oder Link", text: $draft, axis: .vertical)
                    .padding(.horizontal, 16).padding(.vertical, 11)
                    .glassEffect(.regular.interactive(), in: .capsule)
                Button { } label: { Image(systemName: "arrow.up").font(.body.weight(.semibold)).frame(width: 30, height: 30) }
                    .buttonStyle(.glassProminent).buttonBorderShape(.circle)
                    .disabled(draft.isEmpty)
            }
            .padding(.horizontal, 16).padding(.bottom, 8)
        }
    }
}

struct QuickNoteSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    var body: some View {
        NavigationStack {
            TextField("Notiz oder Link", text: $text, axis: .vertical).padding()
                .frame(maxHeight: .infinity, alignment: .top)
                .navigationTitle("Notiz").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", systemImage: "xmark") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Sichern", systemImage: "checkmark") { dismiss() } }
                }
        }.presentationDetents([.medium])
    }
}

// MARK: Suche

struct SearchView: View {
    @State private var query = ""
    var body: some View {
        List {
            Section("Vorschläge") {
                Label("Letzter Tierarzttermin", systemImage: "cross.case")
                Label("Links dieser Woche", systemImage: "link")
                Label("Gassi letzte 7 Tage", systemImage: "figure.walk")
            }
        }
        .navigationTitle("Suche")
        .searchable(text: $query, prompt: "Alle Bereiche durchsuchen")
    }
}
