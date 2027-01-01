// Conformances that depend on a pack, as Claude's text field for a message has them. The compiler leaves out the runtime's room for notes in them, and
// iOS 15 followed the empty reference: scripts/test_pack_conformances.sh links this with a library of ours for iOS 15 and runs it on a phone.
import SwiftUI

struct ExactlyOne<each Part> { var parts: (repeat each Part) }
extension ExactlyOne: CustomStringConvertible where repeat each Part: CustomStringConvertible {
    var description: String {
        var all: [String] = []
        repeat all.append((each parts).description)
        return all.joined(separator: "+")
    }
}
extension ExactlyOne: Equatable where repeat each Part: Equatable {
    static func == (a: Self, b: Self) -> Bool {
        var same = true
        repeat (same = same && (each a.parts) == (each b.parts))
        return same
    }
}
struct Pieces<each Part> { var parts: (repeat each Part) }
extension Pieces: View where repeat each Part: View { var body: some View { TupleView((repeat each parts)) } }

@inline(never) func told<T: CustomStringConvertible>(_ t: T) -> String { t.description }
@inline(never) func same<T: Equatable>(_ a: T, _ b: T) -> Bool { a == b }
@inline(never) func bodyType<V: View>(_ v: V) -> String { "\(V.Body.self)".isEmpty ? "" : "view" }
@inline(never) func one<each P: CustomStringConvertible & Equatable>(_ p: repeat each P) -> (String, Bool) {
    let a = ExactlyOne(parts: (repeat each p)); return (told(a), same(a, a))
}

@main struct Test {
    static func main() {
        setvbuf(stdout, nil, _IONBF, 0)
        var failures = 0
        func check(_ name: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", name); if !ok { failures += 1 } }
        check("text of three", told(ExactlyOne(parts: (1, "two", 3.5))) == "1+two+3.5")
        check("text of one", told(ExactlyOne(parts: ("x"))) == "x")
        check("equal", same(ExactlyOne(parts: (1, "a")), ExactlyOne(parts: (1, "a"))))
        check("not equal", !same(ExactlyOne(parts: (1, "a")), ExactlyOne(parts: (1, "b"))))
        check("through a pack", one(1, "b", false) == ("1+b+false", true))
        check("a view", bodyType(Pieces(parts: (Text("a"), Color.red))) == "view")
        print(failures, "failures"); exit(failures == 0 ? 0 : 1)
    }
}
