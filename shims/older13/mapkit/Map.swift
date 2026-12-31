// iOS 14's coordinateRegion/mapRect Map and its interaction/tracking types on iOS 13,
// built on MKMapView. Module EncoreMap13 (module-abi-name _MapKit_SwiftUI).
import CoreLocation
import MapKit
import SwiftUI

public struct MapInteractionModes: OptionSet {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let pan = MapInteractionModes(rawValue: 1 << 0)
    public static let zoom = MapInteractionModes(rawValue: 1 << 1)
    public static let rotate = MapInteractionModes(rawValue: 1 << 2)
    public static let pitch = MapInteractionModes(rawValue: 1 << 3)
    public static let all: MapInteractionModes = [.pan, .zoom, .rotate, .pitch]
}

public enum MapUserTrackingMode {
    case none
    case follow
}

extension MapUserTrackingMode: Equatable {}
extension MapUserTrackingMode: Hashable {}

public struct _DefaultMapContent: View {
    public var body: some View {
        EmptyView()
    }
}

public struct Map<Content>: View where Content: View {
    private let mode: EncoreMapMode
    private let interactionModes: MapInteractionModes
    private let showsUserLocation: Bool
    private let userTrackingMode: Binding<MapUserTrackingMode>?
    private let annotationProvider: (() -> [EncoreMapAnnotation])?

    public init(
        coordinateRegion: Binding<MKCoordinateRegion>,
        interactionModes: MapInteractionModes = .all,
        showsUserLocation: Bool = false,
        userTrackingMode: Binding<MapUserTrackingMode>? = nil
    ) where Content == _DefaultMapContent {
        self.init(mode: .region(coordinateRegion), interactionModes: interactionModes,
                  showsUserLocation: showsUserLocation, userTrackingMode: userTrackingMode,
                  annotationProvider: nil)
    }

    public init(
        mapRect: Binding<MKMapRect>,
        interactionModes: MapInteractionModes = .all,
        showsUserLocation: Bool = false,
        userTrackingMode: Binding<MapUserTrackingMode>? = nil
    ) where Content == _DefaultMapContent {
        self.init(mode: .rect(mapRect), interactionModes: interactionModes,
                  showsUserLocation: showsUserLocation, userTrackingMode: userTrackingMode,
                  annotationProvider: nil)
    }

    init(
        mode: EncoreMapMode,
        interactionModes: MapInteractionModes,
        showsUserLocation: Bool,
        userTrackingMode: Binding<MapUserTrackingMode>?,
        annotationProvider: (() -> [EncoreMapAnnotation])?
    ) {
        self.mode = mode
        self.interactionModes = interactionModes
        self.showsUserLocation = showsUserLocation
        self.userTrackingMode = userTrackingMode
        self.annotationProvider = annotationProvider
    }

    public var body: some View {
        EncoreMapRepresentable(
            mode: mode,
            interactionModes: interactionModes,
            showsUserLocation: showsUserLocation,
            userTrackingMode: userTrackingMode,
            annotationProvider: annotationProvider
        )
    }
}

enum EncoreMapMode {
    case region(Binding<MKCoordinateRegion>)
    case rect(Binding<MKMapRect>)
}

private struct EncoreMapRepresentable: UIViewRepresentable {
    let mode: EncoreMapMode
    let interactionModes: MapInteractionModes
    let showsUserLocation: Bool
    let userTrackingMode: Binding<MapUserTrackingMode>?
    let annotationProvider: (() -> [EncoreMapAnnotation])?

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> MKMapView {
        // A region needs a size to fit in before SwiftUI lays the view out.
        let map = MKMapView(frame: UIScreen.main.bounds)
        map.delegate = context.coordinator
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        map.isScrollEnabled = interactionModes.contains(.pan)
        map.isZoomEnabled = interactionModes.contains(.zoom)

        map.isRotateEnabled = interactionModes.contains(.rotate)
        map.isPitchEnabled = interactionModes.contains(.pitch)
        let authorized = encoreLocationAuthorized()
        map.showsUserLocation = showsUserLocation && authorized

        switch mode {
        case .region(let binding):
            coordinator.apply(region: binding.wrappedValue, to: map)
        case .rect(let binding):
            coordinator.apply(rect: binding.wrappedValue, to: map)
        }
        coordinator.apply(userTrackingMode: userTrackingMode, authorized: authorized, to: map)
        coordinator.applyAnnotations(to: map)
    }

