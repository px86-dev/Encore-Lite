import Foundation

@dynamicMemberLookup
public enum AttributeDynamicLookup {
    public subscript<T: AttributedStringKey>(_: T.Type) -> T {
        fatalError("AttributeDynamicLookup is only a key path marker")
    }
}

// Foundation may bridge NSNumber back as Int64 even for an Int key.
// Ask the Objective-C bridge to perform a checked conversion in that case.
private func attributeCast<T>(_ raw: AnyHashable) -> T? {
    if let value = raw.base as? T { return value }
    guard let number = raw.base as? NSNumber else { return nil }
    return number as? T
}

public protocol AttributedStringAttributeMutation {
    mutating func setAttributes(_ attributes: AttributeContainer)
    mutating func mergeAttributes(_ attributes: AttributeContainer, mergePolicy: AttributedString.AttributeMergePolicy)
    mutating func replaceAttributes(_ attributes: AttributeContainer, with others: AttributeContainer)
}

@dynamicMemberLookup
public protocol AttributedStringProtocol: AttributedStringAttributeMutation, CustomStringConvertible, Hashable {
    var startIndex: AttributedString.Index { get }
    var endIndex: AttributedString.Index { get }
    var runs: AttributedString.Runs { get }
    var characters: AttributedString.CharacterView { get }
    var unicodeScalars: AttributedString.UnicodeScalarView { get }

    subscript<K: AttributedStringKey>(_: K.Type) -> K.Value? { get set }
    subscript<K: AttributedStringKey>(dynamicMember keyPath: KeyPath<AttributeDynamicLookup, K>) -> K.Value? { get set }
    subscript<S>(dynamicMember keyPath: KeyPath<AttributeScopes, S.Type>) -> ScopedAttributeContainer<S> where S: AttributeScope { get set }
    subscript<R: RangeExpression>(bounds: R) -> AttributedSubstring where R.Bound == AttributedString.Index { get }
}

@dynamicMemberLookup
public struct AttributeContainer: Equatable, Hashable, CustomStringConvertible {
    internal var _values: [String: AnyHashable]

    public init() {
        self._values = [:]
    }

    internal init(values: [String: AnyHashable]) {
        self._values = values
    }

    public subscript<K: AttributedStringKey>(_: K.Type) -> K.Value? {
        get {
            _values[K.name].flatMap { attributeCast($0) }
        }
        set {
            if let newValue = newValue {
                _values[K.name] = AnyHashable(newValue)
            } else {
                _values.removeValue(forKey: K.name)
            }
        }
    }

    public subscript<K: AttributedStringKey>(dynamicMember keyPath: KeyPath<AttributeDynamicLookup, K>) -> K.Value? {
        get { self[K.self] }
        set { self[K.self] = newValue }
    }

    public subscript<S>(dynamicMember keyPath: KeyPath<AttributeScopes, S.Type>) -> ScopedAttributeContainer<S> where S: AttributeScope {
        get {
            ScopedAttributeContainer<S>(storage: .container(self))
        }
        _modify {
            var scoped = ScopedAttributeContainer<S>(storage: .container(self))
            yield &scoped
            if case .container(let container) = scoped._storage {
                self = container
            }
        }
    }

    public static subscript<K: AttributedStringKey>(dynamicMember keyPath: KeyPath<AttributeDynamicLookup, K>) -> Builder<K> {
        get { Builder<K>() }
    }

    public struct Builder<T> where T: AttributedStringKey {
        internal init() {}

        public func callAsFunction(_ value: T.Value) -> AttributeContainer {
            var container = AttributeContainer()
            container[T.self] = value
            return container
        }
    }

    public mutating func merge(_ other: AttributeContainer, mergePolicy: AttributedString.AttributeMergePolicy = .keepNew) {
        for (key, value) in other._values {
            switch mergePolicy {
            case .keepNew:
                _values[key] = value
            case .keepCurrent:
                if _values.index(forKey: key) == nil {
                    _values[key] = value
                }
            }
        }
    }

    public func merging(_ other: AttributeContainer, mergePolicy: AttributedString.AttributeMergePolicy = .keepNew) -> AttributeContainer {
        var result = self
        result.merge(other, mergePolicy: mergePolicy)
        return result
    }

    public var description: String {
        let parts = _values.keys.sorted().map { "\($0): \(String(describing: _values[$0]!.base))" }
        return "[" + parts.joined(separator: ", ") + "]"
    }

    public static func == (lhs: AttributeContainer, rhs: AttributeContainer) -> Bool {
        lhs._values == rhs._values
    }

    public func hash(into hasher: inout Hasher) {
        _encoreHash(values: _values, into: &hasher)
    }
}

@dynamicMemberLookup
public struct AttributedString: AttributedStringProtocol {
    internal var _text: String
    internal var _attributes: [[String: AnyHashable]]

    public enum AttributeMergePolicy: Hashable {
        case keepNew
        case keepCurrent
    }

    public struct Index: Comparable {
        internal var _raw: String.Index

        internal init(raw: String.Index) {
            self._raw = raw
        }

        public static func == (lhs: Index, rhs: Index) -> Bool {
            lhs._raw == rhs._raw
        }

        public static func < (lhs: Index, rhs: Index) -> Bool {
            lhs._raw < rhs._raw
        }
    }

    public init() {
        self._text = ""
        self._attributes = []
    }

