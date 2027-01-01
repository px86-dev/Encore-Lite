// iOS 17/18 CoreLocation Swift types on iOS 16's CLLocationManager: CLLocationUpdate.liveUpdates,
// CLServiceSession and CLBackgroundActivitySession. Apps built for iOS 18 use them without an availability check.
// Module name CoreLocationSeam, ABI name CoreLocation, so the mangled names match what the apps import. The
// declarations follow Apple's CoreLocation.swiftinterface; CoreLocation itself comes in through the bridging header.
import Foundation

public final class CLBackgroundActivitySession: @unchecked Sendable {
    public init() {}
    // iOS 16 keeps delivering in the background through the app's own location background mode.
    public func invalidate() {}
}

public final class CLServiceSession: @unchecked Sendable {
    public enum AuthorizationRequirement { case none, whenInUse, always }
    private var session: LocationAuthorization?
    public let diagnostics: Diagnostics

    public init(authorization: AuthorizationRequirement) {
        diagnostics = Diagnostics(authorization, precise: false)
        request(authorization, purpose: nil)
    }
    public init(authorization: AuthorizationRequirement, fullAccuracyPurposeKey: String) {
        diagnostics = Diagnostics(authorization, precise: true)
        request(authorization, purpose: fullAccuracyPurposeKey)
    }

    /// What stands in the way of the session's requirement.
    public struct Diagnostic: Sendable {
        public internal(set) var authorizationDenied = false
        public internal(set) var authorizationDeniedGlobally = false
        public internal(set) var authorizationRestricted = false
        public internal(set) var insufficientlyInUse = false
        public internal(set) var fullAccuracyDenied = false
        public internal(set) var alwaysAuthorizationDenied = false
        public internal(set) var serviceSessionRequired = false
        public internal(set) var authorizationRequestInProgress = false
    }
    /// One for the state now and one for each change (Wheelz asks for them right after signing in, issue 267).
    public final class Diagnostics: AsyncSequence, Sendable {
        public typealias Element = Diagnostic
        let requirement: AuthorizationRequirement, precise: Bool
        init(_ requirement: AuthorizationRequirement, precise: Bool) { (self.requirement, self.precise) = (requirement, precise) }
        public struct Iterator: AsyncIteratorProtocol {
            var base: AsyncStream<Diagnostic>.Iterator
            public mutating func next() async throws -> Diagnostic? { await base.next() }
        }
        public typealias AsyncIterator = Iterator
        public func makeAsyncIterator() -> Iterator {
            let stream = AsyncStream<Diagnostic>(bufferingPolicy: .bufferingNewest(1)) { continuation in
                let source = DiagnosticSource(requirement, precise, continuation)
                continuation.onTermination = { _ in source.stop() }
                source.start()
            }
            return Iterator(base: stream.makeAsyncIterator())
        }
    }
    public func invalidate() {
        DispatchQueue.main.async { self.session = nil }
    }

    private func request(_ authorization: AuthorizationRequirement, purpose: String?) {
        guard authorization != .none || purpose != nil else { return }
        DispatchQueue.main.async {
            self.session = LocationAuthorization(authorization, purpose: purpose)
        }
    }
}

private func hasPurpose(_ value: Any?) -> Bool {
    guard let text = value as? String else { return false }
    return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
}

private var hasWhenInUsePurpose: Bool {
    hasPurpose(Bundle.main.object(forInfoDictionaryKey: "NSLocationWhenInUseUsageDescription"))
}

private func authorized(_ manager: CLLocationManager) -> Bool {
    manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways
}

// Core Location ignores requests without the corresponding purpose strings.
// Wait for basic authorization before asking for temporary precision, once per session.
private final class LocationAuthorization: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var pendingPurpose: String?

    init(_ requirement: CLServiceSession.AuthorizationRequirement, purpose: String?) {
        super.init()
        if let purpose, hasPurpose(purpose),
           let descriptions = Bundle.main.object(forInfoDictionaryKey: "NSLocationTemporaryUsageDescriptionDictionary") as? [String: Any],
           hasPurpose(descriptions[purpose]) {
            pendingPurpose = purpose
        }
        manager.delegate = self
        switch requirement {
        case .whenInUse where manager.authorizationStatus == .notDetermined && hasWhenInUsePurpose:
            manager.requestWhenInUseAuthorization()
        case .always where manager.authorizationStatus == .notDetermined || manager.authorizationStatus == .authorizedWhenInUse:
            if hasWhenInUsePurpose && hasPurpose(Bundle.main.object(forInfoDictionaryKey: "NSLocationAlwaysAndWhenInUseUsageDescription")) {
                manager.requestAlwaysAuthorization()
            }
        default: break
        }
        locationManagerDidChangeAuthorization(manager)
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard let purpose = pendingPurpose, authorized(manager) else { return }
        pendingPurpose = nil
        if manager.accuracyAuthorization == .reducedAccuracy {
            manager.requestTemporaryFullAccuracyAuthorization(withPurposeKey: purpose)
        }
    }
}

/// Tells the state of the permission, on the main thread, where a manager's delegate is called.
private final class DiagnosticSource: NSObject, CLLocationManagerDelegate, @unchecked Sendable {
    private let requirement: CLServiceSession.AuthorizationRequirement, precise: Bool
    private let continuation: AsyncStream<CLServiceSession.Diagnostic>.Continuation
    private var manager: CLLocationManager?

