import Testing
@testable import AtlasLogic

/// Feste Einheiten: gespeicherter Text eindeutig und rücklesbar, Plural nur in der Anzeige, alter Freitext unverändert.
struct MedicationUnitTests {
    @Test func storedTextRoundTripsAndFreeTextStaysUntouched() {
        for kind in MedicationUnit.Kind.allCases {
            for fill in MedicationUnit.Fill.allCases {
                let unit = MedicationUnit(kind: kind, fill: fill)
                #expect(MedicationUnit(text: unit.text) == unit)
            }
        }
        #expect(MedicationUnit(kind: .tablet, fill: .level).text == "Tablette")
        #expect(MedicationUnit(kind: .measuringSpoon, fill: .level).text == "gestrichener Messlöffel")
        #expect(MedicationUnit(text: "Löfflchen") == nil)
        #expect(MedicationUnit.display(amount: "2", unit: "Löfflchen") == "2 Löfflchen")
    }

    @Test func pluralFollowsAmount() {
        #expect(MedicationUnit.display(amount: "1/2", unit: "Tablette") == "1/2 Tablette")
        #expect(MedicationUnit.display(amount: "1", unit: "Tablette") == "1 Tablette")
        #expect(MedicationUnit.display(amount: "1 1/3", unit: "Tablette") == "1 1/3 Tabletten")
        #expect(MedicationUnit.display(amount: "1,5", unit: "Kapsel") == "1,5 Kapseln")
        #expect(MedicationUnit.display(amount: "3", unit: "gestrichener Messlöffel") == "3 gestrichene Messlöffel")
        #expect(MedicationUnit.display(amount: "½", unit: "gehäufter Teelöffel") == "½ gehäufter Teelöffel")
        #expect(MedicationUnit.display(amount: "etwas", unit: "Tablette") == "etwas Tablette")
    }
}
