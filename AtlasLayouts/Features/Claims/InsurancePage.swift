import SwiftUI

struct OpenCasesCard: View {
    let records: [InsuranceCase]
    let open: () -> Void
    var body: some View {
        Surface {
            VStack(alignment: .leading, spacing: 12) {
                Label("Versicherung", systemImage: "doc.text").font(.system(size: 14, weight: .semibold))
                Text(records.count == 1 ? "1 offener Vorgang" : "\(records.count) offene Vorgänge")
                    .font(.system(size: 23, weight: .medium))
                if let first = records.first {
                    Text("\(first.title) · \(first.status)").font(.system(size: 12)).foregroundStyle(Palette.muted).lineLimit(2)
                }
                Button("Vorgänge öffnen", action: open).buttonStyle(.link).font(.system(size: 11))
            }
        }
    }
}

struct InsurancePage: View {
    let cases: InsuranceCases
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            ForEach(cases.records) { record in
                Surface {
                    VStack(alignment: .leading, spacing: 18) {
                        HStack {
                            Text(record.title).font(.system(size: 19, weight: .semibold))
                            Spacer()
                            Text(record.status).font(.system(size: 12)).foregroundStyle(Palette.muted)
                        }
                        Divider()
                        ClaimValue(label: "Rechnungsbetrag", amount: record.invoiceAmount, unknown: "Noch nicht erfasst")
                        ClaimValue(label: "Eingereicht", amount: record.submittedAmount, unknown: "Noch nicht eingereicht")
                        ClaimValue(label: "Bewilligt", amount: record.approvedAmount, unknown: "Noch keine Entscheidung")
                        ClaimValue(label: "Zahlung eingegangen", amount: record.receivedAmount, unknown: "")
                        Divider()
                        Text("Abschließen blendet den Vorgang auf der Startseite aus. Beträge und Zahlungsstand bleiben unverändert.")
                            .font(.system(size: 11)).foregroundStyle(Palette.muted)
                        Button(record.isClosed ? "Vorgang wieder öffnen" : "Vorgang abschließen") {
                            cases.setClosed(!record.isClosed, id: record.id)
                        }.buttonStyle(.bordered)
                    }
                }
            }
        }
    }
}

private struct ClaimValue: View {
    let label: String
    let amount: Double?
    let unknown: String
    var body: some View {
        HStack {
            Text(label).foregroundStyle(Palette.muted)
            Spacer()
            if let amount { Text(amount, format: .currency(code: "EUR").locale(Locale(identifier: "de_DE"))) }
            else { Text(unknown) }
        }.font(.system(size: 13))
    }
}
