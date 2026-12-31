// iOS 14's @AppStorage, @SceneStorage and @StateObject on iOS 13.1.
// Swift 5, module EncoreUI13 with module-abi-name SwiftUI (-enable-library-evolution).
import Combine
import Foundation
import SwiftUI
import UIKit

// MARK: - UserDefaults observation

private final class Encore13StorageBox<Value>: ObservableObject {
    let objectWillChange = ObservableObjectPublisher()

    private let store: UserDefaults
    private let readValue: () -> Value
    private let writeValue: (Value) -> Void
    private var cancellable: AnyCancellable?

    init(store: UserDefaults,
         read: @escaping () -> Value,
         write: @escaping (Value) -> Void) {
        self.store = store
        self.readValue = read
        self.writeValue = write
        cancellable = NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .sink { [weak self] notification in
                guard let self = self else { return }
                if let object = notification.object,
                   (object as AnyObject) !== (self.store as AnyObject) {
                    return
                }
                // ObservableObject changes reach SwiftUI on the main thread.
                if Thread.isMainThread {
                    self.objectWillChange.send()
                } else {
                    DispatchQueue.main.async { [weak self] in
                        self?.objectWillChange.send()
                    }
                }
            }
    }

    deinit {
        cancellable?.cancel()
        cancellable = nil
    }

    var value: Value {
        get { readValue() }
        set { writeValue(newValue) }
    }
}

// MARK: - AppStorage

@propertyWrapper
public struct AppStorage<Value>: DynamicProperty {
    private var observer: ObservedObject<Encore13StorageBox<Value>>

    public var wrappedValue: Value {
        get { observer.wrappedValue.value }
        nonmutating set { observer.wrappedValue.value = newValue }
    }

    public var projectedValue: Binding<Value> {
        observer.projectedValue.value
    }
}

extension AppStorage {
    public init(wrappedValue: Value,
                _ key: String,
                store: UserDefaults? = nil) where Value: RawRepresentable, Value.RawValue == String {
        let defaults = store ?? UserDefaults.standard
        let fallback = wrappedValue
        let box = Encore13StorageBox<Value>(
            store: defaults,
            read: {
                guard let raw = defaults.object(forKey: key) as? String,
                      let value = Value(rawValue: raw) else { return fallback }
                return value
            },
            write: { value in
                defaults.set(value.rawValue, forKey: key)
            }
        )
        observer = ObservedObject(wrappedValue: box)
    }

    public init(wrappedValue: Value,
                _ key: String,
                store: UserDefaults? = nil) where Value: RawRepresentable, Value.RawValue == Int {
        let defaults = store ?? UserDefaults.standard
        let fallback = wrappedValue
        let box = Encore13StorageBox<Value>(
            store: defaults,
            read: {
                guard let number = defaults.object(forKey: key) as? NSNumber,
                      let value = Value(rawValue: number.intValue) else { return fallback }
                return value
            },
            write: { value in
                defaults.set(value.rawValue, forKey: key)
            }
        )
        observer = ObservedObject(wrappedValue: box)
    }
}

extension AppStorage {
    public init<R>(_ key: String,
                   store: UserDefaults? = nil) where Value == R?, R: RawRepresentable, R.RawValue == String {
        let defaults = store ?? UserDefaults.standard
        let box = Encore13StorageBox<Value>(
            store: defaults,
            read: {
                guard let raw = defaults.object(forKey: key) as? String else { return nil }
                return R(rawValue: raw)
            },
            write: { value in
                if let value = value {
                    defaults.set(value.rawValue, forKey: key)
                } else {
                    defaults.removeObject(forKey: key)
                }
            }
        )
        observer = ObservedObject(wrappedValue: box)
    }
}

// MARK: - SceneStorage

private func encore13SceneSessionIdentifier() -> String? {
    let application = UIApplication.shared
    let scenes = application.connectedScenes
    if let scene = scenes.first(where: { $0.activationState == .foregroundActive })
        ?? scenes.first(where: { $0.activationState == .foregroundInactive })
        ?? scenes.first {
        return scene.session.persistentIdentifier
    }
    return application.openSessions.first?.persistentIdentifier
}

private func encore13SceneKey(_ key: String, session: String?) -> String {
    let identifier = session ?? encore13SceneSessionIdentifier() ?? "application"
    return "SwiftUI.SceneStorage.\(identifier).\(key)"
}

