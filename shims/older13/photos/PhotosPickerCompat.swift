// iOS 14's PhotosUI picker on iOS 13. Compiled as EncorePhotos13 with
// module-abi-name PhotosUI. Only the Objective-C PHPickerViewController class
// is imported from the SDK; the Swift value types are local so the iOS 14+
// overlay is not needed on the device.
import Foundation
import ObjectiveC
import Photos
import UIKit
@_weakLinked import class PhotosUI.PHPickerViewController

// MARK: - Filters

public struct PHPickerFilter: Equatable, Hashable {
    enum Kind {
        case images
        case videos
        case livePhotos
        case panoramas
        case screenshots
        case slomoVideos
        case timelapseVideos
        case screenRecordings
        case depthEffect
        indirect case any([PHPickerFilter])
        indirect case all([PHPickerFilter])
        indirect case not(PHPickerFilter)
    }

    let kind: Kind

    init(kind: Kind) {
        self.kind = kind
    }

    public static var images: PHPickerFilter { PHPickerFilter(kind: .images) }
    public static var videos: PHPickerFilter { PHPickerFilter(kind: .videos) }
    public static var livePhotos: PHPickerFilter { PHPickerFilter(kind: .livePhotos) }
    public static var panoramas: PHPickerFilter { PHPickerFilter(kind: .panoramas) }
    public static var screenshots: PHPickerFilter { PHPickerFilter(kind: .screenshots) }
    public static var slomoVideos: PHPickerFilter { PHPickerFilter(kind: .slomoVideos) }
    public static var timelapseVideos: PHPickerFilter { PHPickerFilter(kind: .timelapseVideos) }
    public static var screenRecordings: PHPickerFilter { PHPickerFilter(kind: .screenRecordings) }
    public static var depthEffectPhotos: PHPickerFilter { PHPickerFilter(kind: .depthEffect) }

    public static func any(of filters: [PHPickerFilter]) -> PHPickerFilter {
        PHPickerFilter(kind: .any(filters))
    }

    public static func all(of filters: [PHPickerFilter]) -> PHPickerFilter {
        PHPickerFilter(kind: .all(filters))
    }

    public static func not(_ filter: PHPickerFilter) -> PHPickerFilter {
        PHPickerFilter(kind: .not(filter))
    }

    public static func == (lhs: PHPickerFilter, rhs: PHPickerFilter) -> Bool {
        switch (lhs.kind, rhs.kind) {
        case (.images, .images), (.videos, .videos), (.livePhotos, .livePhotos),
             (.panoramas, .panoramas), (.screenshots, .screenshots),
             (.slomoVideos, .slomoVideos), (.timelapseVideos, .timelapseVideos),
             (.screenRecordings, .screenRecordings), (.depthEffect, .depthEffect):
            return true
        case (.any(let a), .any(let b)), (.all(let a), .all(let b)):
            return a == b
        case (.not(let a), .not(let b)):
            return a == b
        default:
            return false
        }
    }

    public func hash(into hasher: inout Hasher) {
        switch kind {
        case .images: hasher.combine(0)
        case .videos: hasher.combine(1)
        case .livePhotos: hasher.combine(2)
        case .panoramas: hasher.combine(3)
        case .screenshots: hasher.combine(4)
        case .slomoVideos: hasher.combine(5)
        case .timelapseVideos: hasher.combine(6)
        case .screenRecordings: hasher.combine(7)
        case .depthEffect: hasher.combine(8)
        case .any(let filters):
            hasher.combine(9)
            hasher.combine(filters)
        case .all(let filters):
            hasher.combine(10)
            hasher.combine(filters)
        case .not(let filter):
            hasher.combine(11)
            hasher.combine(filter)
        }
    }

    var encoreAllowsImages: Bool {
        switch kind {
        case .images, .livePhotos, .panoramas, .screenshots, .depthEffect:
            return true
        case .videos, .slomoVideos, .timelapseVideos, .screenRecordings:
            return false
        case .any(let filters):
            return filters.contains { $0.encoreAllowsImages }
        case .all(let filters):
            return filters.allSatisfy { $0.encoreAllowsImages }
        case .not(let filter):
            return !filter.encoreAllowsImages
        }
    }

    var encoreAllowsVideos: Bool {
        switch kind {
        case .videos, .slomoVideos, .timelapseVideos, .screenRecordings:
            return true
        case .images, .livePhotos, .panoramas, .screenshots, .depthEffect:
            return false
        case .any(let filters):
            return filters.contains { $0.encoreAllowsVideos }
        case .all(let filters):
            return filters.allSatisfy { $0.encoreAllowsVideos }
        case .not(let filter):
            return !filter.encoreAllowsVideos
        }
    }
}

