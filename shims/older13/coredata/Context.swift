// Core Data's throwing performAndWait on iOS 13.
import CoreData

private func encorePerformAndWait<T>(_ context: NSManagedObjectContext, _ block: () throws -> T) rethrows -> T {
    try withoutActuallyEscaping(block) { block -> T in
        var result: Result<T, Error>?
        let legacy: (@escaping () -> Void) -> Void = context.performAndWait
        legacy {
            result = Result { try block() }
        }
        return try result!.get()
    }
}

extension NSManagedObjectContext {
    public func performAndWait<T>(_ block: () throws -> T) rethrows -> T {
        try encorePerformAndWait(self, block)
    }
}

// iOS 15's scheduled async perform, built on the synchronous Core Data queue methods.
@available(iOS 15.0, *)
extension NSManagedObjectContext {
    public enum ScheduledTaskType: Hashable {
        case immediate
        case enqueued
    }

    public func perform<T>(
        schedule: NSManagedObjectContext.EncoreData13::ScheduledTaskType,
        _ block: @escaping () throws -> T
    ) async throws -> T {
        switch schedule {
        case .immediate:
            var result: Result<T, Error>?
            let legacy: (@escaping () -> Void) -> Void = self.performAndWait
            legacy {
                result = Result { try block() }
            }
            return try result!.get()
        case .enqueued:
            return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, Error>) in
                self.perform {
                    continuation.resume(with: Result { try block() })
                }
            }
        }
    }
}
