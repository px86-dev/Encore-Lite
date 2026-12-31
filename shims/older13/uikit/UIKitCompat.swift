// Swift UIKit overlay pieces of iOS 14/15 for iOS 13.1.
// Compiled as module EncoreUIKit13 with module-abi-name UIKit.
import Foundation
import ObjectiveC
import UIKit

@_silgen_name("encoreInvokeUIAction")
func encoreInvokeUIAction(_ action: UIAction?, _ sender: AnyObject?)

// MARK: - Attributed string keys

@available(iOS 15.0, *)
extension AttributeScopes {
    public struct UIKitAttributes: AttributeScope {
        public typealias DecodingConfiguration = AttributeScopeCodableConfiguration
        public typealias EncodingConfiguration = AttributeScopeCodableConfiguration

        public var font: FontAttribute {
            fatalError("AttributeScopes.UIKitAttributes.font is a keypath marker")
        }
        public var foregroundColor: ForegroundColorAttribute {
            fatalError("AttributeScopes.UIKitAttributes.foregroundColor is a keypath marker")
        }
        public var backgroundColor: BackgroundColorAttribute {
            fatalError("AttributeScopes.UIKitAttributes.backgroundColor is a keypath marker")
        }
        public var paragraphStyle: ParagraphStyleAttribute {
            fatalError("AttributeScopes.UIKitAttributes.paragraphStyle is a keypath marker")
        }

        public init() {}

        public enum ForegroundColorAttribute: AttributedStringKey {
            public typealias Value = UIColor
            public static let name = "NSColor"
        }

        public enum BackgroundColorAttribute: AttributedStringKey {
            public typealias Value = UIColor
            public static let name = "NSBackgroundColor"
        }

        public enum FontAttribute: AttributedStringKey {
            public typealias Value = UIFont
            public static let name = "NSFont"
        }

        public enum ParagraphStyleAttribute: AttributedStringKey {
            public typealias Value = NSParagraphStyle
            public static let name = "NSParagraphStyle"
        }
    }

    public var uiKit: AttributeScopes.EncoreUIKit13::UIKitAttributes.Type {
        AttributeScopes.EncoreUIKit13::UIKitAttributes.self
    }
}

@available(iOS 15.0, *)
extension AttributeDynamicLookup {
    public subscript<T: AttributedStringKey>(
        dynamicMember keyPath: KeyPath<AttributeScopes.EncoreUIKit13::UIKitAttributes, T>
    ) -> T {
        AttributeScopes.EncoreUIKit13::UIKitAttributes()[keyPath: keyPath]
    }
}

// MARK: - Content configuration protocols

@available(iOS 15.0, *)
public protocol UIConfigurationState {
    init(traitCollection: UITraitCollection)
    var traitCollection: UITraitCollection { get set }
    subscript(key: UIConfigurationStateCustomKey) -> AnyHashable? { get set }
}

@available(iOS 15.0, *)
public protocol UIContentView {
    var configuration: any EncoreUIKit13::UIContentConfiguration { get set }
}

@available(iOS 15.0, *)
public protocol UIContentConfiguration {
    func makeContentView() -> UIView & UIContentView
    func updated(for state: any EncoreUIKit13::UIConfigurationState) -> Self
}

// MARK: - Cell configuration state

@available(iOS 15.0, *)
public struct UICellConfigurationState: UIConfigurationState {
    public enum DragState: Hashable { case none, lifting, dragging }
    public enum DropState: Hashable { case none, targeted }

    public var traitCollection: UITraitCollection
    public var isSelected: Bool = false
    public var isHighlighted: Bool = false
    public var isDisabled: Bool = false
    public var isFocused: Bool = false
    public var isEditing: Bool = false
    public var isExpanded: Bool = false
    public var isSwiped: Bool = false
    public var isPinned: Bool = false
    public var isReordering: Bool = false
    public var cellDragState: DragState = .none
    public var cellDropState: DropState = .none
    private var customStates: [UIConfigurationStateCustomKey: AnyHashable] = [:]