    init(_ requirement: CLServiceSession.AuthorizationRequirement, _ precise: Bool, _ continuation: AsyncStream<CLServiceSession.Diagnostic>.Continuation) {
        (self.requirement, self.precise, self.continuation) = (requirement, precise, continuation)
    }
    func start() {
        DispatchQueue.main.async {
            let manager = CLLocationManager()
            self.manager = manager
            manager.delegate = self             // the delegate hears of the state right away
        }
    }
    func stop() {
        DispatchQueue.main.async { self.manager?.delegate = nil; self.manager = nil }
    }
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        var found = CLServiceSession.Diagnostic()
        switch manager.authorizationStatus {
        case .notDetermined: found.authorizationRequestInProgress = requirement != .none
        case .restricted: found.authorizationRestricted = true
        case .denied: found.authorizationDenied = true
        case .authorizedWhenInUse: found.alwaysAuthorizationDenied = requirement == .always
        default: break
        }
        found.fullAccuracyDenied = precise && authorized(manager) && manager.accuracyAuthorization == .reducedAccuracy
        let continuation = self.continuation
        DispatchQueue.global().async {          // asking takes a while; not on the main thread
            if found.authorizationDenied { found.authorizationDeniedGlobally = !CLLocationManager.locationServicesEnabled() }
            continuation.yield(found)
        }
    }
}

public struct CLLocationUpdate: @unchecked Sendable {
    public enum LiveConfiguration: Sendable { case `default`, automotiveNavigation, otherNavigation, fitness, airborne }

    public var location: CLLocation?
    public var accuracyLimited: Bool
    public var authorizationDenied: Bool
    public var authorizationDeniedGlobally: Bool
    public var authorizationRestricted: Bool
    public var authorizationRequestInProgress: Bool
    public var serviceSessionRequired: Bool { false }
    public var insufficientlyInUse: Bool { false }
    public var locationUnavailable: Bool { location == nil && !authorizationDenied && !authorizationRestricted }
    /// Not moving; iOS 16 tells the speed only.
    public var stationary: Bool { location.map { $0.speed >= 0 && $0.speed < 0.1 } ?? false }
    public var isStationary: Bool { stationary }

    public struct Updates: AsyncSequence, Sendable {
        public typealias Element = CLLocationUpdate
        let configuration: LiveConfiguration
        public struct Iterator: AsyncIteratorProtocol {
            var base: AsyncStream<CLLocationUpdate>.Iterator
            public mutating func next() async throws -> CLLocationUpdate? { await base.next() }
        }
        public typealias AsyncIterator = Iterator
        public func makeAsyncIterator() -> Iterator {
            let configuration = self.configuration
            let stream = AsyncStream<CLLocationUpdate>(bufferingPolicy: .bufferingNewest(1)) { continuation in
                let source = LocationSource(configuration, continuation)
                continuation.onTermination = { _ in source.stop() }
                source.start()
            }
            return Iterator(base: stream.makeAsyncIterator())
        }
    }

    public static func liveUpdates(_ configuration: LiveConfiguration = .default) -> Updates {
        Updates(configuration: configuration)
    }
}

/// One CLLocationManager per iteration, created and driven on the main thread (where its delegate is called).
private final class LocationSource: NSObject, CLLocationManagerDelegate, @unchecked Sendable {
    private let configuration: CLLocationUpdate.LiveConfiguration
    private let continuation: AsyncStream<CLLocationUpdate>.Continuation
    private var manager: CLLocationManager?
    private var stopped = false
    private var updating = false

    init(_ configuration: CLLocationUpdate.LiveConfiguration, _ continuation: AsyncStream<CLLocationUpdate>.Continuation) {
        self.configuration = configuration
        self.continuation = continuation
    }

    func start() {
        DispatchQueue.main.async {
            guard !self.stopped else { return }
            let manager = CLLocationManager()
            self.manager = manager
            switch self.configuration {
            case .automotiveNavigation: manager.activityType = .automotiveNavigation
            case .otherNavigation: manager.activityType = .otherNavigation
            case .fitness: manager.activityType = .fitness
            case .airborne: manager.activityType = .airborne
            case .default: break
            }
            if manager.authorizationStatus == .notDetermined && !hasWhenInUsePurpose {
                self.send(manager, nil, missingPurpose: true)
                self.continuation.finish()
                return
            }
            manager.delegate = self
            if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
            self.locationManagerDidChangeAuthorization(manager)
        }
    }

    func stop() {
        DispatchQueue.main.async {
            self.stopped = true
            self.manager?.delegate = nil
            if self.updating { self.manager?.stopUpdatingLocation() }
            self.manager = nil
        }
    }

    private func send(_ manager: CLLocationManager, _ location: CLLocation?, missingPurpose: Bool = false) {
        guard manager === self.manager, !stopped else { return }
        let status = manager.authorizationStatus
        continuation.yield(CLLocationUpdate(location: location, accuracyLimited: manager.accuracyAuthorization == .reducedAccuracy,
                                            authorizationDenied: missingPurpose || status == .denied, authorizationDeniedGlobally: false,
                                            authorizationRestricted: status == .restricted,
                                            authorizationRequestInProgress: !missingPurpose && status == .notDetermined))
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard updating && authorized(manager) else { return }
        send(manager, locations.last)
    }
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard manager === self.manager, !stopped else { return }
        let allowed = authorized(manager)
        if updating != allowed {
            updating = allowed
            if allowed { manager.startUpdatingLocation() } else { manager.stopUpdatingLocation() }
        }
        send(manager, nil)
    }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) { send(manager, nil) }
}
