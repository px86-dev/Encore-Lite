// CAFrameRateRange's Swift initializer, absent from iOS 13's libswiftQuartzCore.
// Module EncoreQuartzCore13, module-abi-name QuartzCore.
import QuartzCore

@available(iOS 15.0, *)
extension CAFrameRateRange {
    public init(minimum: Float, maximum: Float, preferred: Float?) {
        var range = CAFrameRateRange()
        range.minimum = minimum
        range.maximum = maximum
        range.preferred = preferred ?? 0
        self = range
    }
}