    public init(traitCollection: UITraitCollection) {
        self.traitCollection = traitCollection
    }

    public subscript(key: UIConfigurationStateCustomKey) -> AnyHashable? {
        get { customStates[key] }
        set { customStates[key] = newValue }
    }
}

@available(iOS 15.0, *)
extension UICellConfigurationState {
    @_silgen_name("$s5UIKit24UICellConfigurationStateV36_unconditionallyBridgeFromObjectiveCyACSoABCSgFZ")
    public static func encoreUnconditionallyBridgeFromObjectiveC(_ source: AnyObject?) -> UICellConfigurationState {
        let object = source as? NSObject
        let traits = (object?.responds(to: NSSelectorFromString("traitCollection")) == true
            ? object?.value(forKey: "traitCollection") as? UITraitCollection : nil) ?? .current
        var state = UICellConfigurationState(traitCollection: traits)
        if let object = object {
            if object.responds(to: NSSelectorFromString("isSelected")) || object.responds(to: NSSelectorFromString("selected")) {
                state.isSelected = (object.value(forKey: "selected") as? Bool) ?? false
            }
            if object.responds(to: NSSelectorFromString("isHighlighted")) || object.responds(to: NSSelectorFromString("highlighted")) {
                state.isHighlighted = (object.value(forKey: "highlighted") as? Bool) ?? false
            }
        }
        return state
    }
}

// MARK: - Background configuration

@available(iOS 15.0, *)
public struct UIBackgroundConfiguration {
    public var backgroundColor: UIColor?
    public var cornerRadius: CGFloat = 0
    public var backgroundInsets: NSDirectionalEdgeInsets = NSDirectionalEdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0)
    public var contentInsets: NSDirectionalEdgeInsets = NSDirectionalEdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0)
    public var strokeColor: UIColor?
    public var strokeWidth: CGFloat = 0
    public var strokeOutset: CGFloat = 0
    public var visualEffect: UIVisualEffect?
    public var customView: UIView?
    public var image: UIImage?
    public var imageContentMode: UIView.ContentMode = .scaleAspectFit

    public init() {}

    public static func listPlainCell() -> UIBackgroundConfiguration { UIBackgroundConfiguration() }
    public static func listGroupedCell() -> UIBackgroundConfiguration { UIBackgroundConfiguration() }
    public static func listPlainHeaderFooter() -> UIBackgroundConfiguration { UIBackgroundConfiguration() }
    public static func listGroupedHeaderFooter() -> UIBackgroundConfiguration { UIBackgroundConfiguration() }
    public static func listSidebarCell() -> UIBackgroundConfiguration { UIBackgroundConfiguration() }
    public static func listSidebarHeader() -> UIBackgroundConfiguration { UIBackgroundConfiguration() }
    public static func listAccompaniedSidebarCell() -> UIBackgroundConfiguration { UIBackgroundConfiguration() }
    public static func clear() -> UIBackgroundConfiguration {
        var configuration = UIBackgroundConfiguration()
        configuration.backgroundColor = .clear
        return configuration
    }

    public func updated(for state: any EncoreUIKit13::UIConfigurationState) -> UIBackgroundConfiguration { self }
}

@available(iOS 15.0, *)
private func encoreApplyBackground(_ configuration: EncoreUIKit13::UIBackgroundConfiguration?, to view: UIView) {
    guard let configuration = configuration else { return }
    view.backgroundColor = configuration.backgroundColor
    view.layer.cornerRadius = configuration.cornerRadius
    view.layer.borderColor = configuration.strokeColor?.cgColor
    view.layer.borderWidth = configuration.strokeColor == nil ? 0 : configuration.strokeWidth
    view.clipsToBounds = configuration.cornerRadius > 0
}

// MARK: - List separator and layout list configuration

@available(iOS 15.0, *)
public struct UIListSeparatorConfiguration {
    public enum Visibility: Int, Hashable { case automatic, visible, hidden }