@propertyWrapper
public struct SceneStorage<Value>: DynamicProperty {
    private var observer: ObservedObject<Encore13StorageBox<Value>>

    public var wrappedValue: Value {
        get { observer.wrappedValue.value }
        nonmutating set { observer.wrappedValue.value = newValue }
    }

    public var projectedValue: Binding<Value> {
        observer.projectedValue.value
    }
}

extension SceneStorage {
    public init(wrappedValue: Value, _ key: String) where Value: RawRepresentable, Value.RawValue == String {
        let defaults = UserDefaults.standard
        let fallback = wrappedValue
        let session = encore13SceneSessionIdentifier()
        let box = Encore13StorageBox<Value>(
            store: defaults,
            read: {
                let raw = defaults.object(forKey: encore13SceneKey(key, session: session)) as? String
                guard let raw = raw, let value = Value(rawValue: raw) else { return fallback }
                return value
            },
            write: { value in
                defaults.set(value.rawValue, forKey: encore13SceneKey(key, session: session))
            }
        )
        observer = ObservedObject(wrappedValue: box)
    }

    public init(wrappedValue: Value, _ key: String) where Value: RawRepresentable, Value.RawValue == Int {
        let defaults = UserDefaults.standard
        let fallback = wrappedValue
        let session = encore13SceneSessionIdentifier()
        let box = Encore13StorageBox<Value>(
            store: defaults,
            read: {
                let object = defaults.object(forKey: encore13SceneKey(key, session: session))
                guard let number = object as? NSNumber,
                      let value = Value(rawValue: number.intValue) else { return fallback }
                return value
            },
            write: { value in
                defaults.set(value.rawValue, forKey: encore13SceneKey(key, session: session))
            }
        )
        observer = ObservedObject(wrappedValue: box)
    }
}

extension SceneStorage {
    public init<R>(_ key: String) where Value == R?, R: RawRepresentable, R.RawValue == String {
        let defaults = UserDefaults.standard
        let session = encore13SceneSessionIdentifier()
        let box = Encore13StorageBox<Value>(
            store: defaults,
            read: {
                let raw = defaults.object(forKey: encore13SceneKey(key, session: session)) as? String
                guard let raw = raw else { return nil }
                return R(rawValue: raw)
            },
            write: { value in
                let storageKey = encore13SceneKey(key, session: session)
                if let value = value {
                    defaults.set(value.rawValue, forKey: storageKey)
                } else {
                    defaults.removeObject(forKey: storageKey)
                }
            }
        )
        observer = ObservedObject(wrappedValue: box)
    }
}

// MARK: - StateObject

private final class Encore13StateObjectBox<ObjectType: ObservableObject> {
    private var thunk: (() -> ObjectType)?
    private var object: ObjectType?
    private var cancellable: AnyCancellable?
    var invalidate: (() -> Void)?

    init(_ thunk: @escaping () -> ObjectType) {
        self.thunk = thunk
    }

    func get() -> ObjectType {
        if let object = object { return object }
        let made = thunk!()
        thunk = nil
        object = made
        cancellable = made.objectWillChange.sink { [weak self] _ in
            if Thread.isMainThread {
                self?.invalidate?()
            } else {
                DispatchQueue.main.async { [weak self] in
                    self?.invalidate?()
                }
            }
        }
        return made
    }

    deinit {
        cancellable?.cancel()
        cancellable = nil
    }
}

@propertyWrapper
public struct StateObject<ObjectType: ObservableObject>: DynamicProperty {
    private var box: State<Encore13StateObjectBox<ObjectType>>
    private var tick: State<Int>

    public init(wrappedValue thunk: @autoclosure @escaping () -> ObjectType) {
        box = State(wrappedValue: Encore13StateObjectBox(thunk))
        tick = State(wrappedValue: 0)
    }

    public var wrappedValue: ObjectType {
        let storage = box.wrappedValue
        // Register the body as a reader so an object change triggers a refresh.
        _ = tick.wrappedValue
        let invalidation = tick
        storage.invalidate = {
            invalidation.wrappedValue &+= 1
        }
        return storage.get()
    }

    public var projectedValue: ObservedObject<ObjectType>.Wrapper {
        ObservedObject(wrappedValue: wrappedValue).projectedValue
    }
}
