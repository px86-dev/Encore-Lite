import CoreData
import Foundation

public class ModelContext: Equatable {
    let managed: NSManagedObjectContext
    private let owner: ModelContainer
    private let isMain: Bool
    /// Changes with every change, so that lists read from it know whether they are current.
    private(set) var generation = 0
    private var watches: [ObjectIdentifier: Watch] = [:]
    private var saving = false
    private var saveScheduled = false
    private var tokens: [any NSObjectProtocol] = []
    var restoring = false
    /// The thread that runs something of ours on Core Data's queue at the moment.
    private var worker: pthread_t?

    /// Someone who shows what is in the context (`@Query`).
    final class Watch { let changed: (_ entity: String?, _ property: String?) -> Void; init(_ changed: @escaping (String?, String?) -> Void) { self.changed = changed } }

    public var author: String? { didSet { managed.transactionAuthor = author } }
    public var editingState = EditingState()
    public var container: ModelContainer { owner }
    public var autosaveEnabled: Bool { didSet { if autosaveEnabled, managed.hasChanges { scheduleSave() } } }
    public var undoManager: UndoManager? { get { managed.undoManager } set { managed.undoManager = newValue } }

    public init(_ container: ModelContainer) {
        owner = container
        isMain = false
        autosaveEnabled = false
        managed = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
        setUp()
    }
    init(_ container: ModelContainer, main: Bool) {
        owner = container
        isMain = main
        autosaveEnabled = main
        managed = NSManagedObjectContext(concurrencyType: main ? .mainQueueConcurrencyType : .privateQueueConcurrencyType)
        setUp()
    }
    private func setUp() {
        let main = isMain, container = owner
        managed.persistentStoreCoordinator = container.coordinator
        managed.mergePolicy = NSMergePolicy(merge: .mergeByPropertyObjectTrumpMergePolicyType)
        managed.undoManager = nil
        let center = NotificationCenter.default
        tokens.append(center.addObserver(forName: .NSManagedObjectContextObjectsDidChange, object: managed, queue: nil) { [weak self] in self?.rowsChanged($0) })
        if main {
            managed.automaticallyMergesChangesFromParent = true
            tokens.append(center.addObserver(forName: NSManagedObjectContext.didMergeChangesObjectIDsNotification, object: managed, queue: nil) { [weak self] in self?.merged($0) })
            for name in ["UIApplicationWillResignActiveNotification", "UIApplicationDidEnterBackgroundNotification", "UIApplicationWillTerminateNotification",
                         "NSApplicationWillTerminateNotification"] {
                tokens.append(center.addObserver(forName: Notification.Name(name), object: nil, queue: nil) { [weak self] _ in self?.autosave() })
            }
        }
    }
    deinit {
        for token in tokens { NotificationCenter.default.removeObserver(token) }
        // Nobody uses it any more, whatever thread that was on.
        if autosaveEnabled, !isMain { managed.performAndWait { if managed.hasChanges { try? managed.save() } } }
    }
    public static func == (lhs: ModelContext, rhs: ModelContext) -> Bool { lhs === rhs }

    // MARK: Watching

    func watch(_ changed: @escaping (_ entity: String?, _ property: String?) -> Void) -> Watch {
        let watch = Watch(changed)
        watches[ObjectIdentifier(watch)] = watch
        return watch
    }
    func unwatch(_ watch: Watch) { watches[ObjectIdentifier(watch)] = nil }

    /// After a change the app made: `property` nil for a new or deleted row, `entity` nil when it could be anything.
    func changed(_ entity: String?, _ property: String?) {
        generation &+= 1
        for watch in Array(watches.values) { watch.changed(entity, property) }
        if autosaveEnabled { scheduleSave() }
    }
    /// Runs a change to one end of a relationship, telling views that read the other end.
    func announcing(_ rows: [ModelObject], _ property: Property?, others: [ModelObject] = [], _ own: Property? = nil, _ change: () -> Void) {
        let ends = property.map { property in rows.compactMap { row in row.record.map { ($0, property) } } } ?? []
        let more = own.map { own in others.compactMap { row in row.record.map { ($0, own) } } } ?? []
        for (record, property) in ends + more { record.announce(property, will: true) }
        change()
        generation &+= 1
        for (record, property) in ends + more { record.announce(property, will: false) }
    }

