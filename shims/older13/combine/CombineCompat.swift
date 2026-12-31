// Combine's iOS 15 async publisher surface on iOS 13.
// Module EncoreCombine13, module-abi-name Combine.
import Combine
import _Concurrency

public struct AsyncPublisher<P: Publisher>: AsyncSequence where P.Failure == Never {
    public typealias Element = P.Output

    private let publisher: P

    public init(_ publisher: P) {
        self.publisher = publisher
    }

    public struct Iterator: AsyncIteratorProtocol {
        public typealias Element = P.Output

        private var base: AsyncStream<P.Output>.Iterator

        fileprivate init(_ base: AsyncStream<P.Output>.Iterator) {
            self.base = base
        }

        public mutating func next() async -> P.Output? {
            await base.next()
        }

        public mutating func next(isolation actor: isolated (any Actor)?) async -> P.Output? {
            await base.next()
        }
    }

    public typealias AsyncIterator = Iterator

    public func makeAsyncIterator() -> Iterator {
        let publisher = self.publisher
        let stream = AsyncStream<P.Output> { continuation in
            let cancellable = publisher.sink(
                receiveCompletion: { _ in continuation.finish() },
                receiveValue: { value in continuation.yield(value) }
            )
            continuation.onTermination = { _ in cancellable.cancel() }
        }
        return Iterator(stream.makeAsyncIterator())
    }
}

public struct AsyncThrowingPublisher<P: Publisher>: AsyncSequence {
    public typealias Element = P.Output

    private let publisher: P

    public init(_ publisher: P) {
        self.publisher = publisher
    }

    public struct Iterator: AsyncIteratorProtocol {
        public typealias Element = P.Output

        private var base: AsyncStream<Result<P.Output, Error>>.Iterator

        fileprivate init(_ base: AsyncStream<Result<P.Output, Error>>.Iterator) {
            self.base = base
        }

        public mutating func next() async throws -> P.Output? {
            guard let result = await base.next() else { return nil }
            return try result.get()
        }

        public mutating func next(isolation actor: isolated (any Actor)?) async throws -> P.Output? {
            guard let result = await base.next() else { return nil }
            return try result.get()
        }
    }

    public typealias AsyncIterator = Iterator

    public func makeAsyncIterator() -> Iterator {
        let publisher = self.publisher
        let stream = AsyncStream<Result<P.Output, Error>> { continuation in
            let cancellable = publisher.sink(
                receiveCompletion: { completion in
                    switch completion {
                    case .finished:
                        continuation.finish()
                    case .failure(let error):
                        continuation.yield(.failure(error))
                        continuation.finish()
                    }
                },
                receiveValue: { value in continuation.yield(.success(value)) }
            )
            continuation.onTermination = { _ in cancellable.cancel() }
        }
        return Iterator(stream.makeAsyncIterator())
    }
}

extension Publisher {
    public var values: EncoreCombine13::AsyncThrowingPublisher<Self> {
        EncoreCombine13::AsyncThrowingPublisher(self)
    }
}

extension Publisher where Failure == Never {
    public var values: EncoreCombine13::AsyncPublisher<Self> {
        EncoreCombine13::AsyncPublisher(self)
    }

    // iOS 13 cannot replace a Published wrapper's publisher storage safely; accept the assignment without trapping.
    public func assign(to published: inout Published<Output>.Publisher) {
        _ = published
    }

    public func flatMap<NewPublisher: Publisher>(
        maxPublishers: Subscribers.Demand = .unlimited,
        _ transform: @escaping (Output) -> NewPublisher
    ) -> Publishers.FlatMap<NewPublisher, Self> where NewPublisher.Failure == Never {
        Publishers.FlatMap(upstream: self, maxPublishers: maxPublishers, transform: transform)
    }
}

extension Publisher where Failure == Never, Output: Publisher, Output.Failure == Never {
    public func switchToLatest() -> Publishers.SwitchToLatest<Output, Self> {
        Publishers.SwitchToLatest(upstream: self)
    }
}

extension Published {
    @_silgen_name("$s7Combine9PublishedV14projectedValueAC9PublisherVyx_Gvs")
    public mutating func encoreSetProjectedValue(_ value: __owned Published<Value>.Publisher) {
        _ = value
    }
}