    public var color: UIColor = .separator
    public var multipleSelectionColor: UIColor = .separator
    public var topSeparatorVisibility: Visibility = .automatic
    public var bottomSeparatorVisibility: Visibility = .automatic
    public var topSeparatorInsets: NSDirectionalEdgeInsets = NSDirectionalEdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0)
    public var bottomSeparatorInsets: NSDirectionalEdgeInsets = NSDirectionalEdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0)
    public var visualEffect: UIVisualEffect?

    public static var automaticInsets: NSDirectionalEdgeInsets { NSDirectionalEdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0) }

    public init(listAppearance: EncoreUIKit13::UICollectionLayoutListConfiguration.Appearance = .plain) {
        switch listAppearance {
        case .grouped, .insetGrouped:
            topSeparatorVisibility = .visible
            bottomSeparatorVisibility = .visible
        default:
            break
        }
    }
}

@available(iOS 15.0, *)
public struct UICollectionLayoutListConfiguration {
    public enum Appearance: Int, Hashable {
        case plain = 0
        case grouped = 1
        case insetGrouped = 2
        case sidebar = 3
        case sidebarPlain = 4
    }

    public enum HeaderMode: Int, Hashable {
        case none = 0
        case supplementary = 1
        case firstItemInSection = 2
    }

    public enum FooterMode: Int, Hashable {
        case none = 0
        case supplementary = 1
    }

    public let appearance: Appearance
    public var headerMode: HeaderMode = .none
    public var footerMode: FooterMode = .none
    public var backgroundColor: UIColor?
    public var headerTopPadding: CGFloat?
    public var showsSeparators: Bool = true
    public var separatorConfiguration: UIListSeparatorConfiguration
    public var itemSeparatorHandler: ((IndexPath, UIListSeparatorConfiguration) -> UIListSeparatorConfiguration)?
    public var leadingSwipeActionsConfigurationProvider: ((IndexPath) -> UISwipeActionsConfiguration?)?
    public var trailingSwipeActionsConfigurationProvider: ((IndexPath) -> UISwipeActionsConfiguration?)?

    public init(appearance: Appearance) {
        self.appearance = appearance
        self.separatorConfiguration = UIListSeparatorConfiguration(listAppearance: appearance)
        if appearance != .plain && appearance != .sidebarPlain {
            self.headerMode = .supplementary
            self.separatorConfiguration.topSeparatorVisibility = .visible
            self.separatorConfiguration.bottomSeparatorVisibility = .visible
        }
    }
}

// MARK: - Configuration text attributes transformer

@available(iOS 15.0, *)
public struct UIConfigurationTextAttributesTransformer {
    public var transform: (AttributeContainer) -> AttributeContainer

    public init(_ transform: @escaping (AttributeContainer) -> AttributeContainer) {
        self.transform = transform
    }

    public func callAsFunction(_ attributes: AttributeContainer) -> AttributeContainer {
        transform(attributes)
    }
}

// MARK: - Diffable data source additions

@available(iOS 15.0, *)
extension NSDiffableDataSourceSnapshot {
    @_silgen_name("$s5UIKit28NSDiffableDataSourceSnapshotV16reconfigureItemsyySayq_GF")
    public mutating func encoreReconfigureItems(_ identifiers: [ItemIdentifierType]) {
        let present = identifiers.filter { itemIdentifiers.contains($0) }
        if !present.isEmpty { reloadItems(present) }
    }
}

@available(iOS 15.0, *)
public struct NSDiffableDataSourceSectionSnapshot<ItemIdentifierType> {
    private var roots: [ItemIdentifierType] = []
    private var childGroups: [(parent: ItemIdentifierType, items: [ItemIdentifierType])] = []

    public init() {}

    public mutating func append(_ items: [ItemIdentifierType], to parent: ItemIdentifierType? = nil) {
        if let parent = parent {
            childGroups.append((parent: parent, items: items))
        } else {
            roots.append(contentsOf: items)
        }
    }