    /// Core Data's account of changes the app did not make through a property: undo, rollback, and what a deletion takes along.
    private func rowsChanged(_ note: Notification) {
        let undoing = restoring || managed.undoManager?.isUndoing == true || managed.undoManager?.isRedoing == true
        guard deleting || undoing, let info = note.userInfo else { return }
        func rows(_ key: String) -> [ModelObject] { (info[key] as? Set<NSManagedObject>)?.compactMap { $0 as? ModelObject } ?? [] }
        generation &+= 1
        if deleting {
            for row in rows(NSDeletedObjectsKey) { row.record?.deleted = true }
            for row in rows(NSUpdatedObjectsKey) { row.record?.announceAll() }
            return
        }
        for row in rows(NSUpdatedObjectsKey) + rows(NSInsertedObjectsKey) + rows(NSRefreshedObjectsKey) { row.record?.deleted = false; row.record?.values = [:]; row.record?.announceAll() }
        for watch in Array(watches.values) { watch.changed(nil, nil) }
    }
    private var deleting = false
    /// Another context has saved, and this one has taken its changes in.
    private func merged(_ note: Notification) {
        generation &+= 1
        for key in ["updated_objectIDs", "refreshed_objectIDs", "deleted_objectIDs"] {
            for id in note.userInfo?[key] as? Set<NSManagedObjectID> ?? [] { (managed.registeredObject(for: id) as? ModelObject)?.record?.announceAll() }
        }
        for watch in Array(watches.values) { watch.changed(nil, nil) }
    }

    // MARK: Models and rows

    func model(_ row: ModelObject) -> (any PersistentModel)? {
        if let model = row.record?.model { return model }
        guard let info = owner.entities[row.entity.name ?? ""] else { return nil }
        let record = row.record ?? Record(row, info, self)
        row.record = record
        func make<M: PersistentModel>(_: M.Type) -> any PersistentModel { M(backingData: DefaultBackingData<M>(record)) }
        let model = _openExistential(info.type, do: make)
        record.model = model
        return model
    }
    /// The row for a model, which joins this context if it is in none.
    func row(for model: any PersistentModel) -> ModelObject? {
        guard let record = SwiftData.record(of: model) else { return nil }
        if let row = record.object {
            if record.context === self { return row }
            if row.objectID.isTemporaryID { try? record.context?.save() }
            return managed.object(with: row.objectID) as? ModelObject
        }
        insertAny(model)
        return record.object
    }
    func insertAny(_ model: any PersistentModel) {
        guard let record = SwiftData.record(of: model), record.object == nil else { return }
        guard let entity = owner.coordinator.managedObjectModel.entitiesByName[record.info.name] else {
            NSLog("SwiftData: %@ is not in this container's schema", record.info.name)
            return
        }
        let row = ModelObject(entity: entity, insertInto: managed)
        let values = record.values
        record.values = [:]
        record.object = row
        record.context = self
        record.model = model
        record.deleted = false
        row.record = record
        if record.identity.address != nil { record.identity = Identity(entity: record.info.name) }
        record.identity.record = record
        for property in record.info.properties {
            guard let value = values[property.name] else { continue }
            switch property.kind {
            case .toOne:
                if let other = flattened(value) as? any PersistentModel, let target = self.row(for: other) { row.setValue(target, forKey: property.stored) }
            case .toMany:
                let others = (flattened(value) as? any Sequence).map { $0.compactMap { $0 as? any PersistentModel } } ?? []
                let targets = others.compactMap { self.row(for: $0) }
                if !targets.isEmpty { row.setValue(NSOrderedSet(array: targets), forKey: property.stored) }
            case .transformable: row.setValue(flattened(value), forKey: property.stored)
            default: row.setValue(property.raw(value), forKey: property.stored)
            }
        }
        // Views that show the other end of a link see the new row in it.
        for property in record.info.properties {
            guard let inverse = property.inverse else { continue }
            let targets = (row.value(forKey: property.stored) as? NSOrderedSet)?.array as? [ModelObject] ?? (row.value(forKey: property.stored) as? ModelObject).map { [$0] } ?? []
            for target in targets { target.record?.announce(inverse, will: true); target.record?.announce(inverse, will: false) }
        }
        changed(record.info.name, nil)
    }

