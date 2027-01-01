// AVAssetExportSession.states(updateInterval:) (iOS 18), from the session's own status and progress.
import AVFoundation

extension AVAssetExportSession {
    public enum State {
        case pending
        case waiting
        case exporting(progress: Progress)
    }

    public func states(updateInterval: TimeInterval = .infinity) -> some AsyncSequence {
        AsyncStream<AVAssetExportSession.EncoreExportStates::State> { [self] continuation in
            let task = Task {
                let progress = Progress(totalUnitCount: 1000), interval = min(max(updateInterval, 0.05), 1)
                while !Task.isCancelled {
                    switch status {
                    case .unknown: continuation.yield(.pending)
                    case .waiting: continuation.yield(.waiting)
                    case .exporting:
                        progress.completedUnitCount = Int64(self.progress * 1000)
                        continuation.yield(.exporting(progress: progress))
                    default: continuation.finish(); return
                    }
                    try? await Task.sleep(nanoseconds: UInt64(interval * 1e9))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

// A property that is loaded already, without waiting (iOS 16.4).
extension AVAsynchronousKeyValueLoading {
    @_silgen_name("$sSo29AVAsynchronousKeyValueLoadingP12AVFoundationE5value2ofqd__AC15AVAsyncPropertyCyxqd__G_tKlF")
    public func encoreLoadedValue<T>(of property: AVAsyncProperty<Self, T>) throws -> T {
        switch status(of: property) {
        case .loaded(let value): return value
        case .failed(let error): throw error
        default: throw NSError(domain: "AVFoundationErrorDomain", code: -11800)        // AVError.unknown; its constant is not linked here
        }
    }
}
