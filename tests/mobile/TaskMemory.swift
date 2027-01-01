// scripts/test_task_memory.sh: `async let` with the memory of tasks as on iOS 15.0 to 15.3 (TaskMemory15.c). Argument: the mode of encoreTestMode.
import Foundation
@_silgen_name("encoreTestSet") func setMode(_ mode: Int32)
@_silgen_name("encoreTestCounts") func counts() -> Int64
enum Local { @TaskLocal static var id = 0; @TaskLocal static var small: UInt8 = 0 }
struct Big { var a = (0, 0, 0, 0, 0, 0, 0, 0), b = (0, 0, 0, 0, 0, 0, 0, 0), c = (0, 0, 0, 0, 0, 0, 0, 0), d = (0, 0, 0, 0, 0, 0, 0, 0); init(_ n: Int) { a.0 = n; d.7 = n } }
struct Failed: Error { let n: Int }
@inline(never) func little(_ n: Int) async -> Int { if n % 7 == 0 { await Task.yield() }; return n + 1 }
@inline(never) func large(_ n: Int) async throws -> Big {
    let x = Big(n), y = Big(n + 1), z = Big(n + 2); await Task.yield()
    if n % 5 == 4 { throw Failed(n: n) }
    return Big(x.a.0 + y.d.7 + z.a.0 - 2 * n - 3)
}
@inline(never) func one(_ n: Int) async -> Int {
    async let a = little(n); async let b = little(n + 1); async let c = little(n + 2)
    return await a + b + c
}
@inline(never) func two(_ n: Int) async -> Int {
    do { async let a = { () async throws -> Big in let p = Big(n), q = try await large(n), r = try await large(n); return Big(p.a.0 + q.a.0 + r.d.7 - 2 * n) }(); async let b = little(n); return try await a.d.7 + b - 1 }
    catch let f as Failed { return 2 * f.n } catch { return -1 }
}
@inline(never) func unused(_ n: Int) async -> Int { async let a = little(n); async let b = two(n); if n % 2 == 0 { return n }; return await b - n }        // a is never asked for
// As small as it gets. The library still asks for the memory of its task itself.
@inline(never) func plain(_ n: Int) -> Int { n &* 3 }
@inline(never) func tiny(_ n: Int) async -> Int { async let a = plain(n); async let b = plain(n + 1); return await a + b }
@inline(never) func generic<T: Sendable>(_ v: T, _ n: Int) async -> (T, Int) { async let w = { () async -> T in await Task.yield(); return v }(); async let k = one(n); return await (w, k) }
@main struct Test {
    static func main() async {
        setMode(Int32(CommandLine.arguments.dropFirst().first ?? "0")!)
        var wrong = 0
        await withTaskGroup(of: Int.self) { group in
            for t in 0..<8 { group.addTask {
                var bad = 0
                for n in 0..<400 {
                    if await tiny(n) != 6 * n + 3 { bad += 1 }
                    if await one(n) != 3 * n + 6 { bad += 1 }
                    if await two(n) != 2 * n { bad += 1 }
                    if await unused(n) != n { bad += 1 }
                    let r = await Local.$id.withValue(t) { await Local.$small.withValue(UInt8(n & 255)) { () async -> Int in async let i = Local.id; async let q = generic("x\(n)", n); let (s, v) = await q; return await (s == "x\(n)" && v == 3 * n + 6) ? i : -1 } }
                    if r != t { bad += 1 }
                }
                return bad
            } }
            for await b in group { wrong += b }
        }
        let c = counts(); print("wrong \(wrong), fillers \(c >> 32), given back \(c & 0xffffffff)"); exit(wrong == 0 && c >> 32 == c & 0xffffffff ? 0 : 1)
    }
}