    public func model(for persistentModelID: PersistentIdentifier) -> any PersistentModel {
        if let record = record(for: persistentModelID), let model = record.model { return model }
        guard let id = managedID(persistentModelID), let row = managed.object(with: id) as? ModelObject, let model = model(row) else {
            fatalError("SwiftData: no model for \(persistentModelID)")
        }
        return model
    }
    private func record(for id: PersistentIdentifier) -> Record? {
        guard let record = id.id.identity.record, record.context === self else { return nil }
        return record
    }
    func managedID(_ id: PersistentIdentifier) -> NSManagedObjectID? {
        let identity = id.id.identity
        if let row = identity.record?.object { return row.objectID }
        guard let address = identity.address ?? URL(string: "x-coredata://\(identity.store ?? "")/\(identity.entity)/\(identity.primaryKey ?? "")") else { return nil }
        return owner.coordinator.managedObjectID(forURIRepresentation: address)
    }
    public func registeredModel<T>(for persistentModelID: PersistentIdentifier) -> T? where T: PersistentModel {
        if let record = record(for: persistentModelID) { return record.model as? T }
        guard let id = managedID(persistentModelID), let row = managed.registeredObject(for: id) as? ModelObject, !row.isDeleted else { return nil }
        return model(row) as? T
    }

    // MARK: Changes

    public var insertedModelsArray: [any PersistentModel] { models(managed.insertedObjects) }
    public var changedModelsArray: [any PersistentModel] { models(managed.updatedObjects) }
    public var deletedModelsArray: [any PersistentModel] { models(managed.deletedObjects) }
    private func models(_ rows: Set<NSManagedObject>) -> [any PersistentModel] { rows.compactMap { ($0 as? ModelObject).flatMap(model) } }
    public var hasChanges: Bool { managed.hasChanges }

    public func insert<T>(_ model: T) where T: PersistentModel {
        guard let record = SwiftData.record(of: model) else { return }
        if let row = record.object, record.context === self {
            if row.isDeleted { row.managedObjectContext?.refresh(row, mergeChanges: true); record.deleted = false }     // taken back before it was saved
            return
        }
        if record.object != nil, record.context != nil { return }
        insertAny(model)
    }

    public func delete<T>(_ model: T) where T: PersistentModel {
        guard let record = SwiftData.record(of: model), let row = record.object, let context = record.context else { return }
        if context !== self {
            if let mine = try? managed.existingObject(with: row.objectID) as? ModelObject { remove([mine]) }
            return
        }
        remove([row])
    }
    private func remove(_ rows: [ModelObject]) {
        for row in rows where !row.isDeleted {
            keepValues(row)
            managed.delete(row)
            row.record?.deleted = true
        }
        // Carry the deletion through to linked rows now, so that views do not show what is about to go.
        deleting = true
        managed.processPendingChanges()
        deleting = false
        for case let row as ModelObject in managed.deletedObjects { row.record?.deleted = true }
        for entity in Set(rows.compactMap(\.entity.name)) { changed(entity, nil) }
        if Set(managed.deletedObjects.compactMap(\.entity.name)).count > 1 { changed(nil, nil) }
    }
    /// The app may still show a model, or one that goes with it, while and after its row is deleted.
    private func keepValues(_ row: ModelObject) {
        guard let record = row.record, record.values.isEmpty else { return }
        record.snapshot()
        for property in record.info.properties where property.relationship?.deleteRule == .cascade {
            let linked = row.value(forKey: property.stored)
            for other in (linked as? NSOrderedSet)?.array as? [ModelObject] ?? (linked as? ModelObject).map({ [$0] }) ?? [] { keepValues(other) }
        }
    }
    public func delete<T>(model: T.Type, where predicate: Predicate<T>? = nil, includeSubclasses: Bool = true) throws where T: PersistentModel {
        var descriptor = FetchDescriptor<T>()
        descriptor.predicate = predicate
        try managed.performAndWait { remove(try rows(descriptor)) }
    }

