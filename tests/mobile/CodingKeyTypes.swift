// scripts/test_coding_keys.sh: dictionaries whose keys are types of the program's own, as on iOS 15.0 to 15.3: these types conform to our
// protocol, which the system does not know. With "off" as argument nothing is replaced, and the first checks have to fail as they do there.
import Foundation

struct Tagged<Tag, Raw: Codable & Hashable>: Codable, Hashable {
    let raw: Raw
    init(_ raw: Raw) { self.raw = raw }
    init(from decoder: any Decoder) throws { raw = try decoder.singleValueContainer().decode(Raw.self) }
    func encode(to encoder: any Encoder) throws { var c = encoder.singleValueContainer(); try c.encode(raw) }
}
extension Tagged: EncoreCodingKeys15.CodingKeyRepresentable where Raw: EncoreCodingKeys15.CodingKeyRepresentable {
    var codingKey: any CodingKey { raw.codingKey }
    init?<T: CodingKey>(codingKey: T) { guard let raw = Raw(codingKey: codingKey) else { return nil }; self.raw = raw }
}
@_silgen_name("encoreLeftOutCount") func leftOut() -> Int32
enum AccountTag {}
enum Feature: String, Codable, EncoreCodingKeys15.CodingKeyRepresentable { case voice, canvas }
enum Level: Int, Codable, EncoreCodingKeys15.CodingKeyRepresentable { case low = 1, high = 2 }
struct Plain: Codable, Hashable { let id: Int }
struct Account: Codable, Equatable { let name: String; let features: [Feature: Bool]; let levels: [Level: String] }
struct Answer: Codable, Equatable { let accounts: [Tagged<AccountTag, String>: Account]; let count: [String: Int]; let numbers: [Int: Int] }

@main struct Test {
    static func main() {
        var failed: Int32 = 0
        func check(_ what: String, _ body: () throws -> Bool) {
            do { let right = try body(); print(right ? "ok  " : "FAIL", what); if !right { failed += 1 } } catch { print("FAIL", what, String(describing: error).prefix(160)); failed += 1 }
        }
        let json = #"{"accounts":{"acc-1":{"name":"One","features":{"voice":true,"canvas":false},"levels":{"2":"x"}}},"count":{"a":1},"numbers":{"7":8}}"#
        let value = Answer(accounts: [Tagged("acc-1"): Account(name: "One", features: [.voice: true, .canvas: false], levels: [.high: "x"])], count: ["a": 1], numbers: [7: 8])
        check("an object with keys of its own type is read") { try JSONDecoder().decode(Answer.self, from: Data(json.utf8)) == value }
        check("and written as one") {
            let text = String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
            return text.contains(#""accounts":{"acc-1":{"#) && text.contains(#""levels":{"2":"x"}"#)
        }
        check("an unknown key is an error") { do { _ = try JSONDecoder().decode([Feature: Bool].self, from: Data(#"{"other":true}"#.utf8)); return false } catch DecodingError.dataCorrupted { return true } }
        check("keys that are strings and numbers") { try JSONDecoder().decode([String: [Int: Bool]].self, from: Data(#"{"a":{"1":true}}"#.utf8)) == ["a": [1: true]] }
        check("keys without the protocol stay a list") {
            let text = String(decoding: try JSONEncoder().encode([Plain(id: 1): "x"]), as: UTF8.self)
            return try text == #"[{"id":1},"x"]"# && JSONDecoder().decode([Plain: String].self, from: Data(text.utf8)) == [Plain(id: 1): "x"]
        }
        check("the text of an error elsewhere") { do { _ = try JSONDecoder().decode([Tagged<AccountTag, String>: Int].self, from: Data(#"{"a":"b"}"#.utf8)); return false } catch DecodingError.typeMismatch(_, let c) { return c.codingPath.map(\.stringValue) == ["a"] } }
        check("many types of keys, one after the other") {          // each is compared with those before it in the runtime's table of types
            func nested<T: Codable & Hashable & EncoreCodingKeys15.CodingKeyRepresentable>(_ key: T, _ depth: Int) throws -> Bool {
                let written = try JSONEncoder().encode([key: depth])
                guard try JSONDecoder().decode([T: Int].self, from: written) == [key: depth] else { return false }
                return try depth == 0 || nested(Tagged<T, T>(key), depth - 1)
            }
            return try nested("k", 40) && nested(7, 40)
        }
        print("the system left out K: Hashable", leftOut(), "times")
        exit(failed)
    }
}
