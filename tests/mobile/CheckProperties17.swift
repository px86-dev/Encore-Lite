import Observation
import Foundation

@_silgen_name("testProperties17")
private func testProperties17()

@Observable private final class Model17 {
    var mode = 0
}

@main struct CheckProperties17 {
    static func main() {
        testProperties17()
        let model = Model17()
        var changes = 0
        encoreObserveProperties17({ _ = model.mode }, { changes += 1 })
        model.mode = 1
        model.mode = 2
        let timeout = Date().addingTimeInterval(2)
        while changes == 0 && Date() < timeout {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        precondition(changes == 1 && model.mode == 2)
        print("Verified property update ordering, coalescing, reentry and Observation")
    }
}
