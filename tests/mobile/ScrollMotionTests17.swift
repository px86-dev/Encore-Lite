import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

@main
enum ScrollMotionTests17 {
    static func main() {
        var motion = ScrollMotion17()
        precondition(motion.sample(.zero, at: 1, finger: nil, idle: true) == nil)
        let velocity = motion.sample(.zero, at: 2, finger: CGPoint(x: -84, y: 112), idle: false)
        precondition(velocity?.x == 84 && velocity?.y == -112)
        let paired = motion.sample(.zero, at: 2.0001, finger: nil, idle: false)
        precondition(paired?.x == velocity?.x && paired?.y == velocity?.y)
        let delta = motion.sample(CGPoint(x: 0, y: -20), at: 2.1001, finger: nil, idle: false)
        precondition(abs((delta?.y ?? 0) + 200) < 0.001)
        precondition(motion.sample(.zero, at: 3, finger: nil, idle: false) == nil)
        precondition(motion.sample(.zero, at: 3.125, finger: nil, idle: true) == nil)
        precondition(motion.sample(CGPoint(x: 200, y: 88), at: 3.25, finger: nil, idle: false) == nil)
        print("Scroll 17 phase velocity OK")
    }
}
