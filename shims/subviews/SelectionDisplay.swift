import UIKit

// UITextSelectionDisplayInteraction (iOS 17): the cursor, the marked text and its two handles for a view that draws its text itself, such as the
// terminal of Termius (issues 168 and 177). What to draw comes from the view's UITextInput. UITextView has a selection of its own on iOS 15 and 16:
// none of its interactions may pass for this class.
@objc(UITextSelectionDisplayInteraction)
public final class EncoreSelectionDisplayInteraction: NSObject, UIInteraction {
    public private(set) weak var view: UIView?
    @objc public private(set) weak var textInput: (any UITextInput)?
    @objc public private(set) weak var delegate: AnyObject?
    @objc(activated) public var isActivated: Bool {
        @objc(isActivated) get { active }
        @objc(setActivated:) set { if active != newValue { active = newValue; layoutManagedSubviews() } }
    }
    private var active = false
    @objc public var cursorView: UIView = EncoreCursorView() { didSet { replaced(oldValue, cursorView) } }
    @objc public var highlightView: UIView = EncoreHighlightView() { didSet { replaced(oldValue, highlightView) } }
    @objc public var handleViews: [UIView] = [EncoreHandleView(.top), EncoreHandleView(.bottom)] {
        didSet { oldValue.forEach { $0.removeFromSuperview() }; layoutManagedSubviews() }
    }
    private var isWaiting = false

    @objc(initWithTextInput:delegate:)
    public init(textInput: any UITextInput, delegate: AnyObject?) {
        self.textInput = textInput
        self.delegate = delegate
        super.init()
    }

    public func willMove(to view: UIView?) {
        if view == nil { managed.forEach { $0.removeFromSuperview() } }
    }
    public func didMove(to view: UIView?) {
        self.view = view
        layoutManagedSubviews()
    }

    @objc public func setNeedsSelectionUpdate() {
        guard !isWaiting else { return }
        isWaiting = true
        DispatchQueue.main.async { [weak self] in
            self?.isWaiting = false
            self?.layoutManagedSubviews()
        }
    }

    @objc public func layoutManagedSubviews() {
        guard let view, isActivated, let input = textInput, let range = input.selectedTextRange else {
            managed.forEach { $0.isHidden = true }
            return
        }
        // The marked text can go below the view's own text.
        let below = NSSelectorFromString("selectionContainerViewBelowTextForSelectionDisplayInteraction:")
        let container = delegate.flatMap { $0.responds(to: below) ? $0.perform(below, with: self)?.takeUnretainedValue() as? UIView : nil } ?? view
        let source = input.textInputView ?? view
        if highlightView.superview !== container { container.insertSubview(highlightView, at: 0) }
        for one in [cursorView] + handleViews where one.superview !== view { view.addSubview(one) }

        cursorView.isHidden = !range.isEmpty
        highlightView.isHidden = range.isEmpty
        handleViews.forEach { $0.isHidden = range.isEmpty }
        if range.isEmpty {
            let caret = input.caretRect(for: range.start)
            cursorView.isHidden = caret.isNull || caret.isInfinite || caret.isEmpty && caret.height == 0
            if !cursorView.isHidden { cursorView.frame = source.convert(caret, to: view) }
            return
        }
        highlightView.frame = container.bounds
        let rects = input.selectionRects(for: range)
        let setRects = NSSelectorFromString("setSelectionRects:")
        if let own = highlightView as? EncoreHighlightView {
            own.show(rects.map { source.convert($0.rect, to: container) })
        } else if highlightView.responds(to: setRects) {
            highlightView.perform(setRects, with: rects)
        }
        let ends = [rects.first { $0.containsStart } ?? rects.first, rects.last { $0.containsEnd } ?? rects.last]
        for (handle, end) in zip(handleViews, ends) {
            guard let end else { handle.isHidden = true; continue }
            let line = source.convert(end.rect, to: view)
            let isStart = end === ends[0] && handle === handleViews.first
            handle.frame = CGRect(x: (isStart ? line.minX : line.maxX) - 6, y: line.minY - (isStart ? 12 : 0), width: 12, height: line.height + 12)
        }
    }

    private var managed: [UIView] { [cursorView, highlightView] + handleViews }
    private func replaced(_ old: UIView, _ new: UIView) {
        guard old !== new else { return }
        old.removeFromSuperview()
        layoutManagedSubviews()
    }
}

/// UITextCursorView
private final class EncoreCursorView: UIView {
    @objc(blinking) var isBlinking: Bool {
        @objc(isBlinking) get { blinks }
        @objc(setBlinking:) set { blinks = newValue; resetBlinkAnimation() }
    }
    private var blinks = true
    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        layer.cornerRadius = 1
        tintColorDidChange()
    }
    required init?(coder: NSCoder) { nil }
    override func tintColorDidChange() { backgroundColor = tintColor }
    override func didMoveToWindow() { super.didMoveToWindow(); resetBlinkAnimation() }
    override var frame: CGRect { didSet { if frame != oldValue { resetBlinkAnimation() } } }
    @objc func resetBlinkAnimation() {
        layer.removeAnimation(forKey: "blink")
        guard isBlinking, window != nil else { return }
        let blink = CAKeyframeAnimation(keyPath: "opacity")
        blink.values = [1, 1, 0, 0, 1]
        blink.keyTimes = [0, 0.5, 0.6, 0.9, 1]
        blink.duration = 1
        blink.repeatCount = .infinity
        layer.add(blink, forKey: "blink")
    }
}

/// UITextSelectionHighlightView
private final class EncoreHighlightView: UIView {
    @objc var selectionRects: [UITextSelectionRect] = [] { didSet { show(selectionRects.map(\.rect)) } }
    private var marks: [CGRect] = []
    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
    }
    required init?(coder: NSCoder) { nil }
    func show(_ marks: [CGRect]) { self.marks = marks.filter { !$0.isNull && !$0.isInfinite }; setNeedsDisplay() }
    override func tintColorDidChange() { setNeedsDisplay() }
    override func draw(_ rect: CGRect) {
        tintColor.withAlphaComponent(0.2).setFill()
        marks.forEach { UIRectFillUsingBlendMode($0, .normal) }
    }
}

/// UITextSelectionHandleView: a line as high as the text, with a knob above the start or below the end
private final class EncoreHandleView: UIView {
    @objc var direction: NSDirectionalRectEdge { didSet { setNeedsDisplay() } }
    @objc(vertical) var isVertical: Bool { @objc(isVertical) get { direction == .top || direction == .bottom } }
    @objc var customShape: UIBezierPath? { didSet { setNeedsDisplay() } }
    init(_ direction: NSDirectionalRectEdge) {
        self.direction = direction
        super.init(frame: .zero)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        isUserInteractionEnabled = false
    }
    required init?(coder: NSCoder) { nil }
    @objc func preferredFrameForRect(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.midX - 6, y: rect.minY - (direction == .top ? 12 : 0), width: 12, height: rect.height + 12)
    }
    override func tintColorDidChange() { setNeedsDisplay() }
    override func draw(_ rect: CGRect) {
        tintColor.setFill()
        if let customShape { return customShape.fill() }
        let top = direction == .top
        UIBezierPath(ovalIn: CGRect(x: bounds.midX - 5, y: top ? 1 : bounds.maxY - 11, width: 10, height: 10)).fill()
        UIRectFill(CGRect(x: bounds.midX - 1, y: top ? 8 : 0, width: 2, height: bounds.height - 8))
    }
}
