import Combine
import SwiftUI

/// Oberfläche D (#79): keine Tab-Leiste, Start ist Heute, Leiste unten Gassi · Erfassen · Suche.
/// Gemeinsames Verhalten: Alerts der Modelle, Tageswechsel, Erinnerungs-Route, Startargumente und
/// `GassiPresentation` (Runde öffnen aus Verlauf und anderen vorhandenen Ansichten).
struct DRootView: View {
    @Environment(GassiModel.self) private var gassi
    @Environment(GassiPresentation.self) private var presentation
    @Environment(RosieReminders.self) private var reminders
    @State private var nav = DNavigation()

    var body: some View {
        @Bindable var nav = nav
        NavigationStack(path: $nav.path) {
            DTodayView()
                .dBottomBarClearance()
                .navigationDestination(for: DRoute.self) { $0.destination.dBottomBarClearance() }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { DBottomBar() }
        .sheet(item: $nav.sheet) { $0.content }
        .environment(nav)
        // Vorhandene Ansichten (z. B. Verlauf) öffnen Runden über GassiPresentation; D zeigt sie als eigenes Blatt.
        .onChange(of: presentation.walkID, initial: true) { _, id in
            guard let id else { return }
            nav.present(.walk(id))
            presentation.walkID = nil
        }
        // Angetippte Erinnerung (Rosie oder Routine) öffnet Heute mit den offenen Punkten.
        .onChange(of: reminders.center.openedRoute, initial: true) { _, route in
            guard let route else { return }
            if route == RosieReminders.route || route == PrivateReminders.route || route == HealthReminders.route {
                nav.path = NavigationPath()
                nav.sheet = nil
            }
            reminders.center.openedRoute = nil
        }
        .modifier(DAppBehavior())
        .task { applyLaunchArguments() }
    }

    /// Prüfansichten: -tab, -sheet feed|weigh, -gassi-sheet.
    private func applyLaunchArguments() {
        switch Self.launchArg("tab") {
        case "history": nav.push(.history)
        case "rosie": nav.push(.rosie)
        case "personal": nav.push(.notes(nil))
        case "search": nav.push(.search)
        default: break
        }
        switch Self.launchArg("sheet") {
        case "feed": nav.present(.feeding)
        case "weigh": nav.present(.weighRosie)
        default: break
        }
        if Self.launchArg("gassi-sheet") != nil, let id = gassi.running?.id ?? gassi.walks.first?.id {
            nav.present(.walk(id))
        }
    }

    private static func launchArg(_ name: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-\(name)"), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }
}

/// Meldungen der Modelle und Tageswechsel bei durchgehend geöffneter App.
struct DAppBehavior: ViewModifier {
    @Environment(RosieModel.self) private var rosie
    @Environment(CareModel.self) private var care
    @Environment(PrivateModel.self) private var personal
    @Environment(HealthModel.self) private var health
    @Environment(GassiModel.self) private var gassi
    private let midnightCheck = Timer.publish(every: 60, on: .main, in: .common).autoconnect()

    func body(content: Content) -> some View {
        content
            .onReceive(midnightCheck) { _ in
                if CareDay.string(.now) != care.today { care.refreshDay() }
                if PrivateDay.string(.now) != personal.today { personal.refreshDay() }
                health.refreshDay()
            }
            .alert("Nicht gespeichert", isPresented: Binding(get: { rosie.error != nil }, set: { if !$0 { rosie.error = nil } })) {
                Button("OK") { rosie.error = nil }
            } message: {
                Text(rosie.error ?? "")
            }
            .alert("Rosie", isPresented: Binding(get: { rosie.notice != nil }, set: { if !$0 { rosie.notice = nil } })) {
                Button("OK") { rosie.notice = nil }
            } message: {
                Text(rosie.notice ?? "")
            }
            .alert("Pflege & Gewicht", isPresented: Binding(get: { care.notice != nil }, set: { if !$0 { care.notice = nil } })) {
                Button("OK") { care.notice = nil }
            } message: {
                Text(care.notice ?? "")
            }
            .alert("Privat", isPresented: Binding(get: { personal.notice != nil }, set: { if !$0 { personal.notice = nil } })) {
                Button("OK") { personal.notice = nil }
            } message: {
                Text(personal.notice ?? "")
            }
            .alert("Gesundheit", isPresented: Binding(get: { health.notice != nil }, set: { if !$0 { health.notice = nil } })) {
                Button("OK") { health.notice = nil }
            } message: {
                Text(health.notice ?? "")
            }
            .alert("Gassi", isPresented: Binding(get: { gassi.error != nil }, set: { if !$0 { gassi.error = nil } })) {
                Button("OK") { gassi.error = nil }
            } message: {
                Text(gassi.error ?? "")
            }
    }
}