    public func rollback() {
        let inserted = managed.insertedObjects.compactMap { ($0 as? ModelObject)?.record }
        let touched = (managed.updatedObjects.union(managed.deletedObjects)).compactMap { ($0 as? ModelObject)?.record }
        for record in inserted { record.detach() }
        restoring = true
        managed.rollback()
        restoring = false
        for record in touched { record.deleted = false; record.values = [:]; record.announceAll() }
        changed(nil, nil)
    }
    public func processPendingChanges() { managed.processPendingChanges() }
    public func transaction(block: () throws -> Void) throws {
        try block()
        try save()
    }

    // MARK: Saving

    private func scheduleSave() {
        guard !saveScheduled else { return }
        saveScheduled = true
        let work = { [weak self] in
            guard let self else { return }
            self.saveScheduled = false
            self.autosave()
        }
        // SwiftData saves shortly after a change, between events. An app uses a context of its own on any one thread, and changes its models
        // there directly. Saving on Core Data's queue at the same time ended VirPulse, which has such a context on the main thread. So save
        // where the change was made: on the main thread, on the queue if a model actor made it, and otherwise not before the app does.
        if isMain || Thread.isMainThread { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work) }
        else if worker == pthread_self() { managed.perform { [weak self] in self?.working(work) } }
        else { saveScheduled = false }
    }
    /// Marks this thread as the one on the queue while `work` runs.
    func working<R>(_ work: () throws -> R) rethrows -> R {
        let before = worker
        worker = pthread_self()
        defer { worker = before }
        return try work()
    }
    private func autosave() {
        guard autosaveEnabled, managed.hasChanges else { return }
        do { try save() } catch { NSLog("SwiftData: autosave failed: %@", "\(error)") }
    }

    public func save() throws {
        guard managed.hasChanges, !saving else { return }
        saving = true
        defer { saving = false }
        NotificationCenter.default.post(name: ModelContext.willSave, object: self)
        let records = { (rows: Set<NSManagedObject>) in rows.compactMap { ($0 as? ModelObject)?.record } }
        managed.processPendingChanges()
        // Rows without a model object yet are in the notification too.
        for case let row as ModelObject in managed.insertedObjects where row.record == nil { _ = model(row) }
        let inserted = records(managed.insertedObjects), updated = records(managed.updatedObjects), deleted = records(managed.deletedObjects)
        let goneIDs = managed.deletedObjects.map { PersistentIdentifier(Identity.of($0.objectID)) }, updatedIDs = managed.updatedObjects.map { PersistentIdentifier(Identity.of($0.objectID)) }
        for record in inserted where !record.info.unique.isEmpty { record.snapshot() }
        try managed.performAndWait { try managed.save() }
        for record in deleted { record.deleted = true; record.detach(keepValues: false) }
        for record in inserted {
            if let row = record.object, row.managedObjectContext != nil, !row.isDeleted, !row.objectID.isTemporaryID {
                record.identity.settle(row.objectID)
                record.values = [:]
            } else {
                rejoin(record)
            }
        }
        _ = updated
        NotificationCenter.default.post(name: ModelContext.didSave, object: self, userInfo: [
            NotificationKey.insertedIdentifiers.rawValue: inserted.map(\.identifier),
            NotificationKey.updatedIdentifiers.rawValue: updatedIDs,
            NotificationKey.deletedIdentifiers.rawValue: goneIDs,
        ])
    }
    /// An inserted model that has the unique value of an existing row became that row (an "upsert").
    private func rejoin(_ record: Record) {
        let values = record.values
        record.object?.record = nil
        record.object = nil
        for names in record.info.unique {
            let conditions = names.compactMap { name -> NSPredicate? in
                guard let property = record.info.byName[name], let value = values[name] else { return nil }
                return NSPredicate(format: "%K == %@", property.stored, property.raw(value) ?? NSNull())
            }
            guard conditions.count == names.count else { continue }
            let request = NSFetchRequest<ModelObject>(entityName: record.info.name)
            request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: conditions)
            guard let row = try? managed.fetch(request).first else { continue }
            row.record = record
            record.object = row
            record.values = [:]
            record.identity.settle(row.objectID)
            return
        }
    }

    // MARK: Fetching

    /// The rows a descriptor asks for. What Core Data cannot answer is worked out on the model objects themselves.
    func rows<T: PersistentModel>(_ descriptor: FetchDescriptor<T>, slice: Bool = true) throws -> [ModelObject] {
        let info = EntityInfo.of(T.self)
        guard owner.entities[info.name] != nil else { throw SwiftDataError.unknownSchema }
        let request = NSFetchRequest<ModelObject>(entityName: info.name)
        request.returnsObjectsAsFaults = false
        request.includesPendingChanges = descriptor.includePendingChanges
        request.shouldRefreshRefetchedObjects = !isMain
        request.relationshipKeyPathsForPrefetching = descriptor.relationshipKeyPathsForPrefetching.compactMap { info.find($0)?.stored }
        var test: Predicate<T>?
        if let predicate = descriptor.predicate {
            if let condition = PredicateReader.read(predicate, info, self) { request.predicate = condition } else { test = predicate }
        }
        let sorts = descriptor.sortBy.map { SortReader.read($0, info) }
        let sortsNatively = !sorts.contains { $0 == nil }
        if sortsNatively { request.sortDescriptors = sorts.compactMap { $0 } }
        // A limit in the query would count rows that pending changes add or remove.
        let limitsNatively = slice && test == nil && sortsNatively && !(descriptor.includePendingChanges && managed.hasChanges)
        if limitsNatively {
            if let limit = descriptor.fetchLimit { request.fetchLimit = limit }
            if let offset = descriptor.fetchOffset { request.fetchOffset = offset }
        }
        var rows = try managed.fetch(request).filter { !$0.isDeleted }
        if let test {
            rows = try rows.filter { row in
                guard let model = model(row) as? T else { return false }
                return try test.evaluate(model)
            }
        }
        if !sortsNatively {
            let models = rows.compactMap { row in (model(row) as? T).map { (row, $0) } }
            rows = models.sorted { left, right in
                for sort in descriptor.sortBy {
                    switch sort.compare(left.1, right.1) {
                    case .orderedAscending: return true
                    case .orderedDescending: return false
                    case .orderedSame: continue
                    }
                }
                return false
            }.map(\.0)
        }
        if slice && !limitsNatively {
            if let offset = descriptor.fetchOffset { rows = Array(rows.dropFirst(offset)) }
            if let limit = descriptor.fetchLimit, limit > 0 { rows = Array(rows.prefix(limit)) }
        }
        return rows
    }
    private func perform<R>(_ work: () throws -> R) throws -> R { try managed.performAndWait { try working(work) } }

    public func fetch<T>(_ descriptor: FetchDescriptor<T>) throws -> [T] where T: PersistentModel {
        try perform { try rows(descriptor).compactMap { model($0) as? T } }
    }
    public func fetchCount<T>(_ descriptor: FetchDescriptor<T>) throws -> Int where T: PersistentModel {
        try perform {
            if !managed.hasChanges || !descriptor.includePendingChanges, let info = owner.entities[Schema.entityName(for: T.self)] {
                let condition = descriptor.predicate.map { PredicateReader.read($0, info, self) }
                if condition == nil || condition! != nil {
                    let request = NSFetchRequest<ModelObject>(entityName: info.name)
                    request.predicate = condition ?? nil
                    if let limit = descriptor.fetchLimit { request.fetchLimit = limit }
                    if let offset = descriptor.fetchOffset { request.fetchOffset = offset }
                    return try managed.count(for: request)
                }
            }
            return try rows(descriptor).count
        }
    }
    public func fetch<T>(_ descriptor: FetchDescriptor<T>, batchSize: Int) throws -> FetchResultsCollection<T> where T: PersistentModel {
        FetchResultsCollection(try fetch(descriptor))
    }
    public func fetchIdentifiers<T>(_ descriptor: FetchDescriptor<T>) throws -> [PersistentIdentifier] where T: PersistentModel {
        try perform { try rows(descriptor).map { $0.record?.identifier ?? PersistentIdentifier(Identity.of($0.objectID)) } }
    }
    public func fetchIdentifiers<T>(_ descriptor: FetchDescriptor<T>, batchSize: Int) throws -> FetchResultsCollection<PersistentIdentifier> where T: PersistentModel {
        FetchResultsCollection(try fetchIdentifiers(descriptor))
    }
    public func enumerate<T>(_ fetch: FetchDescriptor<T>, batchSize: Int = 5000, allowEscapingMutations: Bool = false, block: (_ model: T) throws -> Void) throws where T: PersistentModel {
        for model in try self.fetch(fetch) { try block(model) }
    }

    // MARK: Notifications

    public static let willSave = Notification.Name("SwiftDataModelContextWillSaveNotification")
    public static let didSave = Notification.Name("SwiftDataModelContextDidSaveNotification")
    public enum NotificationKey: String { case queryGeneration, invalidatedAllIdentifiers, insertedIdentifiers, updatedIdentifiers, deletedIdentifiers }

    // MARK: History (iOS 18)

    // No history is kept: an app that asks what changed since a point in time hears of nothing.
    public func fetchHistory<T>(_ descriptor: HistoryDescriptor<T>) throws -> [T] where T: HistoryTransaction { [] }
    public func deleteHistory<T>(_ descriptor: HistoryDescriptor<T>) throws where T: HistoryTransaction {}
}
@available(*, unavailable, message: "contexts cannot be shared across concurrency contexts")
extension ModelContext: @unchecked Sendable {}