    var encoreAllItems: [ItemIdentifierType] {
        var result = roots
        for group in childGroups { result.append(contentsOf: group.items) }
        return result
    }
}

@available(iOS 15.0, *)
extension UICollectionViewDiffableDataSource {
    @_silgen_name("$s5UIKit34UICollectionViewDiffableDataSourceC024applySnapshotUsingReloadE0_10completionyAA010NSDiffableefH0Vyxq_G_yycSgtFTj")
    public func encoreApplySnapshotUsingReloadData(_ snapshot: NSDiffableDataSourceSnapshot<SectionIdentifierType, ItemIdentifierType>,
                                                   completion: (() -> Void)?) {
        var current = self.snapshot()
        current.deleteAllItems()
        let sections = snapshot.sectionIdentifiers
        if !sections.isEmpty { current.appendSections(sections) }
        for section in sections {
            let items = snapshot.itemIdentifiers(inSection: section)
            if !items.isEmpty { current.appendItems(items, toSection: section) }
        }
        self.apply(current, animatingDifferences: false, completion: completion)
    }

    @_silgen_name("$s5UIKit34UICollectionViewDiffableDataSourceC5apply_2to20animatingDifferences10completionyAA010NSDiffableeF15SectionSnapshotVyq_G_xSbyycSgtF")
    public func encoreApply(_ sectionSnapshot: EncoreUIKit13::NSDiffableDataSourceSectionSnapshot<ItemIdentifierType>,
                            to sectionIdentifier: SectionIdentifierType,
                            animatingDifferences: Bool,
                            completion: (() -> Void)?) {
        var current = self.snapshot()
        let items = sectionSnapshot.encoreAllItems
        if current.sectionIdentifiers.contains(sectionIdentifier) {
            let existing = current.itemIdentifiers(inSection: sectionIdentifier)
            if !existing.isEmpty { current.deleteItems(existing) }
            if !items.isEmpty { current.appendItems(items, toSection: sectionIdentifier) }
        } else {
            current.appendSections([sectionIdentifier])
            if !items.isEmpty { current.appendItems(items, toSection: sectionIdentifier) }
        }
        self.apply(current, animatingDifferences: animatingDifferences, completion: completion)
    }
}

// MARK: - Collection layout list section

@available(iOS 15.0, *)
extension NSCollectionLayoutSection {
    public class func list(using configuration: EncoreUIKit13::UICollectionLayoutListConfiguration,
                           layoutEnvironment: any NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection {
        let height = NSCollectionLayoutDimension.estimated(44)
        let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: height)
        let item = NSCollectionLayoutItem(layoutSize: size)
        let group = NSCollectionLayoutGroup.vertical(layoutSize: size, subitems: [item])
        let section = NSCollectionLayoutSection(group: group)
        if configuration.separatorConfiguration.topSeparatorVisibility == .hidden {
            section.interGroupSpacing = 0
        }
        return section
    }
}

// MARK: - Cell content / background configurations

private let encoreContentConfigurationKey = UnsafeMutableRawPointer.allocate(byteCount: 1, alignment: 1)
private let encoreBackgroundConfigurationKey = UnsafeMutableRawPointer.allocate(byteCount: 1, alignment: 1)
private let encoreContentConfigurationViewTag = 0x454E434F

@available(iOS 15.0, *)
private final class EncoreContentConfigurationBox {
    let value: any EncoreUIKit13::UIContentConfiguration
    init(_ value: any EncoreUIKit13::UIContentConfiguration) { self.value = value }
}

@available(iOS 15.0, *)
private final class EncoreBackgroundConfigurationBox {
    let value: EncoreUIKit13::UIBackgroundConfiguration
    init(_ value: EncoreUIKit13::UIBackgroundConfiguration) { self.value = value }
}

@available(iOS 15.0, *)
private func encoreHostContentView(_ cell: UIView) -> UIView {
    if let cell = cell as? UITableViewCell { return cell.contentView }
    if let cell = cell as? UICollectionViewCell { return cell.contentView }
    return cell
}

