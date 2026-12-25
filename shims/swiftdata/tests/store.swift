import Foundation
import Observation
@testable import SwiftData

enum Mood: String, Codable, CaseIterable { case calm, busy }
struct Place: Codable, Hashable { var street: String; var number: Int }

@Model final class Folder {
    @Attribute(.unique) var name: String
    var created: Date
    @Relationship(deleteRule: .cascade, inverse: \Note.folder) var notes: [Note]
    init(name: String, created: Date = Date(), notes: [Note] = []) { self.name = name; self.created = created; self.notes = notes }
}
@Model final class Note {
    var title: String
    var description: String?
    var pages: Int
    var price: Double
    var isDone: Bool
    var due: Date?
    var uid: UUID
    var link: URL?
    var blob: Data?
    var mood: Mood
    var place: Place?
    var words: [String]
    var ratio: Float
    var amount: Decimal
    var folder: Folder?
    var tags: [Tag]
    init(title: String, pages: Int = 1, folder: Folder? = nil) {
        self.title = title; self.description = nil; self.pages = pages; self.price = 1.5; self.isDone = false; self.due = nil; self.uid = UUID(); self.link = nil
        self.blob = nil; self.mood = .calm; self.place = nil; self.words = []; self.ratio = 0.25; self.amount = Decimal(string: "12.34")!; self.folder = folder; self.tags = []
    }
}
@Model final class Tag {
    var text: String
    var notes: [Note]
    init(text: String) { self.text = text; self.notes = [] }
}
@Model final class Loner {
    #Unique<Loner>([\.a, \.b])
    #Index<Loner>([\.a])
    var a: Int
    var b: Int
    var note: Note?
    init(a: Int, b: Int) { self.a = a; self.b = b; self.note = nil }
}

var failures = 0, checks = 0
func check(_ ok: @autoclosure () throws -> Bool, _ what: String, line: Int = #line) {
    checks += 1
    do { if try ok() { return }; print("FAILED line \(line): \(what)") } catch { print("FAILED line \(line): \(what): \(error)") }
    failures += 1
}
typealias P = PredicateExpressions

actor Worker: SwiftData.ModelActor {
    nonisolated let modelExecutor: any SwiftData.ModelExecutor
    nonisolated let modelContainer: SwiftData.ModelContainer
    init(modelContainer: SwiftData.ModelContainer) {
        let modelContext = ModelContext(modelContainer)
        self.modelExecutor = DefaultSerialModelExecutor(modelContext: modelContext)
        self.modelContainer = modelContainer
    }
    func add(_ title: String) throws -> PersistentIdentifier {
        let note = Note(title: title)
        modelContext.insert(note)
        try modelContext.save()
        return note.persistentModelID
    }
    /// Leaves the saving to the context.
    func leave(_ title: String) { modelContext.autosaveEnabled = true; modelContext.insert(Note(title: title)) }
    var saved: Bool { !modelContext.hasChanges }
}

