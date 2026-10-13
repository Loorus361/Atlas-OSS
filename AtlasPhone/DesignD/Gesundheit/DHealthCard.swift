import SwiftUI

/// Bereichskarte Gesundheit in Heute (#82): nur Fälliges (Zahlungsfrist, Ergänzung nachreichen, Antragsfrist,
/// Bescheid lange offen, Beitragsrückerstattung nach Jahresende). Ohne Aufgaben nur der Kopf mit dem offenen Betrag.
struct DHealthCard: View {
    @Environment(HealthModel.self) private var health
    @Environment(DNavigation.self) private var nav

    var body: some View {
        let tasks = health.tasks
        if !health.invoices.isEmpty || health.loadError != nil {
            PaperAreaCard(area: .gesundheit, summary: summary(tasks), hasContent: !tasks.isEmpty || health.loadError != nil,
                          openArea: { nav.push(.health) }) {
                ForEach(tasks) { task in
                    PaperDivider()
                    DHealthTaskRow(task: task)
                }
                if let error = health.loadError {
                    PaperDivider()
                    Label("Gesundheitsdaten nicht vollständig lesbar: \(error)", systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote).foregroundStyle(Paper.overdue)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                }
            }
        }
    }

    private func summary(_ tasks: [HealthTask]) -> String? {
        if health.loadError != nil { return "unvollständig" }
        if !tasks.isEmpty { return "\(tasks.count) offen" }
        let outstanding = health.outstanding
        return outstanding == 0 ? nil : "\(HealthText.money(outstanding)) ausstehend"
    }
}

/// Eine Aufgabe als Zeile; das Bedienelement links erledigt bzw. öffnet den passenden Schritt.
struct DHealthTaskRow: View {
    let task: HealthTask
    @Environment(HealthModel.self) private var health
    @Environment(DNavigation.self) private var nav
    @State private var error: String?

    var body: some View {
        let invoice = task.invoiceID.flatMap(health.invoice)
        PaperRow(control: control(invoice), title: invoice?.practice ?? "Beitragsrückerstattung",
                 subtitle: HealthText.task(task), trailing: trailing(invoice),
                 status: task.overdue ? .overdue : .normal,
                 onOpen: { open(invoice) })
            .privateAlert($error)
    }

    private func control(_ invoice: HealthInvoice?) -> PaperRow.Control {
        switch task.kind {
        case .pay:
            .check(done: false, label: "Als bezahlt markieren") {
                guard let invoice else { return }
                do { try withAnimation { try health.setPaid(invoice.id, day: HealthDay.string(.now)) } }
                catch { self.error = error.localizedDescription }
            }
        case .supplement:
            .plus(.gesundheit, label: "Bei der Ergänzung einreichen") {
                nav.present(.healthSubmission(payer: .supplement, invoiceIDs: invoice.map { [$0.id] } ?? []))
            }
        case .deadline(let payer, _):
            .plus(.gesundheit, label: "Bei \(HealthText.payer(payer)) einreichen") {
                nav.present(.healthSubmission(payer: payer, invoiceIDs: invoice.map { [$0.id] } ?? []))
            }
        case .awaitingDecision(let payer, _):
            .plus(.gesundheit, label: "Bescheid erfassen") {
                nav.present(.healthDecision(payer: payer, invoiceIDs: invoice.map { [$0.id] } ?? [], editing: nil))
            }
        case .bonusReview:
            .plus(.gesundheit, label: "Beitragsrückerstattung prüfen") { nav.push(.healthBonus) }
        }
    }

    private func trailing(_ invoice: HealthInvoice?) -> String? {
        switch task.kind {
        case .supplement(let amount): HealthText.money(amount)
        default: invoice.map { HealthText.money($0.total) }
        }
    }

    private func open(_ invoice: HealthInvoice?) {
        if let invoice { nav.push(.healthInvoice(invoice.id)) } else { nav.push(.healthBonus) }
    }
}

/// Balken eines Kostenträgers: erstattet, eingereicht, nachzureichen, nicht eingereicht bzw. zurückgehalten und
/// abgelehnt (schraffiert) im Verhältnis der Beträge.
struct DHealthBar: View {
    let amounts: HealthAmounts
    var height: CGFloat = 10

    static let reimbursed = Paper.running
    static let pending = PaperArea.gesundheit.color
    static let due = Paper.dynamic(0xB7791F, dark: 0xE0A458)
    static let open = Paper.outline.opacity(0.45)

    var body: some View {
        let parts: [(Decimal, AnyShapeStyle)] = [
            (amounts.reimbursed, AnyShapeStyle(Self.reimbursed)),
            (amounts.pending, AnyShapeStyle(Self.pending)),
            (amounts.due, AnyShapeStyle(Self.due)),
            (amounts.notSubmitted + amounts.held, AnyShapeStyle(Self.open)),
            (amounts.shortfall, AnyShapeStyle(Paper.overdue.opacity(0.35))),
        ].filter { $0.0 > 0 }
        let total = parts.reduce(Decimal(0)) { $0 + $1.0 }
        GeometryReader { proxy in
            HStack(spacing: 2) {
                ForEach(Array(parts.enumerated()), id: \.offset) { index, part in
                    let share = total == 0 ? 0 : NSDecimalNumber(decimal: part.0 / total).doubleValue
                    Rectangle().fill(part.1)
                        .overlay { if index == parts.count - 1 && amounts.shortfall > 0 { DHatch() } }
                        .frame(width: max(2, (proxy.size.width - CGFloat(parts.count - 1) * 2) * share))
                }
            }
        }
        .frame(height: height)
        .background(Paper.track)
        .clipShape(.capsule)
        .accessibilityHidden(true)
    }
}

/// Schraffur für Abgelehntes.
private struct DHatch: View {
    var body: some View {
        Canvas { context, size in
            var path = Path()
            var x: CGFloat = -size.height
            while x < size.width {
                path.move(to: CGPoint(x: x, y: size.height)); path.addLine(to: CGPoint(x: x + size.height, y: 0))
                x += 5
            }
            context.stroke(path, with: .color(Paper.overdue), lineWidth: 1)
        }
    }
}

/// Legende und Beträge eines Kostenträgers unter dem Balken.
struct DHealthPayerSummary: View {
    let payer: HealthPayer
    let amounts: HealthAmounts

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(HealthText.payer(payer)).font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(HealthText.money(amounts.reimbursed)) erstattet").font(.subheadline).foregroundStyle(Paper.secondary)
            }
            DHealthBar(amounts: amounts)
            Text(Self.detail(amounts)).font(.footnote).foregroundStyle(Paper.secondary).monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }

    static func detail(_ a: HealthAmounts) -> String {
        var parts: [String] = []
        if a.pending != 0 { parts.append("eingereicht \(HealthText.money(a.pending))") }
        if a.due != 0 { parts.append("nachzureichen \(HealthText.money(a.due))") }
        if a.notSubmitted != 0 { parts.append("nicht eingereicht \(HealthText.money(a.notSubmitted))") }
        if a.held != 0 { parts.append("zurückgehalten \(HealthText.money(a.held))") }
        if a.shortfall != 0 { parts.append("abgelehnt \(HealthText.money(a.shortfall))") }
        return parts.isEmpty ? "Nichts offen" : parts.joined(separator: " · ")
    }
}
