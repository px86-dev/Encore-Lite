import Foundation
@main struct NotificationsCheck {
    static func main() async {
        let center = NotificationCenter()
        let sender = NSObject()
        let name = Notification.Name("encore.test")
        let stream = center.Encore13::notifications(named: name, object: sender)
        let iterator = stream.makeAsyncIterator()
        center.post(name: name, object: NSObject())
        center.post(name: name, object: sender, userInfo: ["ordinal": 1])
        center.post(name: name, object: sender, userInfo: ["ordinal": 2])
        for i in 1...2 {
            let item = await iterator.next()
            precondition(item?.userInfo?["ordinal"] as? Int == i)
        }
        let task = Task {
            let it = stream.makeAsyncIterator()
            return await it.next() == nil
        }
        try? await Task.sleep(nanoseconds: 10_000_000)
        task.cancel()
        let ended = await task.value
        precondition(ended)
        print("notification filtering, order and cancellation passed")
    }
}
