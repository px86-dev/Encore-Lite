import Dispatch
import Foundation

private let finished = DispatchSemaphore(value: 0)

@main struct Check {
    static func main() {
        encoreIOS13AsyncSmoke(nil) { _, status in
            precondition(status == 0)
            finished.signal()
        }
        precondition(finished.wait(timeout: .now() + 5) == .success)
        print("async callback passed")
    }
}