@available(iOS 15.0, *)
private func encoreSetContentConfiguration(_ configuration: (any EncoreUIKit13::UIContentConfiguration)?, on cell: UIView) {
    let host = encoreHostContentView(cell)
    if let configuration = configuration {
        objc_setAssociatedObject(cell, encoreContentConfigurationKey, EncoreContentConfigurationBox(configuration), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        host.viewWithTag(encoreContentConfigurationViewTag)?.removeFromSuperview()
        let view = configuration.makeContentView()
        view.tag = encoreContentConfigurationViewTag
        view.frame = host.bounds
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.addSubview(view)
    } else {
        objc_setAssociatedObject(cell, encoreContentConfigurationKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        host.viewWithTag(encoreContentConfigurationViewTag)?.removeFromSuperview()
    }
}

@available(iOS 15.0, *)
private func encoreGetContentConfiguration(from cell: UIView) -> (any EncoreUIKit13::UIContentConfiguration)? {
    (objc_getAssociatedObject(cell, encoreContentConfigurationKey) as? EncoreContentConfigurationBox)?.value
}

@available(iOS 15.0, *)
extension UITableViewCell {
    public var contentConfiguration: (any EncoreUIKit13::UIContentConfiguration)? {
        get { encoreGetContentConfiguration(from: self) }
        set { encoreSetContentConfiguration(newValue, on: self) }
    }

    public var backgroundConfiguration: EncoreUIKit13::UIBackgroundConfiguration? {
        get { (objc_getAssociatedObject(self, encoreBackgroundConfigurationKey) as? EncoreBackgroundConfigurationBox)?.value }
        set {
            let box = newValue.map { EncoreBackgroundConfigurationBox($0) }
            objc_setAssociatedObject(self, encoreBackgroundConfigurationKey, box, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            encoreApplyBackground(newValue, to: self)
        }
    }
}

@available(iOS 15.0, *)
extension UICollectionViewCell {
    public var contentConfiguration: (any EncoreUIKit13::UIContentConfiguration)? {
        get { encoreGetContentConfiguration(from: self) }
        set { encoreSetContentConfiguration(newValue, on: self) }
    }

    public var backgroundConfiguration: EncoreUIKit13::UIBackgroundConfiguration? {
        get { (objc_getAssociatedObject(self, encoreBackgroundConfigurationKey) as? EncoreBackgroundConfigurationBox)?.value }
        set {
            let box = newValue.map { EncoreBackgroundConfigurationBox($0) }
            objc_setAssociatedObject(self, encoreBackgroundConfigurationKey, box, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            encoreApplyBackground(newValue, to: self)
        }
    }
}

@available(iOS 15.0, *)
extension UITableViewHeaderFooterView {
    public var backgroundConfiguration: EncoreUIKit13::UIBackgroundConfiguration? {
        get { (objc_getAssociatedObject(self, encoreBackgroundConfigurationKey) as? EncoreBackgroundConfigurationBox)?.value }
        set {
            let box = newValue.map { EncoreBackgroundConfigurationBox($0) }
            objc_setAssociatedObject(self, encoreBackgroundConfigurationKey, box, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            encoreApplyBackground(newValue, to: self)
        }
    }
}

// MARK: - UIListContentConfiguration (iOS 14/15)

@available(iOS 15.0, *)
public struct UIListContentConfiguration: UIContentConfiguration {
    public struct TextProperties {
        public var font: UIFont = .preferredFont(forTextStyle: .body)
        public var color: UIColor = .label
        public var numberOfLines: Int = 1
        public var lineBreakMode: NSLineBreakMode = .byTruncatingTail

        public init() {}
    }

    public var text: String?
    public var secondaryText: String?
    public var textProperties: TextProperties = TextProperties()
    public var secondaryTextProperties: TextProperties = {
        var props = TextProperties()
        props.font = .preferredFont(forTextStyle: .footnote)
        props.color = .secondaryLabel
        return props
    }()
    public var directionalLayoutMargins: NSDirectionalEdgeInsets = NSDirectionalEdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16)

    public init() {}

    public static func cell() -> UIListContentConfiguration { UIListContentConfiguration() }
    public static func subtitleCell() -> UIListContentConfiguration { UIListContentConfiguration() }
    public static func valueCell() -> UIListContentConfiguration { UIListContentConfiguration() }

    public func makeContentView() -> UIView & UIContentView {
        EncoreListContentView(configuration: self)
    }

    public func updated(for state: any EncoreUIKit13::UIConfigurationState) -> UIListContentConfiguration {
        self
    }
}

@available(iOS 15.0, *)
private final class EncoreListContentView: UIView, UIContentView {
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private var stored: any EncoreUIKit13::UIContentConfiguration

    var configuration: any EncoreUIKit13::UIContentConfiguration {
        get { stored }
        set {
            stored = newValue
            if let list = newValue as? EncoreUIKit13::UIListContentConfiguration {
                apply(list)
            }
        }
    }

    init(configuration: EncoreUIKit13::UIListContentConfiguration) {
        self.stored = configuration
        super.init(frame: .zero)
        let stack = UIStackView(arrangedSubviews: [titleLabel, subtitleLabel])
        stack.axis = .vertical
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: layoutMarginsGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: layoutMarginsGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: layoutMarginsGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: layoutMarginsGuide.bottomAnchor),
        ])
        apply(configuration)
    }

    required init?(coder: NSCoder) {
        self.stored = EncoreUIKit13::UIListContentConfiguration()
        super.init(coder: coder)
    }

    private func apply(_ config: EncoreUIKit13::UIListContentConfiguration) {
        directionalLayoutMargins = config.directionalLayoutMargins
        titleLabel.text = config.text
        titleLabel.isHidden = (config.text == nil)
        titleLabel.font = config.textProperties.font
        titleLabel.textColor = config.textProperties.color
        titleLabel.numberOfLines = config.textProperties.numberOfLines
        titleLabel.lineBreakMode = config.textProperties.lineBreakMode
        subtitleLabel.text = config.secondaryText
        subtitleLabel.isHidden = (config.secondaryText == nil)
        subtitleLabel.font = config.secondaryTextProperties.font
        subtitleLabel.textColor = config.secondaryTextProperties.color
        subtitleLabel.numberOfLines = config.secondaryTextProperties.numberOfLines
        subtitleLabel.lineBreakMode = config.secondaryTextProperties.lineBreakMode
    }
}

// MARK: - UIControl event handlers enumeration

@_silgen_name("encoreEnumerateUIControlHandlers13")
private func encoreEnumerateUIControlHandlers13(
    _ control: UIControl,
    _ visitor: @convention(block) (UIAction?, AnyObject?, Selector?, UInt, UnsafeMutablePointer<ObjCBool>) -> Void
)

@available(iOS 15.0, *)
extension UIControl {
    @_silgen_name("$sSo9UIControlC5UIKitE22enumerateEventHandlersyyySo8UIActionCSg_ypSg_10ObjectiveC8SelectorVtSgSo0A6EventsVSbztXEF")
    public func encoreEnumerateEventHandlers(
        _ iterator: (UIAction?, (Any?, Selector)?, UIControl.Event, inout Bool) -> Void
    ) {
        withoutActuallyEscaping(iterator) { visit in
            encoreEnumerateUIControlHandlers13(self) { action, target, selector, events, flag in
                var stop = flag.pointee.boolValue
                visit(action, selector.map { (target, $0) }, UIControl.Event(rawValue: events), &stop)
                flag.pointee = ObjCBool(stop)
            }
        }
    }
}

// MARK: - Cell registration

@available(iOS 15.0, *)
extension UICollectionView {
    public struct CellRegistration<Cell: UICollectionViewCell, Item> {
        let identifier: String
        let handler: (Cell, IndexPath, Item) -> Void

        public init(handler: @escaping (Cell, IndexPath, Item) -> Void) {
            self.identifier = "encore.cell." + UUID().uuidString
            self.handler = handler
        }

        public init(cellNib: UINib, handler: @escaping (Cell, IndexPath, Item) -> Void) {
            self.identifier = "encore.cell." + UUID().uuidString
            self.handler = handler
        }
    }

    public func dequeueConfiguredReusableCell<Cell: UICollectionViewCell, Item>(
        using registration: UICollectionView.EncoreUIKit13::CellRegistration<Cell, Item>,
        for indexPath: IndexPath,
        item: Item?
    ) -> Cell {
        let cell: Cell
        if let dequeued = self.dequeueReusableCell(withReuseIdentifier: registration.identifier, for: indexPath) as? Cell {
            cell = dequeued
        } else {
            self.register(Cell.self, forCellWithReuseIdentifier: registration.identifier)
            cell = self.dequeueReusableCell(withReuseIdentifier: registration.identifier, for: indexPath) as? Cell ?? Cell(frame: .zero)
        }
        if let item = item { registration.handler(cell, indexPath, item) }
        return cell
    }
}

// MARK: - Bar button item factory initializers

private let encoreBarButtonTargetKey = UnsafeMutableRawPointer.allocate(byteCount: 1, alignment: 1)

@available(iOS 15.0, *)
private final class EncoreActionTarget: NSObject {
    let action: UIAction
    init(_ action: UIAction) { self.action = action }

    @objc func invoke(_ sender: Any?) {
        encoreInvokeUIAction(action, sender as AnyObject?)
    }
}

@available(iOS 15.0, *)
extension UIBarButtonItem {
    public convenience init(systemItem: UIBarButtonItem.SystemItem, primaryAction: UIAction?, menu: UIMenu?) {
        self.init(barButtonSystemItem: systemItem, target: nil, action: nil)
        encoreInstall(primaryAction: primaryAction)
    }

    public convenience init(title: String?, image: UIImage?, primaryAction: UIAction?, menu: UIMenu?) {
        if let image = image {
            self.init(image: image, style: .plain, target: nil, action: nil)
            self.title = title
        } else {
            self.init(title: title ?? "", style: .plain, target: nil, action: nil)
        }
        encoreInstall(primaryAction: primaryAction)
    }

    private func encoreInstall(primaryAction: UIAction?) {
        guard let primaryAction = primaryAction else { return }
        let target = EncoreActionTarget(primaryAction)
        self.target = target
        self.action = #selector(EncoreActionTarget.invoke(_:))
        objc_setAssociatedObject(self, encoreBarButtonTargetKey, target, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }
}

// MARK: - UIButton configuration

private let encoreButtonConfigurationKey = UnsafeMutableRawPointer.allocate(byteCount: 1, alignment: 1)
private let encoreButtonTargetKey = UnsafeMutableRawPointer.allocate(byteCount: 1, alignment: 1)

@available(iOS 15.0, *)
private final class EncoreButtonConfigurationBox {
    let value: UIButton.EncoreUIKit13::Configuration
    init(_ value: UIButton.EncoreUIKit13::Configuration) { self.value = value }
}

@available(iOS 15.0, *)
extension UIButton {
    public struct Configuration {
        public enum CornerStyle: Int, Hashable {
            case dynamic = 0
            case fixed = 1
            case capsule = 2
        }

        public enum TitleAlignment: Int, Hashable {
            case automatic = 0
            case leading = 1
            case center = 2
            case trailing = 3
        }

        public var title: String?
        public var attributedTitle: AttributedString?
        public var image: UIImage?
        public var subtitle: String?
        public var baseForegroundColor: UIColor?
        public var baseBackgroundColor: UIColor?
        public var background: EncoreUIKit13::UIBackgroundConfiguration = .clear()
        public var cornerStyle: CornerStyle = .dynamic
        public var imagePlacement: NSDirectionalRectEdge = .leading
        public var titleAlignment: TitleAlignment = .automatic
        public var imagePadding: CGFloat = 0
        public var contentInsets: NSDirectionalEdgeInsets = NSDirectionalEdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0)
        public var titleLineBreakMode: NSLineBreakMode = .byTruncatingTail
        public var titleTextAttributesTransformer: EncoreUIKit13::UIConfigurationTextAttributesTransformer?
        public var showsActivityIndicator: Bool = false

        public init() {}

        public static func plain() -> Self {
            var configuration = Self()
            configuration.baseBackgroundColor = nil
            configuration.baseForegroundColor = nil
            configuration.background = .clear()
            return configuration
        }

        public static func filled() -> Self {
            var configuration = Self()
            configuration.baseBackgroundColor = .systemBlue
            configuration.baseForegroundColor = .white
            var background = EncoreUIKit13::UIBackgroundConfiguration()
            background.backgroundColor = .systemBlue
            configuration.background = background
            return configuration
        }
    }

    public var configuration: UIButton.EncoreUIKit13::Configuration? {
        get { (objc_getAssociatedObject(self, encoreButtonConfigurationKey) as? EncoreButtonConfigurationBox)?.value }
        set {
            if let newValue = newValue {
                objc_setAssociatedObject(self, encoreButtonConfigurationKey, EncoreButtonConfigurationBox(newValue), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            } else {
                objc_setAssociatedObject(self, encoreButtonConfigurationKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            }
            encoreApplyConfiguration()
        }
    }

    public convenience init(configuration: UIButton.EncoreUIKit13::Configuration, primaryAction: UIAction?) {
        self.init(frame: .zero)
        objc_setAssociatedObject(self, encoreButtonConfigurationKey, EncoreButtonConfigurationBox(configuration), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        encoreApplyConfiguration()
        if let primaryAction = primaryAction {
            let target = EncoreActionTarget(primaryAction)
            self.addTarget(target, action: #selector(EncoreActionTarget.invoke(_:)), for: .touchUpInside)
            objc_setAssociatedObject(self, encoreButtonTargetKey, target, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
    }

    private func encoreApplyConfiguration() {
        guard let box = objc_getAssociatedObject(self, encoreButtonConfigurationKey) as? EncoreButtonConfigurationBox else { return }
        let configuration = box.value
        if let title = configuration.title {
            setTitle(title, for: .normal)
        } else if let attributed = configuration.attributedTitle {
            setTitle(String(attributed.characters), for: .normal)
        }
        if let image = configuration.image { setImage(image, for: .normal) }
        titleLabel?.lineBreakMode = configuration.titleLineBreakMode
        if let foreground = configuration.baseForegroundColor { tintColor = foreground; setTitleColor(foreground, for: .normal) }
        backgroundColor = configuration.baseBackgroundColor ?? configuration.background.backgroundColor
        layer.cornerRadius = configuration.cornerStyle == .capsule ? 999 : configuration.background.cornerRadius
        layer.borderColor = configuration.background.strokeColor?.cgColor
        layer.borderWidth = configuration.background.strokeColor == nil ? 0 : configuration.background.strokeWidth
        let insets = configuration.contentInsets
        let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
        contentEdgeInsets = UIEdgeInsets(top: insets.top, left: rtl ? insets.trailing : insets.leading,
                                         bottom: insets.bottom, right: rtl ? insets.leading : insets.trailing)
        clipsToBounds = layer.cornerRadius > 0
    }
}

// MARK: - Sheet corner radius

private let encoreSheetCornerRadiusKey = UnsafeMutableRawPointer.allocate(byteCount: 1, alignment: 1)

@available(iOS 15.0, *)
extension UISheetPresentationController {
    public var preferredCornerRadius: CGFloat? {
        get {
            guard let number = objc_getAssociatedObject(self, encoreSheetCornerRadiusKey) as? NSNumber else { return nil }
            return CGFloat(number.doubleValue)
        }
        set {
            let value = newValue.map { NSNumber(value: Double($0)) }
            objc_setAssociatedObject(self, encoreSheetCornerRadiusKey, value, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
    }
}