    public init(_ string: String, attributes: AttributeContainer = .init()) {
        self._text = string
        let count = string.unicodeScalars.count
        if count == 0 {
            self._attributes = []
        } else {
            self._attributes = Array(repeating: attributes._values, count: count)
        }
    }

    public init(_ substring: Substring, attributes: AttributeContainer = .init()) {
        self.init(String(substring), attributes: attributes)
    }

    public init<S>(_ elements: S, attributes: AttributeContainer = .init()) where S: Sequence, S.Element == Character {
        var string = ""
        for character in elements {
            string.append(character)
        }
        self.init(string, attributes: attributes)
    }

    public init(_ substring: AttributedSubstring) {
        let slice = substring._sliced()
        self._text = slice._text
        self._attributes = slice._attributes
    }

    internal init(text: String, attributes: [[String: AnyHashable]]) {
        self._text = text
        self._attributes = attributes
    }

    public var startIndex: Index {
        Index(raw: _text.startIndex)
    }

    public var endIndex: Index {
        Index(raw: _text.endIndex)
    }

    internal func _index(at scalarOffset: Int) -> Index {
        let scalars = _text.unicodeScalars
        return Index(raw: scalars.index(scalars.startIndex, offsetBy: scalarOffset))
    }

    internal func _offset(of index: Index) -> Int {
        let scalars = _text.unicodeScalars
        return scalars.distance(from: scalars.startIndex, to: index._raw)
    }

    internal func _slice(lower: Int, upper: Int) -> AttributedString {
        let scalars = _text.unicodeScalars
        let lo = scalars.index(scalars.startIndex, offsetBy: lower)
        let hi = scalars.index(scalars.startIndex, offsetBy: upper)
        var text = ""
        text.unicodeScalars.append(contentsOf: scalars[lo..<hi])
        return AttributedString(text: text, attributes: Array(_attributes[lower..<upper]))
    }

    internal mutating func _replaceScalarRange(lower: Int, upper: Int, with newText: String, attributes newAttributes: [[String: AnyHashable]]) {
        precondition(lower >= 0 && lower <= upper && upper <= _attributes.count, "AttributedString range out of bounds")
        precondition(newAttributes.count == newText.unicodeScalars.count, "AttributedString attribute count mismatch")
        let scalars = _text.unicodeScalars
        let lo = scalars.index(scalars.startIndex, offsetBy: lower)
        let hi = scalars.index(scalars.startIndex, offsetBy: upper)
        _text.unicodeScalars.replaceSubrange(lo..<hi, with: newText.unicodeScalars)
        _attributes.replaceSubrange(lower..<upper, with: newAttributes)
    }

    internal func _attributeValue<K: AttributedStringKey>(_ key: K.Type, in range: Range<Int>) -> K.Value? {
        var result: K.Value?
        var found = false
        for index in range {
            guard let raw = _attributes[index][K.name], let value: K.Value = attributeCast(raw) else {
                return nil
            }
            if !found {
                result = value
                found = true
            } else if result != value {
                return nil
            }
        }
        return found ? result : nil
    }

    internal mutating func _setAttributeValue<K: AttributedStringKey>(_ key: K.Type, value: K.Value?, in range: Range<Int>) {
        for index in range {
            if let value = value {
                _attributes[index][K.name] = AnyHashable(value)
            } else {
                _attributes[index].removeValue(forKey: K.name)
            }
        }
    }

    internal mutating func _applySetAttributes(_ attributes: AttributeContainer, in range: Range<Int>) {
        for index in range {
            _attributes[index] = attributes._values
        }
    }

    internal mutating func _applyMergeAttributes(_ attributes: AttributeContainer, mergePolicy: AttributeMergePolicy, in range: Range<Int>) {
        for index in range {
            var container = AttributeContainer(values: _attributes[index])
            container.merge(attributes, mergePolicy: mergePolicy)
            _attributes[index] = container._values
        }
    }

    internal mutating func _applyReplaceAttributes(_ attributes: AttributeContainer, with others: AttributeContainer, in range: Range<Int>) {
        for index in range where _attributes[index] == attributes._values {
            _attributes[index] = others._values
        }
    }

    public var characters: CharacterView {
        get {
            CharacterView(base: self, range: 0..<_attributes.count)
        }
        set {
            let slice = newValue._base._slice(lower: newValue._range.lowerBound, upper: newValue._range.upperBound)
            self = slice
        }
        _modify {
            var view = CharacterView(base: self, range: 0..<_attributes.count)
            yield &view
            self = view._base
        }
    }

    public var unicodeScalars: UnicodeScalarView {
        get {
            UnicodeScalarView(base: self, range: 0..<_attributes.count)
        }
        set {
            let slice = newValue._base._slice(lower: newValue._range.lowerBound, upper: newValue._range.upperBound)
            self = slice
        }
        _modify {
            var view = UnicodeScalarView(base: self, range: 0..<_attributes.count)
            yield &view
            self = view._base
        }
    }

    public var runs: Runs {
        Runs(base: self, range: 0..<_attributes.count)
    }

    public subscript<K: AttributedStringKey>(_: K.Type) -> K.Value? {
        get {
            _attributeValue(K.self, in: 0..<_attributes.count)
        }
        set {
            _setAttributeValue(K.self, value: newValue, in: 0..<_attributes.count)
        }
    }

    public subscript<K: AttributedStringKey>(dynamicMember keyPath: KeyPath<AttributeDynamicLookup, K>) -> K.Value? {
        get { self[K.self] }
        set { self[K.self] = newValue }
    }

