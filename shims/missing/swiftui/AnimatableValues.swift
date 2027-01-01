// Several values that animate together, however many (iOS 26). What @Animatable makes of a view's properties (Claude Duet).
import SwiftUI

@frozen public struct AnimatableValues<each Value: VectorArithmetic>: VectorArithmetic {
    public var value: (repeat each Value)
    public init(_ value: repeat each Value) { self.value = (repeat each value) }
    public static var zero: Self { Self(repeat (each Value).zero) }
    public static func += (a: inout Self, b: Self) { a = Self(repeat each a.value + each b.value) }
    public static func -= (a: inout Self, b: Self) { a = Self(repeat each a.value - each b.value) }
    public static func + (a: Self, b: Self) -> Self { Self(repeat each a.value + each b.value) }
    public static func - (a: Self, b: Self) -> Self { Self(repeat each a.value - each b.value) }
    public mutating func scale(by factor: Double) {
        func scaled<V: VectorArithmetic>(_ v: V) -> V { var v = v; v.scale(by: factor); return v }
        value = (repeat scaled(each value))
    }
    public var magnitudeSquared: Double {
        var sum = 0.0
        repeat (sum += (each value).magnitudeSquared)
        return sum
    }
    public static func == (a: Self, b: Self) -> Bool {
        var same = true
        repeat (same = same && each a.value == each b.value)
        return same
    }
}
