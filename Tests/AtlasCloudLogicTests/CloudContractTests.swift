import Foundation
import Testing
@testable import AtlasCloudLogic

/// Jede nachgebildete Schreibfunktion muss genau die Parameter (samt Typ) der letzten Serverfassung kennen;
/// sonst würde eine Bereichsänderung still an der Nachbildung vorbeigehen.
struct CloudContractTests {
    static let sqlTypes: [String: CloudColumnType] = [
        "uuid": .uuid, "text": .text, "boolean": .boolean, "integer": .integer, "numeric": .numeric,
        "timestamptz": .timestamp, "date": .date, "jsonb": .json, "text[]": .textArray, "integer[]": .intArray,
    ]

    /// Letzte Definition je Funktion aus den Migrationen (ohne Rückwege).
    static func signatures() throws -> [String: [String: CloudColumnType]] {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let dir = root.appending(path: "server/notes-pilot")
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path)
            .filter { $0.hasSuffix(".sql") && $0.first?.isNumber == true && !$0.contains("rollback") }.sorted()
        var result: [String: [String: CloudColumnType]] = [:]
        let function = try Regex(#"CREATE (?:OR REPLACE )?FUNCTION public\.(\w+)\(([\s\S]*?)\)\s*RETURNS"#)
        let param = try Regex(#"(p_\w+)\s+([\w\[\]]+)"#)
        for file in files {
            let sql = try String(contentsOf: dir.appending(path: file), encoding: .utf8)
            for match in sql.matches(of: function) {
                let name = String(match.output[1].substring!)
                var params: [String: CloudColumnType] = [:]
                for p in String(match.output[2].substring!).matches(of: param) {
                    params[String(p.output[1].substring!)] = sqlTypes[String(p.output[2].substring!)]
                }
                result[name] = params
            }
        }
        return result
    }

    @Test func everyPushMatchesItsServerSignature() throws {
        let signatures = try Self.signatures()
        for push in CloudRules.all {
            let signature = try #require(signatures[push.rpc], "\(push.rpc) fehlt in den Migrationen")
            #expect(Set(push.params.keys) == Set(signature.keys), "\(push.rpc): Parameter")
            for (key, type) in signature { #expect(push.params[key] == type, "\(push.rpc).\(key): Typ") }
        }
    }

    @Test func everyServerPushIsReplicated() throws {
        let replicated = Set(CloudRules.all.map(\.rpc))
        // Frühere Fassungen, die die aktuelle App nicht mehr aufruft.
        let retired: Set<String> = ["push_note"]
        let missing = Set(try Self.signatures().keys).subtracting(replicated).subtracting(retired)
        #expect(missing.isEmpty, "Ohne Nachbildung: \(missing.sorted())")
    }
}