    public subscript<S>(dynamicMember keyPath: KeyPath<AttributeScopes, S.Type>) -> ScopedAttributeContainer<S> where S: AttributeScope {
        get {
            ScopedAttributeContainer<S>(storage: .attributedString(self))
        }
        _modify {
            var scoped = ScopedAttributeContainer<S>(storage: .attributedString(self))
            yield &scoped
            if case .attributedString(let string) = scoped._storage {
                self = string
            }
        }
    }

    public subscript<R: RangeExpression>(bounds: R) -> AttributedSubstring where R.Bound == Index {
        get {
            let resolved = bounds.relative(to: characters)
            let lower = _offset(of: resolved.lowerBound)
            let upper = _offset(of: resolved.upperBound)
            return AttributedSubstring(base: self, range: lower..<upper)
        }
        set {
            let resolved = bounds.relative(to: characters)
            replaceSubrange(resolved, with: newValue)
        }
        _modify {
            let resolved = bounds.relative(to: characters)
            let lower = _offset(of: resolved.lowerBound)
            let upper = _offset(of: resolved.upperBound)
            var slice = AttributedSubstring(base: self, range: lower..<upper)
            yield &slice
            self = slice._base
        }
    }

    public mutating func setAttributes(_ attributes: AttributeContainer) {
        _applySetAttributes(attributes, in: 0..<_attributes.count)
    }

    public mutating func mergeAttributes(_ attributes: AttributeContainer, mergePolicy: AttributeMergePolicy = .keepNew) {
        _applyMergeAttributes(attributes, mergePolicy: mergePolicy, in: 0..<_attributes.count)
    }

    public mutating func replaceAttributes(_ attributes: AttributeContainer, with others: AttributeContainer) {
        _applyReplaceAttributes(attributes, with: others, in: 0..<_attributes.count)
    }

    public mutating func append<S: AttributedStringProtocol>(_ s: S) {
        let snapshot = s._encoreSnapshot()
        let count = _attributes.count
        _replaceScalarRange(lower: count, upper: count, with: snapshot._text, attributes: snapshot._attributes)
    }

    public mutating func insert<S: AttributedStringProtocol>(_ s: S, at index: Index) {
        let offset = _offset(of: index)
        let snapshot = s._encoreSnapshot()
        _replaceScalarRange(lower: offset, upper: offset, with: snapshot._text, attributes: snapshot._attributes)
    }

    public mutating func removeSubrange<R: RangeExpression>(_ range: R) where R.Bound == Index {
        let resolved = range.relative(to: characters)
        let lower = _offset(of: resolved.lowerBound)
        let upper = _offset(of: resolved.upperBound)
        _replaceScalarRange(lower: lower, upper: upper, with: "", attributes: [])
    }

    public mutating func replaceSubrange<R: RangeExpression, S: AttributedStringProtocol>(_ range: R, with s: S) where R.Bound == Index {
        let resolved = range.relative(to: characters)
        let lower = _offset(of: resolved.lowerBound)
        let upper = _offset(of: resolved.upperBound)
        let snapshot = s._encoreSnapshot()
        _replaceScalarRange(lower: lower, upper: upper, with: snapshot._text, attributes: snapshot._attributes)
    }

    public static func + <S: AttributedStringProtocol>(lhs: AttributedString, rhs: S) -> AttributedString {
        var result = lhs
        result.append(rhs)
        return result
    }

    public static func += <S: AttributedStringProtocol>(lhs: inout AttributedString, rhs: S) {
        lhs.append(rhs)
    }

    public static func + (lhs: AttributedString, rhs: AttributedString) -> AttributedString {
        var result = lhs
        result.append(rhs)
        return result
    }

    public static func += (lhs: inout AttributedString, rhs: AttributedString) {
        lhs.append(rhs)
    }

    public static func == (lhs: AttributedString, rhs: AttributedString) -> Bool {
        lhs._text == rhs._text && lhs._attributes == rhs._attributes
    }

    public func hash(into hasher: inout Hasher) {
        _encoreHash(text: _text, attributes: _attributes, into: &hasher)
    }

    internal func _utf16Offset(forScalarOffset offset: Int) -> Int? {
        _encoreUTF16Offset(forScalarOffset: offset, in: _text)
    }

    internal func _scalarOffset(forUTF16Offset offset: Int) -> Int? {
        _encoreScalarOffset(forUTF16Offset: offset, in: _text)
    }
}

extension AttributedString: ExpressibleByStringLiteral {
    public init(stringLiteral value: String) {
        self.init(value)
    }

    public typealias ExtendedGraphemeClusterLiteralType = String
    public typealias StringLiteralType = String
    public typealias UnicodeScalarLiteralType = String
}

extension AttributedString {
    public struct CharacterView: BidirectionalCollection, RangeReplaceableCollection {
        internal var _base: AttributedString
        internal var _range: Range<Int>

        public init() {
            self._base = AttributedString()
            self._range = 0..<0
        }

        internal init(base: AttributedString, range: Range<Int>) {
            self._base = base
            self._range = range
        }

        public var startIndex: AttributedString.Index {
            _base._index(at: _range.lowerBound)
        }

        public var endIndex: AttributedString.Index {
            _base._index(at: _range.upperBound)
        }

        public func index(after i: AttributedString.Index) -> AttributedString.Index {
            AttributedString.Index(raw: _base._text.index(after: i._raw))
        }

        public func index(before i: AttributedString.Index) -> AttributedString.Index {
            AttributedString.Index(raw: _base._text.index(before: i._raw))
        }

