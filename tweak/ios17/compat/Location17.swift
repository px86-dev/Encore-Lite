// Why there is no location, as iOS 18 tells it with each update and event; iOS 17 is asked for its state instead.
// Module CoreLocation (module-abi-name).
import CoreLocation
import Foundation

private final class Now: NSObject, CLLocationManagerDelegate, @unchecked Sendable {
    static let shared = Now()

    private let lock = NSLock()
    private let servicesQueue = DispatchQueue(label: "encore.location17.services", qos: .utility)
    private var manager: CLLocationManager?
    private var managerRequested = false
    private var cachedStatus: CLAuthorizationStatus?
    private var cachedLimited = false
    private var cachedServicesEnabled = true
    private var servicesCheckedAt: TimeInterval = 0
    private var servicesRefreshInFlight = false

    private override init() {
        super.init()
        ensureManager()
        refreshServicesAsync()
    }

    private func ensureManager() {
        if Thread.isMainThread {
            installManagerOnMain()
            return
        }
        lock.lock()
        let shouldDispatch = manager == nil && !managerRequested
        if shouldDispatch { managerRequested = true }
        lock.unlock()
        if shouldDispatch {
            DispatchQueue.main.async { self.installManagerOnMain() }
        }
    }

    private func installManagerOnMain() {
        lock.lock()
        let alreadyInstalled = manager != nil
        lock.unlock()
        if alreadyInstalled { return }

        let created = CLLocationManager()
        created.delegate = self
        let currentStatus = created.authorizationStatus
        let currentLimited = created.accuracyAuthorization == .reducedAccuracy

        lock.lock()
        if manager == nil {
            manager = created
            cachedStatus = currentStatus
            cachedLimited = currentLimited
        }
        lock.unlock()
    }

    @objc func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let currentStatus = manager.authorizationStatus
        let currentLimited = manager.accuracyAuthorization == .reducedAccuracy
        lock.lock()
        cachedStatus = currentStatus
        cachedLimited = currentLimited
        lock.unlock()
        refreshServicesAsync()
    }

    var status: CLAuthorizationStatus {
        ensureManager()
        if Thread.isMainThread {
            lock.lock()
            let current = manager
            lock.unlock()
            if let current {
                let live = current.authorizationStatus
                lock.lock()
                cachedStatus = live
                lock.unlock()
                return live
            }
        }
        lock.lock()
        let cached = cachedStatus
        lock.unlock()
        return cached ?? CLLocationManager.authorizationStatus()
    }

    var limited: Bool {
        ensureManager()
        if Thread.isMainThread {
            lock.lock()
            let current = manager
            lock.unlock()
            if let current {
                let live = current.accuracyAuthorization == .reducedAccuracy
                lock.lock()
                cachedLimited = live
                lock.unlock()
                return live
            }
        }
        lock.lock()
        let cached = cachedLimited
        lock.unlock()
        return cached
    }

    var servicesEnabled: Bool {
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        let cached = cachedServicesEnabled
        let fresh = servicesCheckedAt > 0 && (now - servicesCheckedAt) < 1.0
        lock.unlock()
        if fresh { return cached }
        if Thread.isMainThread {
            refreshServicesAsync()
            return cached
        }
        let enabled = CLLocationManager.locationServicesEnabled()
        let checkedAt = ProcessInfo.processInfo.systemUptime
        lock.lock()
        cachedServicesEnabled = enabled
        servicesCheckedAt = checkedAt
        lock.unlock()
        return enabled
    }

    private func refreshServicesAsync() {
        lock.lock()
        if servicesRefreshInFlight {
            lock.unlock()
            return
        }
        servicesRefreshInFlight = true
        lock.unlock()
        servicesQueue.async {
            let enabled = CLLocationManager.locationServicesEnabled()
            let checkedAt = ProcessInfo.processInfo.systemUptime
            self.lock.lock()
            self.cachedServicesEnabled = enabled
            self.servicesCheckedAt = checkedAt
            self.servicesRefreshInFlight = false
            self.lock.unlock()
        }
    }
}
extension CLLocationUpdate {
    public var accuracyLimited: Bool { Now.shared.limited }
    public var authorizationDenied: Bool { Now.shared.status == .denied }
    public var authorizationDeniedGlobally: Bool { !Now.shared.servicesEnabled }
    public var authorizationRestricted: Bool { Now.shared.status == .restricted }
    public var authorizationRequestInProgress: Bool { Now.shared.status == .notDetermined }
    public var insufficientlyInUse: Bool { false }
    public var locationUnavailable: Bool { location == nil }
    public var serviceSessionRequired: Bool { false }
    public var stationary: Bool { isStationary }
}
extension CLMonitor.Event {
    public var accuracyLimited: Bool { Now.shared.limited }
    public var authorizationDenied: Bool { Now.shared.status == .denied }
    public var authorizationDeniedGlobally: Bool { !Now.shared.servicesEnabled }
    public var authorizationRestricted: Bool { Now.shared.status == .restricted }
    public var authorizationRequestInProgress: Bool { Now.shared.status == .notDetermined }
    public var insufficientlyInUse: Bool { false }
    public var serviceSessionRequired: Bool { false }
    public var conditionLimitExceeded: Bool { false }
    public var conditionUnsupported: Bool { false }
    public var persistenceUnavailable: Bool { false }
}
