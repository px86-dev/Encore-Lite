// iOS 14's annotation-based Map API on iOS 13. Compiled with Map.swift as
// EncoreMap13 (module-abi-name _MapKit_SwiftUI).
import CoreLocation
import MapKit
import SwiftUI

public protocol MapAnnotationProtocol {
    var _annotationData: _MapAnnotationData { get }
}

public struct _MapAnnotationData {
    enum Kind {
        case view(AnyView)
        case pin
        case marker
    }

    let kind: Kind
    let coordinate: CLLocationCoordinate2D
    let anchorPoint: CGPoint
    let tint: Color?
}

public struct MapAnnotation<Content>: MapAnnotationProtocol where Content: View {
    let coordinate: CLLocationCoordinate2D
    let anchorPoint: CGPoint
    let content: Content

    public init(coordinate: CLLocationCoordinate2D, anchorPoint: CGPoint = CGPoint(x: 0.5, y: 0.5),
                @ViewBuilder content: () -> Content) {
        self.coordinate = coordinate
        self.anchorPoint = anchorPoint
        self.content = content()
    }

    public var _annotationData: _MapAnnotationData {
        _MapAnnotationData(kind: .view(AnyView(content)), coordinate: coordinate,
                           anchorPoint: anchorPoint, tint: nil)
    }
}

public struct MapPin: MapAnnotationProtocol {
    let coordinate: CLLocationCoordinate2D
    let tint: Color?

    public init(coordinate: CLLocationCoordinate2D, tint: Color? = nil) {
        self.coordinate = coordinate
        self.tint = tint
    }

    public var _annotationData: _MapAnnotationData {
        _MapAnnotationData(kind: .pin, coordinate: coordinate, anchorPoint: .zero, tint: tint)
    }
}

public struct MapMarker: MapAnnotationProtocol {
    let coordinate: CLLocationCoordinate2D
    let tint: Color?

    public init(coordinate: CLLocationCoordinate2D, tint: Color? = nil) {
        self.coordinate = coordinate
        self.tint = tint
    }

    public var _annotationData: _MapAnnotationData {
        _MapAnnotationData(kind: .marker, coordinate: coordinate, anchorPoint: .zero, tint: tint)
    }
}

public struct _DefaultAnnotatedMapContent<Items>: View
    where Items: RandomAccessCollection, Items.Element: Identifiable {
    let items: Items
    let content: (Items.Element) -> any MapAnnotationProtocol

    init(items: Items, content: @escaping (Items.Element) -> any MapAnnotationProtocol) {
        self.items = items
        self.content = content
    }

    public var body: some View {
        EmptyView()
    }

    var encoreAnnotations: [EncoreMapAnnotation] {
        items.map { element in
            let data = content(element)._annotationData
            return EncoreMapAnnotation(coordinate: data.coordinate, anchorPoint: data.anchorPoint,
                                       kind: data.kind, tint: data.tint)
        }
    }
}

extension Map {
    public init<Items, Annotation>(
        coordinateRegion: Binding<MKCoordinateRegion>,
        interactionModes: MapInteractionModes = .all,
        showsUserLocation: Bool = false,
        userTrackingMode: Binding<MapUserTrackingMode>? = nil,
        annotationItems: Items,
        annotationContent: @escaping (Items.Element) -> Annotation
    ) where Content == _DefaultAnnotatedMapContent<Items>,
            Items: RandomAccessCollection,
            Annotation: MapAnnotationProtocol,
            Items.Element: Identifiable {
        let model = _DefaultAnnotatedMapContent(items: annotationItems) { annotationContent($0) }
        self.init(mode: .region(coordinateRegion), interactionModes: interactionModes,
                  showsUserLocation: showsUserLocation, userTrackingMode: userTrackingMode,
                  annotationProvider: { model.encoreAnnotations })
    }

    public init<Items, Annotation>(
        mapRect: Binding<MKMapRect>,
        interactionModes: MapInteractionModes = .all,
        showsUserLocation: Bool = false,
        userTrackingMode: Binding<MapUserTrackingMode>? = nil,
        annotationItems: Items,
        annotationContent: @escaping (Items.Element) -> Annotation
    ) where Content == _DefaultAnnotatedMapContent<Items>,
            Items: RandomAccessCollection,
            Annotation: MapAnnotationProtocol,
            Items.Element: Identifiable {
        let model = _DefaultAnnotatedMapContent(items: annotationItems) { annotationContent($0) }
        self.init(mode: .rect(mapRect), interactionModes: interactionModes,
                  showsUserLocation: showsUserLocation, userTrackingMode: userTrackingMode,
                  annotationProvider: { model.encoreAnnotations })
    }
}

struct EncoreMapAnnotation {
    let coordinate: CLLocationCoordinate2D
    let anchorPoint: CGPoint
    let kind: _MapAnnotationData.Kind
    let tint: Color?
}

final class EncoreAnnotationPoint: MKPointAnnotation {
    var item: EncoreMapAnnotation

    init(_ item: EncoreMapAnnotation) {
        self.item = item
        super.init()
        coordinate = item.coordinate
    }
}

final class EncoreHostedAnnotationView: MKAnnotationView {
    private let host = UIHostingController(rootView: AnyView(EmptyView()))

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        host.view.backgroundColor = .clear
        addSubview(host.view)
    }

    required init?(coder: NSCoder) {
        nil
    }

    func show(_ view: AnyView, anchorPoint: CGPoint) {
        host.rootView = view
        let size = host.sizeThatFits(in: CGSize(width: 1000, height: 1000))
        frame.size = size
        host.view.frame = CGRect(origin: .zero, size: size)
        centerOffset = CGPoint(x: (0.5 - anchorPoint.x) * size.width,
                               y: (0.5 - anchorPoint.y) * size.height)
    }
}

func encoreAnnotationColor(_ color: Color?) -> UIColor? {
    guard let color else { return nil }
    if #available(iOS 14.0, *) {
        return UIColor(color)
    }
    return nil
}