        public subscript(position: AttributedString.Index) -> Character {
            get {
                _base._text[position._raw]
            }
            set {
                let lower = _base._offset(of: position)
                let next = AttributedString.Index(raw: _base._text.index(after: position._raw))
                let upper = _base._offset(of: next)
                let inherited = lower < upper ? _base._attributes[lower] : [:]
                var text = ""
                text.append(newValue)
                let count = text.unicodeScalars.count
                _base._replaceScalarRange(lower: lower, upper: upper, with: text, attributes: Array(repeating: inherited, count: count))
                let delta = count - (upper - lower)
                _range = _range.lowerBound..<(_range.upperBound + delta)
            }
        }

        public subscript(bounds: Range<AttributedString.Index>) -> Slice<CharacterView> {
            get {
                Slice(base: self, bounds: bounds)
            }
            set {
                replaceSubrange(bounds, with: newValue)
            }
        }

        public mutating func replaceSubrange<C: Collection>(_ subrange: Range<AttributedString.Index>, with newElements: C) where C.Element == Character {
            let lower = _base._offset(of: subrange.lowerBound)
            let upper = _base._offset(of: subrange.upperBound)
            var text = ""
            for character in newElements {
                text.append(character)
            }
            let count = text.unicodeScalars.count
            let inherited: [String: AnyHashable]
            if lower < upper {
                inherited = _base._attributes[lower]
            } else if lower > 0 {
                inherited = _base._attributes[lower - 1]
            } else if lower < _base._attributes.count {
                inherited = _base._attributes[lower]
            } else {
                inherited = [:]
            }
            _base._replaceScalarRange(lower: lower, upper: upper, with: text, attributes: Array(repeating: inherited, count: count))
            let delta = count - (upper - lower)
            _range = _range.lowerBound..<(_range.upperBound + delta)
        }
    }
}

extension AttributedString {
    public struct UnicodeScalarView: BidirectionalCollection, RangeReplaceableCollection {
        internal var _base: AttributedString
        internal var _range: Range<Int>

        public init() {
            self._base = AttributedString()
            self._range = 0..<0
        }

        internal init(base: AttributedString, range: Range<Int>) {
            self._base = base
            self._range = range
        }

        public var startIndex: AttributedString.Index {
            _base._index(at: _range.lowerBound)
        }

        public var endIndex: AttributedString.Index {
            _base._index(at: _range.upperBound)
        }

        public func index(after i: AttributedString.Index) -> AttributedString.Index {
            AttributedString.Index(raw: _base._text.unicodeScalars.index(after: i._raw))
        }

        public func index(before i: AttributedString.Index) -> AttributedString.Index {
            AttributedString.Index(raw: _base._text.unicodeScalars.index(before: i._raw))
        }

        public subscript(position: AttributedString.Index) -> UnicodeScalar {
            get {
                _base._text.unicodeScalars[position._raw]
            }
            set {
                let lower = _base._offset(of: position)
                let upper = lower + 1
                let inherited = _base._attributes[lower]
                var text = ""
                text.unicodeScalars.append(newValue)
                _base._replaceScalarRange(lower: lower, upper: upper, with: text, attributes: [inherited])
                _range = _range.lowerBound..<(_range.upperBound + (1 - (upper - lower)))
            }
        }

        public subscript(bounds: Range<AttributedString.Index>) -> Slice<UnicodeScalarView> {
            get {
                Slice(base: self, bounds: bounds)
            }
            set {
                replaceSubrange(bounds, with: newValue)
            }
        }

        public mutating func replaceSubrange<C: Collection>(_ subrange: Range<AttributedString.Index>, with newElements: C) where C.Element == UnicodeScalar {
            let lower = _base._offset(of: subrange.lowerBound)
            let upper = _base._offset(of: subrange.upperBound)
            var text = ""
            for scalar in newElements {
                text.unicodeScalars.append(scalar)
            }
            let count = text.unicodeScalars.count
            let inherited: [String: AnyHashable]
            if lower < upper {
                inherited = _base._attributes[lower]
            } else if lower > 0 {
                inherited = _base._attributes[lower - 1]
            } else if lower < _base._attributes.count {
                inherited = _base._attributes[lower]
            } else {
                inherited = [:]
            }
            _base._replaceScalarRange(lower: lower, upper: upper, with: text, attributes: Array(repeating: inherited, count: count))
            let delta = count - (upper - lower)
            _range = _range.lowerBound..<(_range.upperBound + delta)
        }
    }
}

extension AttributedString {
    public struct Runs: BidirectionalCollection, Equatable, CustomStringConvertible {
        public struct Index: Comparable {
            internal var _offset: Int

            internal init(_ offset: Int) {
                self._offset = offset
            }

            public static func == (lhs: Index, rhs: Index) -> Bool {
                lhs._offset == rhs._offset
            }

            public static func < (lhs: Index, rhs: Index) -> Bool {
                lhs._offset < rhs._offset
            }
        }

        @dynamicMemberLookup
        public struct Run: Equatable, CustomStringConvertible {
            public let range: Range<AttributedString.Index>
            public let attributes: AttributeContainer

            internal init(range: Range<AttributedString.Index>, attributes: AttributeContainer) {
                self.range = range
                self.attributes = attributes
            }

            public subscript<K: AttributedStringKey>(_: K.Type) -> K.Value? {
                attributes[K.self]
            }

