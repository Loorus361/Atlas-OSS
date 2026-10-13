import XCTest
@testable import AtlasHealthLogic

/// Ausgedachte Belege im Aufbau echter Arztrechnungen (keine echten Daten).
final class HealthInvoiceParserTests: XCTestCase {
    func testDoctorInvoiceWithGOAPositions() {
        let lines = """
        Dr. med. Erika Beispiel
        Fachärztin für Allgemeinmedizin
        Musterstraße 1 · 10115 Berlin
        Rechnungsdatum: 05.10.2026
        Rechnungs-Nr.: 2026-1042
        Datum      GOÄ   Leistung                                   Faktor   Betrag €
        28.09.2026  1    Beratung, auch telefonisch                 2,3      10,72
        28.09.2026  5    Symptombezogene Untersuchung               2,3      10,72
        28.09.2026  3511 Untersuchung eines Materials               1,15      5,36
        Rechnungsbetrag                                                      26,80
        Bitte überweisen Sie den Betrag innerhalb von 30 Tagen.
        IBAN DE00 0000 0000 0000 0000 00
        """.components(separatedBy: "\n")
        let draft = HealthInvoiceParser.parse(lines: lines)
        XCTAssertEqual(draft.practice, "Dr. med. Erika Beispiel")
        XCTAssertEqual(draft.invoiceDay, "2026-10-05")
        XCTAssertEqual(draft.number, "2026-1042")
        XCTAssertEqual(draft.dueDay, "2026-11-04")
        XCTAssertEqual(draft.treatmentDay, "2026-09-28")
        XCTAssertEqual(draft.total, Decimal(string: "26.80"))
        XCTAssertEqual(draft.positions.map(\.code), ["1", "5", "3511"])
        XCTAssertEqual(draft.positions.map(\.factor), [Decimal(string: "2.3"), Decimal(string: "2.3"), Decimal(string: "1.15")])
        XCTAssertEqual(draft.positions.reduce(Decimal(0)) { $0 + $1.amount }, draft.total)
        XCTAssertEqual(draft.positions[0].text, "Beratung, auch telefonisch")
        XCTAssertNil(draft.positions[0].day)
    }

    func testPharmacyWithoutCodesAndThousands() {
        let lines = ["Apotheke am Platz", "Datum 01.10.26", "Influenza-Impfstoff 1 Stk.   1.024,50", "Summe   1.024,50"]
        let draft = HealthInvoiceParser.parse(lines: lines)
        XCTAssertEqual(draft.practice, "Apotheke am Platz")
        XCTAssertEqual(draft.invoiceDay, "2026-10-01")
        XCTAssertEqual(draft.positions.count, 1)
        XCTAssertNil(draft.positions[0].code)
        XCTAssertEqual(draft.positions[0].amount, Decimal(string: "1024.50"))
        XCTAssertEqual(draft.total, Decimal(string: "1024.50"))
    }
}
