import Foundation

// SortDescriptor for key paths of a Swift type (iOS 17), as SwiftData's fetches read them back.
final class Row {
    var a0 = 0, a1 = 0, a2 = 0, a3 = 0, a4 = 0, a5 = 0, a6 = 0, a7 = 0, a8 = 0, a9 = 0, b0 = 0, b1 = 0, b2 = 0, b3 = 0
    var name = "", title: String? = nil, date = Date(), when: Date? = nil, other = ""
}
struct Request<T> { var sortBy: [SortDescriptor<T>] }

@available(macOS 14, iOS 17, *)
func paths() -> [(PartialKeyPath<Row>, SortDescriptor<Row>)] {
    let numbers: [KeyPath<Row, Int>] = [\.a0, \.a1, \.a2, \.a3, \.a4, \.a5, \.a6, \.a7, \.a8, \.a9, \.b0, \.b1, \.b2, \.b3]
    var out: [(PartialKeyPath<Row>, SortDescriptor<Row>)] = numbers.map { ($0, SortDescriptor($0, order: .reverse)) }
    out.append((\Row.name, SortDescriptor(\Row.name)))
    out.append((\Row.title, SortDescriptor(\Row.title, comparator: .lexical)))
    out.append((\Row.date, SortDescriptor(\Row.date, order: .reverse)))
    out.append((\Row.when, SortDescriptor(\Row.when)))
    out.append((\Row.other, SortDescriptor(\Row.other, comparator: .localized)))
    out.append((\Row.name, SortDescriptor(\Row.name, comparator: String.StandardComparator(.localizedStandard, order: .reverse))))
    out.append((\Row.name, SortDescriptor(\Row.name, comparator: .localizedStandard, order: .reverse)))
    out.append((\Row.title, SortDescriptor(\Row.title, comparator: .lexical, order: .reverse)))
    return out
}

@main struct Main {
    static func main() {
        setbuf(stdout, nil)
        guard #available(macOS 14, iOS 17, *) else { return }
        var wrong = 0
        for (index, (path, sort)) in paths().enumerated() where sort.keyPath != path { wrong += 1; print("path", index, "is", sort.keyPath as Any) }
        // Which way: the order given beside a comparator counts, not the comparator's own.
        let orders: [(SortDescriptor<Row>, SortOrder)] = [(SortDescriptor(\Row.name, comparator: .localized, order: .reverse), .reverse), (SortDescriptor(\Row.name, comparator: .localized, order: .forward), .forward), (SortDescriptor(\Row.title, comparator: .lexical, order: .reverse), .reverse), (SortDescriptor(\Row.name, comparator: String.StandardComparator(.localized, order: .reverse), order: .forward), .forward)]
        for (index, (sort, order)) in orders.enumerated() where sort.order != order { wrong += 1; print("order", index, "is", sort.order) }
        // In a list, copied, compared, and after the list changed.
        var request = Request(sortBy: paths().map(\.1))
        request.sortBy.append(contentsOf: request.sortBy)
        request.sortBy.removeFirst(3)
        for sort in request.sortBy where sort.keyPath == nil { wrong += 1; print("lost in a list") }
        // What the app's own code does with it.
        var reversed = request.sortBy[0]
        reversed.order = reversed.order == .forward ? .reverse : .forward
        if reversed.keyPath != request.sortBy[0].keyPath { wrong += 1; print("lost when turned around") }
        let data = try? JSONEncoder().encode(SortDescriptor(\Row.name))
        print("encoded", data.map { String(decoding: $0, as: UTF8.self) } ?? "no")
        DispatchQueue.concurrentPerform(iterations: 2000) { round in
            for (path, sort) in paths() where sort.keyPath != path { fatalError("lost in round \(round)") }
        }
        print(wrong == 0 ? "Sort paths passed" : "Sort paths: \(wrong) wrong")
        exit(wrong == 0 ? 0 : 1)
    }
}