            public subscript<K: AttributedStringKey>(dynamicMember keyPath: KeyPath<AttributeDynamicLookup, K>) -> K.Value? {
                self[K.self]
            }

            public subscript<S>(dynamicMember keyPath: KeyPath<AttributeScopes, S.Type>) -> ScopedAttributeContainer<S> where S: AttributeScope {
                ScopedAttributeContainer<S>(storage: .container(attributes))
            }

            public var description: String {
                "\(range): \(attributes)"
            }

            public static func == (lhs: Run, rhs: Run) -> Bool {
                lhs.range == rhs.range && lhs.attributes == rhs.attributes
            }
        }

        internal var _runs: [Run]

        internal init(base: AttributedString, range: Range<Int>) {
            var runs: [Run] = []
            if range.lowerBound < range.upperBound {
                var runStart = range.lowerBound
                var current = base._attributes[runStart]
                var cursor = runStart + 1
                while cursor < range.upperBound {
                    let next = base._attributes[cursor]
                    if next != current {
                        runs.append(Run(
                            range: base._index(at: runStart)..<base._index(at: cursor),
                            attributes: AttributeContainer(values: current)
                        ))
                        runStart = cursor
                        current = next
                    }
                    cursor += 1
                }
                runs.append(Run(
                    range: base._index(at: runStart)..<base._index(at: range.upperBound),
                    attributes: AttributeContainer(values: current)
                ))
            }
            self._runs = runs
        }

        public var startIndex: Index {
            Index(0)
        }

        public var endIndex: Index {
            Index(_runs.count)
        }

        public func index(after i: Index) -> Index {
            Index(i._offset + 1)
        }

        public func index(before i: Index) -> Index {
            Index(i._offset - 1)
        }

        public subscript(position: Index) -> Run {
            precondition(position._offset >= 0 && position._offset < _runs.count, "AttributedString.Runs index out of bounds")
            return _runs[position._offset]
        }

        public subscript(position: AttributedString.Index) -> Run {
            for run in _runs where position >= run.range.lowerBound && position < run.range.upperBound {
                return run
            }
            preconditionFailure("AttributedString index out of bounds")
        }

        public var description: String {
            "[" + _runs.map { $0.description }.joined(separator: ", ") + "]"
        }

        public static func == (lhs: Runs, rhs: Runs) -> Bool {
            lhs._runs == rhs._runs
        }
    }
}

@dynamicMemberLookup
public struct AttributedSubstring: AttributedStringProtocol {
    internal var _base: AttributedString
    internal var _range: Range<Int>

    public init() {
        self._base = AttributedString()
        self._range = 0..<0
    }

    internal init(base: AttributedString, range: Range<Int>) {
        self._base = base
        self._range = range
    }

    internal func _sliced() -> AttributedString {
        _base._slice(lower: _range.lowerBound, upper: _range.upperBound)
    }

    public var base: AttributedString {
        _base
    }

    public var startIndex: AttributedString.Index {
        _base._index(at: _range.lowerBound)
    }

    public var endIndex: AttributedString.Index {
        _base._index(at: _range.upperBound)
    }

    public var characters: AttributedString.CharacterView {
        AttributedString.CharacterView(base: _base, range: _range)
    }

    public var unicodeScalars: AttributedString.UnicodeScalarView {
        AttributedString.UnicodeScalarView(base: _base, range: _range)
    }

    public var runs: AttributedString.Runs {
        AttributedString.Runs(base: _base, range: _range)
    }

    public subscript<K: AttributedStringKey>(_: K.Type) -> K.Value? {
        get {
            _base._attributeValue(K.self, in: _range)
        }
        set {
            _base._setAttributeValue(K.self, value: newValue, in: _range)
        }
    }

    public subscript<K: AttributedStringKey>(dynamicMember keyPath: KeyPath<AttributeDynamicLookup, K>) -> K.Value? {
        get { self[K.self] }
        set { self[K.self] = newValue }
    }

    public subscript<S>(dynamicMember keyPath: KeyPath<AttributeScopes, S.Type>) -> ScopedAttributeContainer<S> where S: AttributeScope {
        get {
            ScopedAttributeContainer<S>(storage: .substring(self))
        }
        _modify {
            var scoped = ScopedAttributeContainer<S>(storage: .substring(self))
            yield &scoped
            if case .substring(let substring) = scoped._storage {
                self = substring
            }
        }
    }

    public subscript<R: RangeExpression>(bounds: R) -> AttributedSubstring where R.Bound == AttributedString.Index {
        get {
            let resolved = bounds.relative(to: characters)
            let lower = _base._offset(of: resolved.lowerBound)
            let upper = _base._offset(of: resolved.upperBound)
            return AttributedSubstring(base: _base, range: lower..<upper)
        }
        set {
            let resolved = bounds.relative(to: characters)
            let lower = _base._offset(of: resolved.lowerBound)
            let upper = _base._offset(of: resolved.upperBound)
            let replacement = AttributedString(newValue)
            _base._replaceScalarRange(lower: lower, upper: upper, with: replacement._text, attributes: replacement._attributes)
            let delta = replacement._attributes.count - (upper - lower)
            _range = _range.lowerBound..<(_range.upperBound + delta)
        }
        _modify {
            let resolved = bounds.relative(to: characters)
            let lower = _base._offset(of: resolved.lowerBound)
            let upper = _base._offset(of: resolved.upperBound)
            var slice = AttributedSubstring(base: _base, range: lower..<upper)
            yield &slice
            let newLength = slice._range.upperBound - slice._range.lowerBound
            _base = slice._base
            _range = _range.lowerBound..<(_range.upperBound + (newLength - (upper - lower)))
        }
    }

