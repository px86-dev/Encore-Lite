// Vision Swift overlay property missing on iOS 13.1.
// Module EncoreVision13, module-abi-name Vision.
// Uses extension NSObject so `self` uses Swift's instance-method convention (x20).
import Foundation

extension NSObject {
    public var _encoreVNContourNormalizedPoints: [SIMD2<Float>] {
        @_silgen_name("$sSo9VNContourC6VisionE16normalizedPointsSays5SIMD2VySfGGvg")
        get { [] }
    }
}
