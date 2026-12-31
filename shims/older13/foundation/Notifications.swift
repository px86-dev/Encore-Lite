import Foundation

public extension NotificationCenter {
    final class Notifications: AsyncSequence {
        public typealias Element = Notification

        fileprivate final class Registration {
            private let center: NotificationCenter
            private var token: NSObjectProtocol?

            fileprivate init(center: NotificationCenter) {
                self.center = center
            }

            fileprivate func set(_ token: NSObjectProtocol) {
                self.token = token
            }

            fileprivate func cancel() {
                guard let token = token else { return }
                self.token = nil
                center.removeObserver(token)
            }

            deinit {
                cancel()
            }
        }

        public struct Iterator: AsyncIteratorProtocol {
            public typealias Element = Notification

            // Match Foundation's nonmutating next() calling convention.
            private final class Cursor {
                var base: AsyncStream<Notification>.Iterator
                init(_ base: AsyncStream<Notification>.Iterator) { self.base = base }
            }
            private let cursor: Cursor
            private let registration: Registration

            fileprivate init(_ base: AsyncStream<Notification>.Iterator, _ registration: Registration) {
                self.cursor = Cursor(base)
                self.registration = registration
            }

            public func next() async -> Notification? {
                await cursor.base.next()
            }
        }

        private let center: NotificationCenter
        private let name: Notification.Name
        private let object: AnyObject?

        fileprivate init(center: NotificationCenter, name: Notification.Name, object: AnyObject?) {
            self.center = center
            self.name = name
            self.object = object
        }

        public __consuming func makeAsyncIterator() -> NotificationCenter.Encore13::Notifications.Iterator {
            let center = self.center
            let name = self.name
            let object = self.object
            let registration = Registration(center: center)
            let stream = AsyncStream<Notification> { continuation in
                let token = center.addObserver(forName: name, object: object, queue: nil) { notification in
                    continuation.yield(notification)
                }
                registration.set(token)
                continuation.onTermination = { [weak registration] _ in
                    registration?.cancel()
                }
            }
            return NotificationCenter.Encore13::Notifications.Iterator(stream.makeAsyncIterator(), registration)
        }
    }

    func notifications(named name: Notification.Name, object: AnyObject? = nil) -> NotificationCenter.Encore13::Notifications {
        NotificationCenter.Encore13::Notifications(center: self, name: name, object: object)
    }
}
