import SwiftUI

// Presentation navigation for the prototype, independent of Rosie's example data.
enum WorkspaceArea: String, CaseIterable, Identifiable {
    case rosie = "Rosie", work = "Arbeit", personal = "Privat"
    var id: Self { self }
    var symbol: String {
        switch self {
        case .rosie: "dog.fill"
        case .work: "briefcase"
        case .personal: "person"
        }
    }
}

enum WorkspacePage: Hashable {
    case overview, category(DemoKind), history, appointment(UUID), medications, settings
    var title: String {
        switch self {
        case .medications: "Medikamente"
        case .settings: "Einstellungen"
        case .overview: "Übersicht"
        case .category(let kind): kind.rawValue
        case .history: "Verlauf"
        case .appointment: "Tierarzttermin"
        }
    }
    var symbol: String {
        switch self {
        case .medications: "pills"
        case .settings: "gearshape"
        case .overview: "square.grid.2x2"
        case .category(let kind): kind.symbol
        case .history: "clock"
        case .appointment: "calendar"
        }
    }
    static let rosiePages: [Self] = [.overview, .category(.food), .medications, .category(.walk), .category(.vet), .category(.insurance), .history]
}

struct WorkspaceLayout: View {
    let session: DemoSession
    let style: LayoutDirection
    let feedingWorkspace: FeedingWorkspace?
    @State private var expanded: Bool
    @State private var area = WorkspaceArea.rosie
    @State private var page = WorkspacePage.overview
    @State private var path: [UUID] = []

    init(session: DemoSession, style: LayoutDirection, feedingWorkspace: FeedingWorkspace? = nil) {
        self.session = session
        self.feedingWorkspace = feedingWorkspace
        self.style = style
        _expanded = State(initialValue: style == .compass)
    }