    static func dismantleUIView(_ map: MKMapView, coordinator: Coordinator) {
        map.delegate = nil
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var parent: EncoreMapRepresentable
        private var applying = false
        private var lastRegion: MKCoordinateRegion?
        private var lastRequestedRegion: MKCoordinateRegion?
        private var lastRect: MKMapRect?
        private var lastRequestedRect: MKMapRect?

        init(_ parent: EncoreMapRepresentable) {
            self.parent = parent
        }

        func apply(region: MKCoordinateRegion, to map: MKMapView) {
            guard CLLocationCoordinate2DIsValid(region.center),
                  region.span.latitudeDelta.isFinite, region.span.longitudeDelta.isFinite,
                  region.span.latitudeDelta > 0,
                  region.span.longitudeDelta > 0 else { return }
            if let last = lastRequestedRegion, encoreRegionsEqual(last, region) { return }
            if let last = lastRegion, encoreRegionsEqual(last, region) { return }
            lastRequestedRegion = region
            applying = true
            map.setRegion(region, animated: false)
            lastRegion = map.region
            applying = false
        }

        func apply(rect: MKMapRect, to map: MKMapView) {
            guard !rect.isNull, rect.origin.x.isFinite, rect.origin.y.isFinite,
                  rect.width.isFinite, rect.height.isFinite, rect.width > 0, rect.height > 0 else { return }
            if let last = lastRequestedRect, encoreRectsEqual(last, rect) { return }
            if let last = lastRect, encoreRectsEqual(last, rect) { return }
            lastRequestedRect = rect
            applying = true
            map.setVisibleMapRect(rect, animated: false)
            lastRect = map.visibleMapRect
            applying = false
        }

        func apply(userTrackingMode binding: Binding<MapUserTrackingMode>?, authorized: Bool, to map: MKMapView) {
            let desired: MKUserTrackingMode
            if authorized, let binding, binding.wrappedValue == .follow {
                desired = .follow
            } else {
                desired = .none
            }
            guard map.userTrackingMode != desired else { return }
            applying = true
            map.setUserTrackingMode(desired, animated: false)
            applying = false
        }

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            guard !applying, mapView.window != nil else { return }
            switch parent.mode {
            case .region(let binding):
                guard let last = lastRegion else { return }
                let region = mapView.region
                guard !encoreRegionsEqual(last, region) else { return }
                lastRegion = region
                lastRequestedRegion = region
                if !encoreRegionsEqual(binding.wrappedValue, region) {
                    binding.wrappedValue = region
                }
            case .rect(let binding):
                guard let last = lastRect else { return }
                let rect = mapView.visibleMapRect
                guard !encoreRectsEqual(last, rect) else { return }
                lastRect = rect
                lastRequestedRect = rect
                if !encoreRectsEqual(binding.wrappedValue, rect) {
                    binding.wrappedValue = rect
                }
            }
        }

        func mapView(_ mapView: MKMapView, didChange mode: MKUserTrackingMode, animated: Bool) {
            guard !applying, encoreLocationAuthorized() else { return }
            let next: MapUserTrackingMode = (mode == .follow || mode == .followWithHeading) ? .follow : .none
            guard let binding = parent.userTrackingMode, binding.wrappedValue != next else { return }
            binding.wrappedValue = next
        }

        func applyAnnotations(to map: MKMapView) {
            let wanted = parent.annotationProvider?() ?? []
            let existing = map.annotations.compactMap { $0 as? EncoreAnnotationPoint }
            if existing.count != wanted.count {
                if !existing.isEmpty { map.removeAnnotations(existing) }
                for item in wanted { map.addAnnotation(EncoreAnnotationPoint(item)) }
                return
            }
            for (point, item) in zip(existing, wanted) {
                point.item = item
                if point.coordinate.latitude != item.coordinate.latitude
                    || point.coordinate.longitude != item.coordinate.longitude {
                    point.coordinate = item.coordinate
                }
                if let view = map.view(for: point) as? EncoreHostedAnnotationView,
                   case .view(let content) = item.kind {
                    view.show(content, anchorPoint: item.anchorPoint)
                }
            }
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard let point = annotation as? EncoreAnnotationPoint else { return nil }
            switch point.item.kind {
            case .pin:
                let identifier = "encore.pin"
                let view = (mapView.dequeueReusableAnnotationView(withIdentifier: identifier) as? MKPinAnnotationView)
                    ?? MKPinAnnotationView(annotation: point, reuseIdentifier: identifier)
                view.annotation = point
                if let tint = encoreAnnotationColor(point.item.tint) { view.pinTintColor = tint }
                return view
            case .marker:
                let identifier = "encore.marker"
                let view = (mapView.dequeueReusableAnnotationView(withIdentifier: identifier) as? MKMarkerAnnotationView)
                    ?? MKMarkerAnnotationView(annotation: point, reuseIdentifier: identifier)
                view.annotation = point
                view.markerTintColor = encoreAnnotationColor(point.item.tint)
                view.titleVisibility = .adaptive
                return view
            case .view(let content):
                let identifier = "encore.view"
                let view = (mapView.dequeueReusableAnnotationView(withIdentifier: identifier) as? EncoreHostedAnnotationView)
                    ?? EncoreHostedAnnotationView(annotation: point, reuseIdentifier: identifier)
                view.annotation = point
                view.show(content, anchorPoint: point.item.anchorPoint)
                return view
            }
        }
    }
}

// Only checks the app's current authorization; never requests permission or starts location updates.
private func encoreLocationAuthorized() -> Bool {
    let status = CLLocationManager.authorizationStatus()
    return status == .authorizedAlways || status == .authorizedWhenInUse
}

private func encoreRegionsEqual(_ a: MKCoordinateRegion, _ b: MKCoordinateRegion) -> Bool {
    let tolerance = 1e-7
    return abs(a.center.latitude - b.center.latitude) <= tolerance
        && abs(a.center.longitude - b.center.longitude) <= tolerance
        && abs(a.span.latitudeDelta - b.span.latitudeDelta) <= tolerance
        && abs(a.span.longitudeDelta - b.span.longitudeDelta) <= tolerance
}

private func encoreRectsEqual(_ a: MKMapRect, _ b: MKMapRect) -> Bool {
    let tolerance = 1e-3
    return abs(a.origin.x - b.origin.x) <= tolerance
        && abs(a.origin.y - b.origin.y) <= tolerance
        && abs(a.width - b.width) <= tolerance
        && abs(a.height - b.height) <= tolerance
}
