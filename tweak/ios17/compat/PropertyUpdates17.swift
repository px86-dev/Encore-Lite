import Foundation
import Observation

// Observation's change handler is one-shot and runs before the write.
// Queue invalidation so the next pass sees the value after the mutation.
@_cdecl("encoreObserveProperties17")
public func encoreObserveProperties17(_ apply: @convention(block) () -> Void,
                                      _ changed: @escaping @convention(block) () -> Void) {
    withObservationTracking {
        apply()
    } onChange: {
        DispatchQueue.main.async { changed() }
    }
}