// MARK: - Results

public struct PHPickerResult: Equatable, Hashable {
    private let _itemProvider: NSItemProvider
    private let _assetIdentifier: String?

    init(itemProvider: NSItemProvider, assetIdentifier: String?) {
        _itemProvider = itemProvider
        _assetIdentifier = assetIdentifier
    }

    public var itemProvider: NSItemProvider { _itemProvider }
    public var assetIdentifier: String? { _assetIdentifier }

    public static func == (lhs: PHPickerResult, rhs: PHPickerResult) -> Bool {
        lhs._itemProvider === rhs._itemProvider && lhs._assetIdentifier == rhs._assetIdentifier
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(_itemProvider))
        hasher.combine(_assetIdentifier)
    }
}

// MARK: - Configuration

public struct PHPickerConfiguration: Equatable, Hashable {
    public enum AssetRepresentationMode: Hashable {
        case automatic
        case current
        case compatible
    }

    public enum Selection: Hashable {
        case `default`
        case ordered
    }

    public var selectionLimit: Int = 1
    public var filter: PHPickerFilter? = nil
    public var selection: Selection = .default
    public var preferredAssetRepresentationMode: AssetRepresentationMode = .automatic
    public var preselectedAssetIdentifiers: [String] = []
    public let photoLibrary: PHPhotoLibrary?

    public init() {
        photoLibrary = nil
    }

    public init(photoLibrary: PHPhotoLibrary) {
        self.photoLibrary = photoLibrary
    }

    public init(photoLibraryAndOnlyReturnsIdentifiers photoLibrary: PHPhotoLibrary) {
        self.photoLibrary = photoLibrary
    }

    public static func == (lhs: PHPickerConfiguration, rhs: PHPickerConfiguration) -> Bool {
        lhs.selectionLimit == rhs.selectionLimit
            && lhs.filter == rhs.filter
            && lhs.selection == rhs.selection
            && lhs.preferredAssetRepresentationMode == rhs.preferredAssetRepresentationMode
            && lhs.preselectedAssetIdentifiers == rhs.preselectedAssetIdentifiers
            && lhs.photoLibrary === rhs.photoLibrary
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(selectionLimit)
        hasher.combine(filter)
        hasher.combine(selection)
        hasher.combine(preferredAssetRepresentationMode)
        hasher.combine(preselectedAssetIdentifiers)
        hasher.combine(photoLibrary.map { ObjectIdentifier($0) })
    }
}

// MARK: - Delegate

@available(iOS 14.0, *)
public protocol PHPickerViewControllerDelegate: NSObjectProtocol {
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult])
}

// MARK: - Storage

private var encorePickerConfigurationKey: UInt8 = 0
private var encorePickerDelegateKey: UInt8 = 0
private var encorePickerHelperKey: UInt8 = 0

private final class EncoreConfigurationBox {
    let configuration: PHPickerConfiguration

    init(_ configuration: PHPickerConfiguration) {
        self.configuration = configuration
    }
}

@available(iOS 14.0, *)
private final class EncoreDelegateBox: NSObject {
    weak var object: AnyObject?

    var delegate: PHPickerViewControllerDelegate? {
        object as? PHPickerViewControllerDelegate
    }
}

@_silgen_name("encore_photos_picker_alloc")
private func encorePhotosPickerAlloc() -> UnsafeMutableRawPointer

// MARK: - Controller

@available(iOS 14.0, *)
extension PHPickerViewController {
    @_silgen_name("$sSo22PHPickerViewControllerC8PhotosUIE13configurationAC0A13ConfigurationVvg")
    public func encoreConfiguration() -> PHPickerConfiguration {
        let box = objc_getAssociatedObject(self, &encorePickerConfigurationKey) as? EncoreConfigurationBox
        return box?.configuration ?? PHPickerConfiguration()
    }

