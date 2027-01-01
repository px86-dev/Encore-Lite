// A public type of iOS 15's SwiftUI that newer SDKs no longer declare. Only its declaration is used; the type is SwiftUI's.
import SwiftUI

public struct _CircleLayout: _VariadicView_UnaryViewRoot {
    public init(radius: CGFloat) { fatalError() }
    public var radius: CGFloat { fatalError() }
    public typealias Body = Never
}

/// iOS 15 has the type, but not as a shape style; newer SDKs say it is one, and the compiler then leaves out a conformance written for theirs without an error.
@frozen public struct Gradient { public var stops: [SwiftUI.Gradient.Stop] }