@main struct Tests {
    @MainActor static func main() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("sd-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("a.store")
        var noteID: PersistentIdentifier!
        do {
            let container = try ModelContainer(for: Folder.self, Loner.self, configurations: ModelConfiguration(url: url))
            check(Set(container.schema.entities.map(\.name)) == ["Folder", "Note", "Tag", "Loner"], "linked classes join the schema: \(container.schema.entities.map(\.name))")
            let context = container.mainContext
            context.autosaveEnabled = false
            let work = Folder(name: "Work")
            let first = Note(title: "First", pages: 3, folder: work)
            check(first.modelContext == nil && first.title == "First" && first.folder === work, "values before insertion")
            context.insert(first)
            check(first.modelContext == context && work.modelContext == context, "a linked model is inserted too")
            check(work.notes.count == 1 && work.notes.first === first, "the other end of a link")
            first.description = "text"; first.due = Date(timeIntervalSinceReferenceDate: 100); first.link = URL(string: "https://example.com/a"); first.blob = Data([1, 2, 3])
            first.mood = .busy; first.place = Place(street: "Main", number: 4); first.words = ["a", "b"]; first.isDone = true; first.ratio = 0.5
            let second = Note(title: "second", pages: 10)
            work.notes.append(second)
            check(second.modelContext == context && second.folder === work, "appending inserts and links")
            let red = Tag(text: "red"), blue = Tag(text: "blue")
            first.tags = [red, blue]; second.tags = [red]
            check(Set(red.notes.map(\.title)) == ["First", "second"], "many to many")
            let before = first.persistentModelID, hash = first.hashValue
            check(context.hasChanges && first.hasChanges, "has changes")
            var saved: Notification?
            let token = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: context, queue: nil) { saved = $0 }
            try context.save()
            NotificationCenter.default.removeObserver(token)
            check((saved?.userInfo?["insertedIdentifiers"] as? [PersistentIdentifier])?.count == 5, "didSave tells what was inserted: \(String(describing: saved?.userInfo))")
            check(!context.hasChanges && !first.hasChanges, "no changes after saving")
            check(first.persistentModelID == before && first.hashValue == hash, "identifiers stay equal")
            noteID = first.persistentModelID
            check(noteID.storeIdentifier != nil && noteID.entityName == "Note", "identifier parts")
            check(try JSONDecoder().decode(PersistentIdentifier.self, from: JSONEncoder().encode(noteID!)) == noteID, "identifier coding")
        }
        do {    // from the file
            let container = try ModelContainer(for: Folder.self, Loner.self, configurations: ModelConfiguration(url: url))
            let context = container.mainContext
            let notes = try context.fetch(FetchDescriptor<Note>(sortBy: [SortDescriptor(\.title)]))
            check(notes.map(\.title) == ["First", "second"], "sorted fetch: \(notes.map(\.title))")
            let first = notes[0]
            check(first.description == "text" && first.due == Date(timeIntervalSinceReferenceDate: 100) && first.link?.absoluteString == "https://example.com/a" && first.blob == Data([1, 2, 3]), "simple values")
            check(first.mood == .busy && first.place == Place(street: "Main", number: 4) && first.words == ["a", "b"] && first.isDone && first.ratio == 0.5 && first.amount == Decimal(string: "12.34"), "coded values")
            check(first.pages == 3 && first.price == 1.5, "numbers")
            check(first.folder?.name == "Work" && first.folder?.notes.count == 2 && first.folder?.notes.first === first, "links")
            check(first.persistentModelID == noteID && context.model(for: noteID) as? Note === first, "found by identifier")
            check((context.registeredModel(for: noteID) as Note?) === first, "registered model")

            // Predicates, as the macro writes them.
            func count(_ predicate: Predicate<Note>, _ native: Bool = true, line: Int = #line) -> Int {
                #if OURS
                check((PredicateReader.read(predicate, EntityInfo.of(Note.self), context) != nil) == native, "runs in the database: \(native)", line: line)
                #endif
                let viaDatabase = (try? context.fetch(FetchDescriptor<Note>(predicate: predicate)).count) ?? -1
                let direct = notes.filter { (try? predicate.evaluate($0)) ?? false }.count
                check(viaDatabase == direct, "same answer: \(viaDatabase) \(direct)", line: line)
                check((try? context.fetchCount(FetchDescriptor<Note>(predicate: predicate))) == direct, "same count", line: line)
                return viaDatabase
            }
            check(count(Predicate<Note> { n in P.build_Equal(lhs: P.build_KeyPath(root: P.build_Arg(n), keyPath: \.title), rhs: P.build_Arg("First")) }) == 1, "equal")
            check(count(Predicate<Note> { n in P.build_Comparison(lhs: P.build_KeyPath(root: P.build_Arg(n), keyPath: \.pages), rhs: P.build_Arg(2), op: .greaterThan) }) == 2, "greater")
            check(count(Predicate<Note> { n in P.build_Conjunction(lhs: P.build_KeyPath(root: P.build_Arg(n), keyPath: \.isDone), rhs: P.build_Comparison(lhs: P.build_KeyPath(root: P.build_Arg(n), keyPath: \.pages), rhs: P.build_Arg(5), op: .lessThanOrEqual)) }) == 1, "and")
            check(count(Predicate<Note> { n in P.build_Negation(P.build_KeyPath(root: P.build_Arg(n), keyPath: \.isDone)) }) == 1, "not")
            check(count(Predicate<Note> { n in P.build_localizedStandardContains(P.build_KeyPath(root: P.build_Arg(n), keyPath: \.title), P.build_Arg("SEC")) }) == 1, "search")
            check(count(Predicate<Note> { n in P.build_contains(P.build_KeyPath(root: P.build_Arg(n), keyPath: \.title), P.build_Arg("irs")) }) == 1, "contains")
            check(count(Predicate<Note> { n in P.build_starts(P.build_KeyPath(root: P.build_Arg(n), keyPath: \.title), with: P.build_Arg("sec")) }, true) == 1, "starts")
            check(count(Predicate<Note> { n in P.build_Equal(lhs: P.build_KeyPath(root: P.build_Arg(n), keyPath: \.due), rhs: P.build_NilLiteral()) }) == 1, "is nil")
            check(count(Predicate<Note> { n in P.build_NotEqual(lhs: P.build_KeyPath(root: P.build_Arg(n), keyPath: \.description), rhs: P.build_Arg("text" as String?)) }) == 1, "not equal keeps missing")
            check(count(Predicate<Note> { n in P.build_contains(P.build_Arg(["First", "x"]), P.build_KeyPath(root: P.build_Arg(n), keyPath: \.title)) }) == 1, "in a list")
            check(count(Predicate<Note> { n in P.build_Equal(lhs: P.build_flatMap(P.build_KeyPath(root: P.build_Arg(n), keyPath: \.folder)) { f in P.build_KeyPath(root: P.build_Arg(f), keyPath: \.name) }, rhs: P.build_Arg("Work" as String?)) }) == 2, "through a link")
            check(count(Predicate<Note> { n in P.build_contains(P.build_KeyPath(root: P.build_Arg(n), keyPath: \.tags)) { t in P.build_Equal(lhs: P.build_KeyPath(root: P.build_Arg(t), keyPath: \.text), rhs: P.build_Arg("blue")) } }) == 1, "contains where")
            check(count(Predicate<Note> { n in P.build_allSatisfy(P.build_KeyPath(root: P.build_Arg(n), keyPath: \.tags)) { t in P.build_Equal(lhs: P.build_KeyPath(root: P.build_Arg(t), keyPath: \.text), rhs: P.build_Arg("red")) } }) == 1, "all satisfy")
            check(count(Predicate<Note> { n in P.build_KeyPath(root: P.build_KeyPath(root: P.build_Arg(n), keyPath: \.tags), keyPath: \.isEmpty) }) == 0, "is empty")
            check(count(Predicate<Note> { n in P.build_Equal(lhs: P.build_KeyPath(root: P.build_Arg(n), keyPath: \.persistentModelID), rhs: P.build_Arg(noteID!)) }) == 1, "by identifier")
            check(count(Predicate<Note> { n in P.build_contains(P.build_KeyPath(root: P.build_Arg(n), keyPath: \.words), P.build_Arg("a")) }, false) == 1, "in a stored list")
            check(count(Predicate<Note> { n in P.build_Equal(lhs: P.build_KeyPath(root: P.build_Arg(n), keyPath: \.mood), rhs: P.build_Arg(Mood.busy)) }, false) == 1, "enum")
            check(count(Predicate<Note> { n in P.build_contains(P.build_ClosedRange(lower: P.build_Arg(3), upper: P.build_Arg(9)), P.build_KeyPath(root: P.build_Arg(n), keyPath: \.pages)) }) == 1, "in a range")
            check(count(Predicate<Note> { n in P.build_Arg(true) }) == 2, "always")

            // Sorting and slicing.
            check(try context.fetch(FetchDescriptor<Note>(sortBy: [SortDescriptor(\.pages, order: .reverse)])).map(\.pages) == [10, 3], "sort by number")
            check(try context.fetch(FetchDescriptor<Note>(sortBy: [SortDescriptor(\.title, comparator: .localizedStandard)])).map(\.title) == ["First", "second"], "sort localized")
            var one = FetchDescriptor<Note>(sortBy: [SortDescriptor(\.pages)]); one.fetchLimit = 1; one.fetchOffset = 1
            check(try context.fetch(one).map(\.pages) == [10], "limit and offset")
            let third = Note(title: "Third", pages: 1); context.insert(third)
            check(try context.fetch(one).map(\.pages) == [3], "pending rows count too")
            one.includePendingChanges = false
            check(try context.fetch(one).map(\.pages) == [10], "without pending rows")

            // Views follow changes at the other end of a link and from elsewhere.
            final class Flag: @unchecked Sendable { var on = false }
            func fires(_ read: () -> Void, _ change: () throws -> Void) rethrows -> Bool {
                let flag = Flag()
                withObservationTracking(read) { flag.on = true }
                try change()
                return flag.on
            }
            let work = first.folder!
            check(fires({ _ = work.notes }) { third.folder = work } && work.notes.count == 3, "observing the other end")
            check(fires({ _ = first.title }) { first.title = "1st" }, "observing a value")
            check(!fires({ _ = first.title }) { first.pages = 4 }, "only what was read")
            check(fires({ _ = work.notes }) { context.delete(third) } && work.notes.count == 2, "observing a deletion: \(work.notes.count)")
            check(third.isDeleted && third.title == "Third", "a deleted model keeps its values")
            context.rollback()
            check(first.title == "First" && first.pages == 3 && !context.hasChanges, "rollback")

            // Another context.
            let other = ModelContext(container)
            let same = try other.fetch(FetchDescriptor<Note>(sortBy: [SortDescriptor(\.title)]))[0]
            check(same !== first && same == first && same.persistentModelID == first.persistentModelID, "same row, other object")
            let extra = Note(title: "Extra"); other.insert(extra); same.title = "Renamed"
            _ = first.title
            let flag = Flag()
            withObservationTracking({ _ = first.title }) { flag.on = true }
            try other.save()
            try await Task.sleep(nanoseconds: 200_000_000)
            check(first.title == "Renamed" && flag.on, "changes come over from another context")
            check(try context.fetchCount(FetchDescriptor<Note>()) == 3, "new rows too")

            // Actor.
            let worker = Worker(modelContainer: container)
            let made = try await worker.add("From actor")
            check((context.model(for: made) as? Note)?.title == "From actor", "actor's model, by identifier")

            // Unique values replace.
            let again = Folder(name: "Work", created: Date(timeIntervalSinceReferenceDate: 7)); context.insert(again)
            try context.save()
            check(try context.fetchCount(FetchDescriptor<Folder>()) == 1, "unique: one row left")
            check(again.name == "Work" && again.created == Date(timeIntervalSinceReferenceDate: 7), "unique: the new values")
            for value in [1, 2] { let l = Loner(a: 1, b: value); context.insert(l) }
            let twice = Loner(a: 1, b: 2); context.insert(twice)
            try context.save()
            check(try context.fetchCount(FetchDescriptor<Loner>()) == 2 && twice.a == 1, "#Unique over two properties")

            // Links without another end.
            let loner = try context.fetch(FetchDescriptor<Loner>())[0]
            let friend = try context.fetch(FetchDescriptor<Note>())[0]
            loner.note = friend; try context.save(); context.delete(friend); try context.save()
            check(loner.note == nil, "a link to a deleted row is cleared")

            // Cascade, batch delete, autosave.
            let doomed = Folder(name: "Doomed"); doomed.notes = [Note(title: "x"), Note(title: "y")]; context.insert(doomed); try context.save()
            let child = doomed.notes[0]
            context.delete(doomed)
            check(child.isDeleted, "cascade marks the linked rows")
            try context.save()
            check(child.title == "x" || child.title == "y", "and they keep their values")
            check(try context.fetch(FetchDescriptor<Note>()).allSatisfy { $0.title != "x" }, "cascade")
            context.autosaveEnabled = true
            context.insert(Note(title: "auto"))
            try await Task.sleep(nanoseconds: 700_000_000)
            check(!context.hasChanges, "autosave")
            try context.delete(model: Note.self, where: Predicate<Note> { n in P.build_Equal(lhs: P.build_KeyPath(root: P.build_Arg(n), keyPath: \.title), rhs: P.build_Arg("auto")) })
            try context.save()
            check(try context.fetch(FetchDescriptor<Note>()).allSatisfy { $0.title != "auto" }, "batch delete")

            // Undo.
            let undo = UndoManager(); undo.groupsByEvent = false; context.undoManager = undo
            let kept = try context.fetch(FetchDescriptor<Note>())[0]; let old = kept.title
            undo.beginUndoGrouping(); kept.title = "changed"; context.processPendingChanges(); undo.endUndoGrouping()
            check(fires({ _ = kept.title }) { undo.undo() } && kept.title == old, "undo: \(kept.title)")
        }
        // A context of the app's own that saves by itself, used on the main thread: the save must not run beside the app's changes.
        do {
            let container = try ModelContainer(for: Folder.self, Loner.self, configurations: ModelConfiguration(url: folder.appendingPathComponent("own.store")))
            var own: ModelContext? = ModelContext(container)
            own!.autosaveEnabled = true
            var elsewhere = 0
            let watch = NotificationCenter.default.addObserver(forName: .NSManagedObjectContextWillSave, object: nil, queue: nil) { _ in if !Thread.isMainThread { elsewhere += 1 } }
            let home = Folder(name: "Home"); own!.insert(home)
            for round in 0..<40 {
                for number in 0..<50 { let note = Note(title: "r\(round).\(number)", folder: home); own!.insert(note); note.pages = number; _ = home.notes.count }
                try await Task.sleep(nanoseconds: 10_000_000)
            }
            try await Task.sleep(nanoseconds: 700_000_000)
            check(!own!.hasChanges, "a context of one's own saves by itself")
            check(elsewhere == 0, "and does so on the thread that uses it: \(elsewhere) saves elsewhere")
            check(try ModelContext(container).fetchCount(FetchDescriptor<Note>()) == 2000, "everything was saved")
            NotificationCenter.default.removeObserver(watch)
            // Changed on some other thread and let go.
            await Task.detached { let brief = ModelContext(container); brief.autosaveEnabled = true; brief.insert(Note(title: "brief")) }.value
            own = nil
            check(try ModelContext(container).fetchCount(FetchDescriptor<Note>()) == 2001, "a context that goes away saves what is left")
            let worker = Worker(modelContainer: container)
            await worker.leave("actor")
            try await Task.sleep(nanoseconds: 300_000_000)
            let saved = await worker.saved
            check(saved, "a model actor's context saves by itself")
            check(try ModelContext(container).fetchCount(FetchDescriptor<Note>()) == 2002, "a model actor's change is in the store")
        }
        // In memory.
        let memory = try ModelContainer(for: Folder.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        memory.mainContext.insert(Folder(name: "m")); try memory.mainContext.save()
        check(try ModelContext(memory).fetchCount(FetchDescriptor<Folder>()) == 1, "in memory")
        let start = Date()
        for number in 0..<5000 { memory.mainContext.insert(Note(title: "n\(number)", pages: number)) }
        try memory.mainContext.save()
        let inserted = Date()
        let all = try memory.mainContext.fetch(FetchDescriptor<Note>(sortBy: [SortDescriptor(\.pages)]))
        let sum = all.reduce(0) { $0 + $1.pages }
        print("5000 inserted in \(inserted.timeIntervalSince(start)) s, fetched and read in \(-inserted.timeIntervalSinceNow) s \(sum)")
        print(failures == 0 ? "all \(checks) checks passed" : "\(failures) of \(checks) checks FAILED")
        exit(failures == 0 ? 0 : 1)
    }
}