    @_silgen_name("$sSo22PHPickerViewControllerC8PhotosUIE8delegateAC0abC8Delegate_pSgvs")
    public func encoreSetDelegate(_ delegate: PHPickerViewControllerDelegate?) {
        guard let delegate else {
            objc_setAssociatedObject(self, &encorePickerDelegateKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            return
        }
        let box = EncoreDelegateBox()
        box.object = delegate as AnyObject
        objc_setAssociatedObject(self, &encorePickerDelegateKey, box, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    @_silgen_name("$sSo22PHPickerViewControllerC8PhotosUIE8delegateAC0abC8Delegate_pSgvg")
    public func encoreDelegate() -> PHPickerViewControllerDelegate? {
        (objc_getAssociatedObject(self, &encorePickerDelegateKey) as? EncoreDelegateBox)?.delegate
    }
}

@MainActor
@available(iOS 14.0, *)
@_cdecl("encore_photos_picker_create_config")
public func encorePhotosPickerCreateConfig(_ pointer: UnsafeRawPointer?) -> UnsafeMutableRawPointer? {
    let configuration: PHPickerConfiguration
    if let pointer {
        configuration = pointer.assumingMemoryBound(to: PHPickerConfiguration.self).pointee
    } else {
        configuration = PHPickerConfiguration()
    }
    let controller = Unmanaged<PHPickerViewController>.fromOpaque(encorePhotosPickerAlloc()).takeRetainedValue()
    objc_setAssociatedObject(controller, &encorePickerConfigurationKey,
                             EncoreConfigurationBox(configuration), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    let helper = EncorePickerHelper(host: controller, configuration: configuration)
    objc_setAssociatedObject(controller, &encorePickerHelperKey, helper, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    helper.install()
    return Unmanaged.passRetained(controller).toOpaque()
}

@MainActor
@available(iOS 14.0, *)
private final class EncorePickerHelper: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    weak var host: PHPickerViewController?
    let configuration: PHPickerConfiguration
    private var finished = false

    init(host: PHPickerViewController, configuration: PHPickerConfiguration) {
        self.host = host
        self.configuration = configuration
    }

    func install() {
        guard let host else { return }
        let view = host.view!
        view.backgroundColor = .systemBackground

        let title = UILabel()
        title.text = "Photos"
        title.font = .preferredFont(forTextStyle: .headline)

        let choose = UIButton(type: .system)
        choose.setTitle("Choose Photo", for: .normal)
        choose.addTarget(self, action: #selector(choosePhoto), for: .touchUpInside)

        let cancel = UIButton(type: .system)
        cancel.setTitle("Cancel", for: .normal)
        cancel.addTarget(self, action: #selector(cancelPicker), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [title, choose, cancel])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
    }

    private var allowsImages: Bool {
        configuration.filter?.encoreAllowsImages ?? true
    }

    private var allowsVideos: Bool {
        configuration.filter?.encoreAllowsVideos ?? true
    }

    @objc private func choosePhoto() {
        guard let host else { return }
        guard UIImagePickerController.isSourceTypeAvailable(.photoLibrary) else {
            finish(providers: [], identifiers: [])
            return
        }
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        if allowsImages && allowsVideos {
            picker.mediaTypes = ["public.image", "public.movie"]
        } else if allowsVideos && !allowsImages {
            picker.mediaTypes = ["public.movie"]
        } else {
            picker.mediaTypes = ["public.image"]
        }
        picker.delegate = self
        host.present(picker, animated: true)
    }

    @objc private func cancelPicker() {
        finish(providers: [], identifiers: [])
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true) { [weak self] in
            self?.finish(providers: [], identifiers: [])
        }
    }

    func imagePickerController(_ picker: UIImagePickerController,
                               didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        var providers: [NSItemProvider] = []
        var identifiers: [String] = []

        if let image = info[.originalImage] as? UIImage {
            let provider = NSItemProvider()
            provider.registerDataRepresentation(forTypeIdentifier: "public.image", visibility: .all) { completion in
                completion(image.jpegData(compressionQuality: 0.9), nil)
                return nil
            }
            providers.append(provider)
            identifiers.append("")
        } else if let url = info[.mediaURL] as? URL {
            let provider = NSItemProvider()
            provider.registerDataRepresentation(forTypeIdentifier: "public.movie", visibility: .all) { completion in
                completion(try? Data(contentsOf: url), nil)
                return nil
            }
            providers.append(provider)
            identifiers.append("")
        }

        picker.dismiss(animated: true) { [weak self] in
            self?.finish(providers: providers, identifiers: identifiers)
        }
    }

    private func finish(providers: [NSItemProvider], identifiers: [String]) {
        guard !finished, let host else { return }
        finished = true
        let results: [PHPickerResult] = providers.enumerated().map { index, provider in
            let identifier = index < identifiers.count ? identifiers[index] : ""
            return PHPickerResult(itemProvider: provider, assetIdentifier: identifier.isEmpty ? nil : identifier)
        }
        if let delegate = (objc_getAssociatedObject(host, &encorePickerDelegateKey) as? EncoreDelegateBox)?.delegate {
            delegate.picker(host, didFinishPicking: results)
        } else {
            host.dismiss(animated: true)
        }
    }
}