    public mutating func setAttributes(_ attributes: AttributeContainer) {
        _base._applySetAttributes(attributes, in: _range)
    }

    public mutating func mergeAttributes(_ attributes: AttributeContainer, mergePolicy: AttributedString.AttributeMergePolicy = .keepNew) {
        _base._applyMergeAttributes(attributes, mergePolicy: mergePolicy, in: _range)
    }

    public mutating func replaceAttributes(_ attributes: AttributeContainer, with others: AttributeContainer) {
        _base._applyReplaceAttributes(attributes, with: others, in: _range)
    }

    public static func == (lhs: AttributedSubstring, rhs: AttributedSubstring) -> Bool {
        let left = lhs._sliced()
        let right = rhs._sliced()
        return left._text == right._text && left._attributes == right._attributes
    }

    public func hash(into hasher: inout Hasher) {
        let slice = _sliced()
        _encoreHash(text: slice._text, attributes: slice._attributes, into: &hasher)
    }
}

@dynamicMemberLookup
public struct ScopedAttributeContainer<S> where S: AttributeScope {
    internal enum Storage {
        case container(AttributeContainer)
        case attributedString(AttributedString)
        case substring(AttributedSubstring)
    }

    internal var _storage: Storage

    internal init(storage: Storage) {
        self._storage = storage
    }

    public subscript<T: AttributedStringKey>(dynamicMember keyPath: KeyPath<S, T>) -> T.Value? {
        get {
            switch _storage {
            case .container(let container):
                return container[T.self]
            case .attributedString(let string):
                return string[T.self]
            case .substring(let substring):
                return substring[T.self]
            }
        }
        set {
            switch _storage {
            case .container(var container):
                container[T.self] = newValue
                _storage = .container(container)
            case .attributedString(var string):
                string[T.self] = newValue
                _storage = .attributedString(string)
            case .substring(var substring):
                substring[T.self] = newValue
                _storage = .substring(substring)
            }
        }
    }
}

extension AttributedStringProtocol {
    public var description: String {
        String(characters)
    }

    public static func == <RHS>(lhs: Self, rhs: RHS) -> Bool where RHS: AttributedStringProtocol {
        let left = lhs._encoreSnapshot()
        let right = rhs._encoreSnapshot()
        return left._text == right._text && left._attributes == right._attributes
    }

    public func hash(into hasher: inout Hasher) {
        let snapshot = _encoreSnapshot()
        _encoreHash(text: snapshot._text, attributes: snapshot._attributes, into: &hasher)
    }

    public func settingAttributes(_ attributes: AttributeContainer) -> AttributedString {
        var result = _encoreSnapshot()
        result.setAttributes(attributes)
        return result
    }

    public func mergingAttributes(_ attributes: AttributeContainer, mergePolicy: AttributedString.AttributeMergePolicy = .keepNew) -> AttributedString {
        var result = _encoreSnapshot()
        result.mergeAttributes(attributes, mergePolicy: mergePolicy)
        return result
    }

    public func replacingAttributes(_ attributes: AttributeContainer, with others: AttributeContainer) -> AttributedString {
        var result = _encoreSnapshot()
        result.replaceAttributes(attributes, with: others)
        return result
    }

    public func index(afterCharacter i: AttributedString.Index) -> AttributedString.Index {
        characters.index(after: i)
    }

    public func index(beforeCharacter i: AttributedString.Index) -> AttributedString.Index {
        characters.index(before: i)
    }

    public func index(_ i: AttributedString.Index, offsetByCharacters distance: Int) -> AttributedString.Index {
        characters.index(i, offsetBy: distance)
    }

    public func index(afterUnicodeScalar i: AttributedString.Index) -> AttributedString.Index {
        unicodeScalars.index(after: i)
    }

    public func index(beforeUnicodeScalar i: AttributedString.Index) -> AttributedString.Index {
        unicodeScalars.index(before: i)
    }

    public func index(_ i: AttributedString.Index, offsetByUnicodeScalars distance: Int) -> AttributedString.Index {
        unicodeScalars.index(i, offsetBy: distance)
    }

    public func index(afterRun i: AttributedString.Index) -> AttributedString.Index {
        for run in runs where i >= run.range.lowerBound && i < run.range.upperBound {
            return run.range.upperBound
        }
        return endIndex
    }

    public func index(beforeRun i: AttributedString.Index) -> AttributedString.Index {
        for run in runs.reversed() where i > run.range.lowerBound && i <= run.range.upperBound {
            return run.range.lowerBound
        }
        return startIndex
    }

    public func index(_ i: AttributedString.Index, offsetByRuns distance: Int) -> AttributedString.Index {
        var result = i
        if distance >= 0 {
            for _ in 0..<distance {
                result = index(afterRun: result)
            }
        } else {
            for _ in 0..<(-distance) {
                result = index(beforeRun: result)
            }
        }
        return result
    }

    public func range<T: StringProtocol>(of stringToFind: T, options: String.CompareOptions = [], locale: Locale? = nil) -> Range<AttributedString.Index>? {
        let text = String(characters)
        guard let found = text.range(of: stringToFind, options: options, locale: locale) else {
            return nil
        }
        return Range<AttributedString.Index>(found, in: self)
    }