public struct FetchDescriptor<T> where T: PersistentModel {
    public var predicate: Predicate<T>?
    public var sortBy: [SortDescriptor<T>]
    public var fetchLimit: Int?
    public var fetchOffset: Int?
    public var includePendingChanges: Bool = true
    public var propertiesToFetch: [PartialKeyPath<T>] = []
    public var relationshipKeyPathsForPrefetching: [PartialKeyPath<T>] = []
    public init(predicate: Predicate<T>? = nil, sortBy: [SortDescriptor<T>] = []) { self.predicate = predicate; self.sortBy = sortBy }
}
extension FetchDescriptor: @unchecked Sendable {}

public struct FetchResultsCollection<Element>: RandomAccessCollection {
    let elements: [Element]
    init(_ elements: [Element]) { self.elements = elements }
    public var startIndex: Int { 0 }
    public var endIndex: Int { elements.count }
    public subscript(position: Int) -> Element { elements[position] }
    public typealias Index = Int
    public typealias Indices = Range<Int>
    public typealias Iterator = IndexingIterator<FetchResultsCollection<Element>>
    public typealias SubSequence = Slice<FetchResultsCollection<Element>>
}

// MARK: Actors

public protocol ModelActor: Actor {
    nonisolated var modelContainer: ModelContainer { get }
    nonisolated var modelExecutor: any ModelExecutor { get }
}
public protocol ModelExecutor: Executor { var modelContext: ModelContext { get } }
public protocol SerialModelExecutor: ModelExecutor, SerialExecutor {}
extension ModelActor {
    nonisolated public var unownedExecutor: UnownedSerialExecutor {
        guard let executor = modelExecutor as? any SerialModelExecutor else { fatalError("SwiftData: \(Self.self) needs a serial executor") }
        return executor.asUnownedSerialExecutor()
    }
    public var modelContext: ModelContext { modelExecutor.modelContext }
    public subscript<T>(id: PersistentIdentifier, as as: T.Type) -> T? where T: PersistentModel { modelContext.model(for: id) as? T }
}
public class DefaultSerialModelExecutor: @unchecked Sendable, SerialModelExecutor {
    final public let modelContext: ModelContext
    public init(modelContext: ModelContext) { self.modelContext = modelContext }
}
extension DefaultSerialModelExecutor: SerialExecutor {
    public func enqueue(_ job: UnownedJob) {
        let executor = asUnownedSerialExecutor()
        let context = modelContext
        context.managed.perform { context.working { job._runSynchronously(on: executor) } }
    }
    public func asUnownedSerialExecutor() -> UnownedSerialExecutor { UnownedSerialExecutor(ordinary: self) }
}
