// A gradient as a shape style (iOS 16): `Rectangle().fill(gradient)`, from the top to the bottom. The type _ShapeView<Rectangle, Gradient> does not exist
// without it, and Swift ends the app when it is asked for: ChatGPT's list of chats (issues 258, 260 and 268).
// Written for the declaration in stub/SwiftUI15.swift, see there; it is the same type.
import EncoreSwiftUI15
import SwiftUI

/// A style that iOS 15 draws as one of its own. There every style that can be drawn makes its view itself; with `_apply` alone nothing is shown.
protocol EncoreDrawnStyle: ShapeStyle {
    associatedtype Drawn: ShapeStyle
    var drawn: Drawn { get }
}
extension _ShapeView where Style: EncoreDrawnStyle {
    var encoreDrawn: _ShapeView<Content, Style.Drawn> { _ShapeView<Content, Style.Drawn>(shape: shape, style: style.drawn, fillStyle: fillStyle) }
}
extension EncoreDrawnStyle {
    nonisolated public static func _makeView<S: Shape>(view: _GraphValue<_ShapeView<S, Self>>, inputs: _ViewInputs) -> _ViewOutputs {
        Drawn._makeView(view: view[\.encoreDrawn], inputs: inputs)
    }
    nonisolated public func _apply(to shape: inout _ShapeStyle_Shape) { drawn._apply(to: &shape) }
    nonisolated public static func _apply(to type: inout _ShapeStyle_ShapeType) { Drawn._apply(to: &type) }
}

extension EncoreSwiftUI15.Gradient: ShapeStyle, EncoreDrawnStyle {
    var drawn: LinearGradient { LinearGradient(gradient: unsafeBitCast(self, to: SwiftUI.Gradient.self), startPoint: .top, endPoint: .bottom) }
}
