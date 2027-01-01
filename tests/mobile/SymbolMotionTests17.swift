import Foundation
@main struct MotionChecks {
    static func main() {
        func frames(_ motion: EncoreMotion17, _ rtl: Bool = false) -> [EncoreMotion17.Channel] {
            motion.channels(side: 32, rtl: rtl)
        }
        precondition(frames(.rotate(clockwise: true))[0].values == [0, 2 * Double.pi])
        precondition(frames(.rotate(clockwise: false))[0].values == [0, -2 * Double.pi])
        precondition(frames(.wiggle(.forward)) == frames(.wiggle(.right)))
        precondition(frames(.wiggle(.forward), true) == frames(.wiggle(.left)))
        precondition(frames(.breathe(pulse: true)).count == 2)
        for channel in frames(.wiggle(.angle(.infinity))) + frames(.breathe(pulse: false)) {
            precondition(channel.values.first == 0 && channel.values.last == 0)
            precondition(channel.values.allSatisfy(\.isFinite))
        }
        print("Symbol direction, repeat endpoints, pulse and RTL verified")
    }
}
