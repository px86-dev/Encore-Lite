import CoreData
#if canImport(EncoreData13)
import EncoreData13
#endif

private struct ProbeError: Error, Equatable {
    let code: Int
}

@main
struct ContextProbe {
    static func main() {
        let context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
        precondition(context.concurrencyType == .privateQueueConcurrencyType, "expected private queue context")

        let returned: Int = context.EncoreData13::performAndWait {
            42
        }
        precondition(returned == 42, "performAndWait returned \(returned)")

        let missing: Int? = context.EncoreData13::performAndWait { () -> Int? in
            nil
        }
        precondition(missing == nil, "performAndWait did not preserve nil")

        do {
            _ = try context.EncoreData13::performAndWait { () -> Int in
                throw ProbeError(code: 7)
            }
            fatalError("performAndWait did not rethrow")
        } catch let error as ProbeError {
            precondition(error.code == 7, "wrong error: \(error)")
        } catch {
            fatalError("unexpected error: \(error)")
        }

        let afterError: Int = context.EncoreData13::performAndWait {
            11
        }
        precondition(afterError == 11, "context unusable after rethrow")
        print("ContextProbe passed")
    }
}
