import XCTest
@testable import AtlasPrivateLogic

final class PrivateContractTests: XCTestCase {
    func testSQLParamsAndTablePermissionsMatchClient() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let sql = try String(contentsOf: root.appendingPathComponent("server/notes-pilot/009-privat.sql"), encoding: .utf8)
        let date = try PrivateDay.date("2026-10-05")
        let tracker = PrivateTrackerRow(PrivateTracker(title: "Test"))
        let intake = PrivateIntakeRow(PrivateIntake(trackerID: PrivateTracker.psylliumID, day: "2026-10-05", takenAt: date))
        let weight = PrivateWeightRow(PrivateWeight(day: "2026-10-05", measuredAt: date, kg: 80))
        let target = PrivateWeightTargetRow(PrivateWeightTarget(kg: 75, validFrom: "2026-10-05"))
        func check<P: Encodable>(_ params: P, table: PrivateTable) throws {
            let data = try JSONEncoder().encode(params)
            let keys = Set(try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any]).keys)
            let start = try XCTUnwrap(sql.range(of: "CREATE FUNCTION public.\(table.rpc)(\n"))
            let end = try XCTUnwrap(sql.range(of: ") RETURNS jsonb", range: start.upperBound..<sql.endIndex))
            let signature = String(sql[start.upperBound..<end.lowerBound])
            let pattern = try NSRegularExpression(pattern: #"\bp_[a-z_]+\b"#)
            let names = pattern.matches(in: signature, range: NSRange(signature.startIndex..., in: signature)).map {
                String(signature[Range($0.range, in: signature)!])
            }
            XCTAssertEqual(Set(names), keys, table.rpc)
            XCTAssertEqual(names.count, keys.count, "Keine doppelten oder fehlenden Parameter")
            let name = table.rawValue
            for fragment in [
                "ALTER TABLE public.\(name) ENABLE ROW LEVEL SECURITY;",
                "REVOKE ALL ON public.\(name) FROM PUBLIC, anon, authenticated, atlas_chatgpt;",
                "GRANT SELECT ON public.\(name) TO authenticated;",
                "CREATE POLICY \(name)_read ON public.\(name) FOR SELECT TO authenticated\n  USING ((SELECT atlas_private.actor()) = 'app');",
                "ALTER TABLE public.\(name) REPLICA IDENTITY FULL;",
                "ALTER PUBLICATION supabase_realtime ADD TABLE public.\(name);"
            ] { XCTAssertTrue(sql.contains(fragment), fragment) }
        }
        try check(PrivateTrackerParams(row: tracker), table: .trackers)
        try check(PrivateIntakeParams(row: intake), table: .intakes)
        try check(PrivateWeightParams(row: weight), table: .weights)
        try check(PrivateWeightTargetParams(row: target), table: .targets)
        for grant in sql.components(separatedBy: ";").filter({ $0.contains("GRANT ") }) {
            XCTAssertFalse(grant.contains(" TO anon")); XCTAssertFalse(grant.contains("atlas_chatgpt"))
            XCTAssertTrue(grant.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("TO authenticated"))
        }
        XCTAssertFalse(sql.contains("REFERENCES"))
        XCTAssertEqual(sql.components(separatedBy: "SECURITY DEFINER SET search_path = ''").count - 1, 4)
    }
}