    internal func _encoreSnapshot() -> AttributedString {
        let text = String(characters)
        let scalarCount = text.unicodeScalars.count
        var attributes = Array(repeating: [String: AnyHashable](), count: scalarCount)
        for run in runs {
            guard let lower = _encoreAttributedScalarOffset(run.range.lowerBound, in: self),
                  let upper = _encoreAttributedScalarOffset(run.range.upperBound, in: self) else {
                continue
            }
            let lo = Swift.max(0, lower)
            let hi = Swift.min(scalarCount, upper)
            if lo < hi {
                for index in lo..<hi {
                    attributes[index] = run.attributes._values
                }
            }
        }
        return AttributedString(text: text, attributes: attributes)
    }
}

extension AttributedString.Index {
    public init?<S: AttributedStringProtocol>(_ sourcePosition: String.Index, within target: S) {
        let text = String(target.characters)
        guard let offset = _encoreStringScalarOffset(sourcePosition, in: text),
              let index = _encoreAttributedIndex(atScalarOffset: offset, in: target) else {
            return nil
        }
        self = index
    }
}

extension String.Index {
    public init?<S: StringProtocol>(_ sourcePosition: AttributedString.Index, within target: S) {
        let scalars = target.unicodeScalars
        var cursor = target.startIndex
        while true {
            if cursor == sourcePosition._raw {
                self = cursor
                return
            }
            if cursor >= target.endIndex {
                return nil
            }
            cursor = scalars.index(after: cursor)
        }
    }
}

extension String {
    // The SDK inlines String.init(_:) through this entry point.
    public init(_characters characters: AttributedString.CharacterView) {
        self.init(characters)
    }

    public init(_ characters: AttributedString.CharacterView) {
        var text = ""
        for character in characters {
            text.append(character)
        }
        self = text
    }

    public init(_ characters: Slice<AttributedString.CharacterView>) {
        var text = ""
        for character in characters {
            text.append(character)
        }
        self = text
    }
}

extension NSRange {
    public init<R, S>(_ region: R, in target: S) where R: RangeExpression, S: AttributedStringProtocol, R.Bound == AttributedString.Index {
        let resolved = region.relative(to: target.characters)
        let text = String(target.characters)
        guard let lower = _encoreAttributedScalarOffset(resolved.lowerBound, in: target),
              let upper = _encoreAttributedScalarOffset(resolved.upperBound, in: target),
              let utf16Lower = _encoreUTF16Offset(forScalarOffset: lower, in: text),
              let utf16Upper = _encoreUTF16Offset(forScalarOffset: upper, in: text) else {
            preconditionFailure("NSRange region out of bounds for AttributedString")
        }
        self.init(location: utf16Lower, length: utf16Upper - utf16Lower)
    }
}

extension Range where Bound == AttributedString.Index {
    public init?<S>(_ range: NSRange, in string: S) where S: AttributedStringProtocol {
        guard range.location >= 0, range.length >= 0 else { return nil }
        let text = String(string.characters)
        let end = range.location + range.length
        guard end >= range.location, end <= text.utf16.count else { return nil }
        guard let lower = _encoreScalarOffset(forUTF16Offset: range.location, in: text),
              let upper = _encoreScalarOffset(forUTF16Offset: end, in: text),
              let lowerIndex = _encoreAttributedIndex(atScalarOffset: lower, in: string),
              let upperIndex = _encoreAttributedIndex(atScalarOffset: upper, in: string) else {
            return nil
        }
        self = lowerIndex..<upperIndex
    }

    public init?<R, S>(_ region: R, in attributedString: S) where R: RangeExpression, S: AttributedStringProtocol, R.Bound == String.Index {
        let text = String(attributedString.characters)
        let resolved = region.relative(to: text)
        guard resolved.lowerBound >= text.startIndex,
              resolved.upperBound <= text.endIndex,
              resolved.lowerBound <= resolved.upperBound,
              let lower = _encoreStringScalarOffset(resolved.lowerBound, in: text),
              let upper = _encoreStringScalarOffset(resolved.upperBound, in: text),
              let lowerIndex = _encoreAttributedIndex(atScalarOffset: lower, in: attributedString),
              let upperIndex = _encoreAttributedIndex(atScalarOffset: upper, in: attributedString) else {
            return nil
        }
        self = lowerIndex..<upperIndex
    }
}

extension Range where Bound == String.Index {
    public init?<R, S>(_ region: R, in string: S) where R: RangeExpression, S: StringProtocol, R.Bound == AttributedString.Index {
        let temporary = AttributedString(String(string))
        let resolved = region.relative(to: temporary.characters)
        guard resolved.lowerBound >= temporary.startIndex,
              resolved.upperBound <= temporary.endIndex,
              resolved.lowerBound <= resolved.upperBound,
              let lower = _encoreAttributedScalarOffset(resolved.lowerBound, in: temporary),
              let upper = _encoreAttributedScalarOffset(resolved.upperBound, in: temporary),
              let lowerIndex = _encoreStringIndex(atScalarOffset: lower, in: string),
              let upperIndex = _encoreStringIndex(atScalarOffset: upper, in: string) else {
            return nil
        }
        self = lowerIndex..<upperIndex
    }
}

extension AttributeContainer {
    public init(_ dictionary: [NSAttributedString.Key: Any]) {
        var values: [String: AnyHashable] = [:]
        for (key, value) in dictionary {
            if let hashable = value as? AnyHashable {
                values[key.rawValue] = hashable
            }
        }
        self.init(values: values)
    }
}

