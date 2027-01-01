// SpatialEventGesture (iOS 18): the touches on a view one by one, with their phases (Meniscus, Netflix). Here it is a drag that begins at once and has
// one touch. Which of its values is the last only UIKit's event tells: a drag gives the same value for both.
import SwiftUI
import UIKit

public struct SpatialEventCollection: Collection, Equatable {
    public struct Event: Identifiable, Hashable {
        public struct ID: Hashable { let number: Int }
        public enum Kind: Hashable { case touch, pencil, pointer }
        public enum Phase: Hashable { case active, ended, cancelled }
        public struct InputDevicePose: Hashable {
            public var altitude: Angle, azimuth: Angle
        }
        public var id: ID
        public var timestamp: TimeInterval
        public var kind: Kind
        public var location: CGPoint
        public var phase: Phase
        public var modifierKeys: EventModifiers
        public var inputDevicePose: InputDevicePose?
        public static func == (a: Event, b: Event) -> Bool { a.id == b.id && a.timestamp == b.timestamp && a.location == b.location && a.phase == b.phase && a.kind == b.kind }
        public func hash(into hasher: inout Hasher) { hasher.combine(id); hasher.combine(timestamp) }
    }
    public struct Index: Comparable {
        let base: Int
        public static func < (a: Index, b: Index) -> Bool { a.base < b.base }
    }
    public struct Iterator: IteratorProtocol {
        var rest: ArraySlice<SpatialEventCollection.Event>
        public mutating func next() -> SpatialEventCollection.Event? { rest.popFirst() }
    }
    let events: [Event]
    public subscript(index: Event.ID) -> Event? { events.first { $0.id == index } }
    public func makeIterator() -> Iterator { Iterator(rest: events[...]) }
    public var startIndex: Index { Index(base: 0) }
    public var endIndex: Index { Index(base: events.count) }
    public subscript(position: Index) -> Event { events[position.base] }
    public func index(after i: Index) -> Index { Index(base: i.base + 1) }
}

public struct SpatialEventGesture: Gesture {
    public typealias Value = SpatialEventCollection
    public typealias Body = Never
    public let coordinateSpace: CoordinateSpace
    @available(iOS 17.0, *)
    public init(coordinateSpace: any CoordinateSpaceProtocol = .local) { self.coordinateSpace = coordinateSpace.coordinateSpace }
    public var body: Never { fatalError() }

    fileprivate var drag: _MapGesture<DragGesture, SpatialEventCollection> {
        DragGesture(minimumDistance: 0, coordinateSpace: coordinateSpace).map { value in
            typealias Event = SpatialEventCollection.Event
            // The touch that the drag follows is the one that has been there longest.
            let event = MainActor.assumed { (UIApplication.shared.perform(NSSelectorFromString("_touchesEvent"))?.takeUnretainedValue() as? UIEvent)?.allTouches?.first }
            var phase = Event.Phase.active, kind = Event.Kind.touch, pose: Event.InputDevicePose?
            if let touch = event {
                MainActor.assumed {
                    if touch.phase == .ended { phase = .ended } else if touch.phase == .cancelled { phase = .cancelled }
                    if touch.type == .pencil { (kind, pose) = (.pencil, .init(altitude: .radians(touch.altitudeAngle), azimuth: .radians(touch.azimuthAngle(in: nil)))) }
                    if touch.type == .indirectPointer { kind = .pointer }
                }
            }
            return SpatialEventCollection(events: [Event(id: .init(number: event.map { ObjectIdentifier($0).hashValue } ?? 0), timestamp: value.time.timeIntervalSinceReferenceDate,
                                                         kind: kind, location: value.location, phase: phase, modifierKeys: [], inputDevicePose: pose)])
        }
    }
    public static func _makeGesture(gesture: _GraphValue<SpatialEventGesture>, inputs: _GestureInputs) -> _GestureOutputs<SpatialEventCollection> {
        _MapGesture<DragGesture, SpatialEventCollection>._makeGesture(gesture: gesture[\.drag], inputs: inputs)
    }
}

private extension MainActor {
    /// Gestures are told on the main thread; the compiler does not know it here.
    static func assumed<T>(_ body: @MainActor () -> T) -> T { withoutActuallyEscaping(body) { unsafeBitCast($0, to: (() -> T).self)() } }
}