    var body: some View {
        HStack(spacing: 0) {
            WorkspaceSidebar(expanded: $expanded, area: area, page: page, selectPage: navigate, selectArea: selectArea)
            Divider()
            NavigationStack(path: $path) {
                VStack(spacing: 0) {
                    HStack(spacing: 9) {
                        Text("Atlas").fontWeight(.semibold)
                        Image(systemName: "chevron.right").font(.system(size: 9))
                        Text(area.rawValue)
                        Spacer()
                        Text(feedingWorkspace == nil ? "Beispieldaten" : ProcessInfo.processInfo.environment["ATLAS_TEST_STORE"] != nil ? "Prüfkopie · Änderungen nur im Teststand" : "Lokal gespeichert").foregroundStyle(Palette.muted)
                    }
                    .font(.system(size: 12)).padding(.horizontal, 28).padding(.vertical, 15)
                    .background(.white)
                    Divider()
                    if page == .settings, let workspace = feedingWorkspace {
                        FeedingWorkspaceContent(workspace: workspace, page: .settings, navigate: navigate)
                    } else if area != .rosie {
                        ContentUnavailableView {
                            Label(area.rawValue, systemImage: area.symbol)
                        } description: {
                            Text("Leerer Beispielbereich. Inhalte und Funktionen sind noch nicht festgelegt.")
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if let workspace = feedingWorkspace {
                        FeedingWorkspaceContent(workspace: workspace, page: page, navigate: navigate)
                    } else {
                        switch page {
                        case .medications, .settings:
                            ContentUnavailableView("In der Atlas-App verfügbar", systemImage: page.symbol)
                        case .overview:
                            if style == .focus {
                                FocusLayout(session: session, navigate: navigate)
                            } else {
                                CompassLayout(session: session, navigate: navigate, openEvent: openEvent)
                            }
                        case .category(let kind):
                            RosieCategoryPage(kind: kind, session: session, openEvent: openEvent, navigate: navigate)
                        case .appointment(let id):
                            AppointmentDetail(book: session.appointments, id: id) { navigate(.category(.vet)) }
                        case .history:
                            ScrollView {
                                VStack(alignment: .leading, spacing: 24) {
                                    SectionHeading(title: "Verlauf", eyebrow: "Rosie · Dienstag, 22. September")
                                    WorkspaceEventList(events: session.events, openEvent: openEvent)
                                }.padding(28)
                            }
                        }
                    }
                }
                .background(Palette.canvas)
                .navigationDestination(for: UUID.self) { id in
                    if let event = session.events.first(where: { $0.id == id }) {
                        WorkspaceEventDetail(event: event)
                    } else {
                        ContentUnavailableView("Eintrag nicht mehr vorhanden", systemImage: "doc")
                    }
                }
            }
        }
        .tint(Palette.blue)
    }

    private func navigate(_ destination: WorkspacePage) {
        path = []
        page = destination
        if [.overview, .category(.food), .medications].contains(destination), let workspace = feedingWorkspace, !workspace.isToday { workspace.select(workspace.today) }
    }

    private func openEvent(_ event: DemoEvent) { path.append(event.id) }

    private func selectArea(_ destination: WorkspaceArea) {
        area = destination
        navigate(.overview)
        session.notice = nil
    }
}

private struct WorkspaceSidebar: View {
    @Binding var expanded: Bool
    let area: WorkspaceArea
    let page: WorkspacePage
    let selectPage: (WorkspacePage) -> Void
    let selectArea: (WorkspaceArea) -> Void
    private var selectedPage: WorkspacePage {
        if case .appointment = page { return .category(.vet) }
        return page
    }

    var body: some View {
        VStack(alignment: expanded ? .leading : .center, spacing: 20) {
            AtlasBrand(compact: !expanded).padding(.top, 8)
            Button {
                expanded.toggle()
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "sidebar.left").frame(width: 22)
                    if expanded { Text("Einklappen").font(.system(size: 12)); Spacer() }
                }.frame(height: 34).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(expanded ? "Seitenleiste einklappen" : "Seitenleiste ausklappen")
            .help(expanded ? "Seitenleiste einklappen" : "Seitenleiste ausklappen")
            .keyboardShortcut("s", modifiers: [.command, .control])
            Divider()
            VStack(spacing: 7) {
                ForEach(area == .rosie ? WorkspacePage.rosiePages : [.overview], id: \.self) { destination in
                    Button { selectPage(destination) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: destination.symbol).font(.system(size: 17)).frame(width: 22)
                            if expanded { Text(destination.title).font(.system(size: 12, weight: .medium)); Spacer() }
                        }
                        .frame(maxWidth: .infinity).frame(height: 42)
                        .padding(.horizontal, expanded ? 10 : 0)
                        .foregroundStyle(selectedPage == destination ? Palette.blue : Palette.muted)
                        .background(selectedPage == destination ? Palette.blue.opacity(0.10) : .clear, in: .rect(cornerRadius: 9))
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain).help(destination.title).accessibilityLabel(destination.title)
                    .accessibilityAddTraits(selectedPage == destination ? .isSelected : [])
                }
            }
            Spacer()
            Button { selectPage(.settings) } label: {
                HStack(spacing: 12) {
                    Image(systemName: "gearshape").font(.system(size: 17)).frame(width: 22)
                    if expanded { Text("Einstellungen").font(.system(size: 12, weight: .medium)); Spacer() }
                }
                .frame(maxWidth: .infinity).frame(height: 38)
                .foregroundStyle(page == .settings ? Palette.blue : Palette.muted)
                .contentShape(.rect)
            }
            .buttonStyle(.plain).help("Einstellungen · ⌘,").accessibilityLabel("Einstellungen")
            .keyboardShortcut(",", modifiers: .command)
            Divider()
            Menu {
                ForEach(WorkspaceArea.allCases) { item in
                    Button { selectArea(item) } label: {
                        Label(item.rawValue, systemImage: area == item ? "checkmark" : item.symbol)
                    }
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: area.symbol).font(.system(size: 19)).frame(width: 34, height: 36)
                        .background(Palette.blue.opacity(0.08), in: .circle)
                    if expanded {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(area.rawValue).font(.system(size: 12, weight: .semibold))
                            Text("Bereich wechseln").font(.system(size: 10)).foregroundStyle(Palette.muted)
                        }
                        Spacer()
                    }
                }
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden)
            .accessibilityLabel("Bereich wechseln, aktuell \(area.rawValue)")
            .help("Bereich wechseln")
        }
        .padding(16).frame(width: expanded ? 216 : 76)
        .background(Color(red: 0.95, green: 0.96, blue: 0.975))
    }
}