extension Dictionary where Key == NSAttributedString.Key, Value == Any {
    public init(_ container: AttributeContainer) {
        var result: [NSAttributedString.Key: Any] = [:]
        for (name, value) in container._values {
            result[NSAttributedString.Key(rawValue: name)] = value.base
        }
        self = result
    }
}

extension NSAttributedString {
    public convenience init(_ attrStr: AttributedString) {
        let mutable = NSMutableAttributedString(string: attrStr._text)
        for run in attrStr.runs {
            let lower = attrStr._offset(of: run.range.lowerBound)
            let upper = attrStr._offset(of: run.range.upperBound)
            guard let utf16Lower = attrStr._utf16Offset(forScalarOffset: lower),
                  let utf16Upper = attrStr._utf16Offset(forScalarOffset: upper) else {
                continue
            }
            var attributes: [NSAttributedString.Key: Any] = [:]
            for (name, value) in run.attributes._values {
                attributes[NSAttributedString.Key(rawValue: name)] = value.base
            }
            mutable.addAttributes(attributes, range: NSRange(location: utf16Lower, length: utf16Upper - utf16Lower))
        }
        self.init(attributedString: mutable)
    }
}

extension AttributedString {
    public init(_ nsStr: NSAttributedString) {
        let text = nsStr.string
        let scalarCount = text.unicodeScalars.count
        var attributes = Array(repeating: [String: AnyHashable](), count: scalarCount)
        let length = nsStr.length
        var location = 0
        while location < length {
            var effective = NSRange(location: 0, length: 0)
            let dictionary = nsStr.attributes(at: location, effectiveRange: &effective)
            let next = NSMaxRange(effective)
            if effective.length == 0 || next <= location {
                break
            }
            if let lower = _encoreScalarOffset(forUTF16Offset: effective.location, in: text),
               let upper = _encoreScalarOffset(forUTF16Offset: next, in: text) {
                var converted: [String: AnyHashable] = [:]
                for (key, value) in dictionary {
                    if let hashable = value as? AnyHashable {
                        converted[key.rawValue] = hashable
                    }
                }
                if lower < upper {
                    for index in lower..<upper where index < attributes.count {
                        attributes[index] = converted
                    }
                }
            }
            location = next
        }
        self.init(text: text, attributes: attributes)
    }
}

internal func _encoreHash(values: [String: AnyHashable], into hasher: inout Hasher) {
    hasher.combine(values.count)
    for key in values.keys.sorted() {
        hasher.combine(key)
        if let value = values[key] {
            hasher.combine(value)
        }
    }
}

internal func _encoreHash(text: String, attributes: [[String: AnyHashable]], into hasher: inout Hasher) {
    hasher.combine(text)
    hasher.combine(attributes.count)
    for values in attributes {
        _encoreHash(values: values, into: &hasher)
    }
}

internal func _encoreStringScalarOffset<S: StringProtocol>(_ position: String.Index, in string: S) -> Int? {
    guard position >= string.startIndex, position <= string.endIndex else { return nil }
    let scalars = string.unicodeScalars
    var cursor = string.startIndex
    var offset = 0
    while true {
        if cursor == position { return offset }
        if cursor >= string.endIndex { return nil }
        cursor = scalars.index(after: cursor)
        offset += 1
    }
}

internal func _encoreStringIndex<S: StringProtocol>(atScalarOffset offset: Int, in string: S) -> String.Index? {
    guard offset >= 0 else { return nil }
    let scalars = string.unicodeScalars
    var cursor = string.startIndex
    var remaining = offset
    while remaining > 0 {
        if cursor >= string.endIndex { return nil }
        cursor = scalars.index(after: cursor)
        remaining -= 1
    }
    return cursor
}

internal func _encoreAttributedScalarOffset<S: AttributedStringProtocol>(_ position: AttributedString.Index, in target: S) -> Int? {
    guard position >= target.startIndex, position <= target.endIndex else { return nil }
    let scalars = target.unicodeScalars
    var cursor = target.startIndex
    var offset = 0
    while true {
        if cursor == position { return offset }
        if cursor >= target.endIndex { return nil }
        cursor = scalars.index(after: cursor)
        offset += 1
    }
}

internal func _encoreAttributedIndex<S: AttributedStringProtocol>(atScalarOffset offset: Int, in target: S) -> AttributedString.Index? {
    guard offset >= 0 else { return nil }
    let scalars = target.unicodeScalars
    var cursor = target.startIndex
    var remaining = offset
    while remaining > 0 {
        if cursor >= target.endIndex { return nil }
        cursor = scalars.index(after: cursor)
        remaining -= 1
    }
    return cursor
}

internal func _encoreScalarOffset(forUTF16Offset target: Int, in text: String) -> Int? {
    guard target >= 0 else { return nil }
    var utf16 = 0
    var scalar = 0
    for item in text.unicodeScalars {
        if utf16 == target { return scalar }
        if utf16 > target { return nil }
        utf16 += item.value <= 0xFFFF ? 1 : 2
        scalar += 1
    }
    return utf16 == target ? scalar : nil
}

internal func _encoreUTF16Offset(forScalarOffset target: Int, in text: String) -> Int? {
    guard target >= 0 else { return nil }
    var utf16 = 0
    var scalar = 0
    for item in text.unicodeScalars {
        if scalar == target { return utf16 }
        utf16 += item.value <= 0xFFFF ? 1 : 2
        scalar += 1
    }
    return scalar == target ? utf16 : nil
}
