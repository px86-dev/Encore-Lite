#if ENCORE_MOBILE
import UIKit

// A SwiftUI placeholder can stay visible over a hosted UIKit editor on
// iOS 16. Only track the single passive drawing at the insertion edge of an
// editable field. Do not inspect the text.
@MainActor final class HostedEditorObserver: NSObject {
    private weak var owner: UIViewController?
    private weak var field: UITextView?
    private weak var hint: UIView?
    private var hiddenByUs = false
    private var lineLimit: NSKeyValueObservation?
    private var pending: DispatchWorkItem?
    private var presentationCheck: DispatchWorkItem?
    private var keyboard: CGRect?

    init(owner: UIViewController) {
        self.owner = owner
        super.init()
        let center = NotificationCenter.default
        for name in [UITextView.textDidBeginEditingNotification,
                     UITextView.textDidChangeNotification,
                     UITextView.textDidEndEditingNotification] {
            center.addObserver(self, selector: #selector(edit(_:)), name: name, object: nil)
        }
        for name in [UIResponder.keyboardDidShowNotification, UIResponder.keyboardDidChangeFrameNotification,
                     UIResponder.keyboardDidHideNotification] {
            center.addObserver(self, selector: #selector(keyboardChanged(_:)), name: name, object: nil)
        }
        center.addObserver(self, selector: #selector(windowShown(_:)), name: UIWindow.didBecomeVisibleNotification,
                           object: nil)
    }

    @objc private func keyboardChanged(_ notification: Notification) {
        keyboard = notification.name == UIResponder.keyboardDidHideNotification ? nil :
            notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
        resample()
    }

    // A transient window can receive a zero-sized keyboard layout guide on
    // iOS 16. Use the editor's screen coordinates once presentation settles.
    @objc private func windowShown(_ notification: Notification) {
        guard keyboard != nil, let panelWindow = notification.object as? UIWindow,
              panelWindow.windowScene === field?.window?.windowScene else { return }
        checkPresentation()
        guard panelWindow.windowLevel > .normal, panelWindow.windowLevel < .statusBar else { return }
        // SwiftUI can reapply the original frame when UIKit finishes
        // animating the presentation. Recheck only during this first layout.
        for delay in [350, 900, 1400] {
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(delay)) { [weak self, weak panelWindow] in
                guard let self, let panelWindow else { return }
                self.fitPanel(in: panelWindow)
            }
        }
    }

    // On a first presentation the window can become visible before UIKit
    // attaches the sheet. A reused window can omit that notification entirely.
    // Check at transition completion and once after focus has settled.
    private func checkPresentation() {
        guard let field, field.isFirstResponder, keyboard != nil, presentationCheck == nil else { return }
        let check: @MainActor @Sendable () -> Void = { [weak self, weak field] in
            guard let self, let field, let keyboard = self.keyboard,
                  let sheet = self.owner?.presentedViewController else { return }
            self.dismissCoveredEditor(field, behind: sheet, keyboard: keyboard)
        }
        let work = DispatchWorkItem { [weak self] in
            self?.presentationCheck = nil
            check()
        }
        presentationCheck = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(800), execute: work)
        owner?.presentedViewController?.transitionCoordinator?.animate(alongsideTransition: nil) { context in
            if !context.isCancelled { DispatchQueue.main.async(execute: check) }
        }
    }

    private func dismissCoveredEditor(_ editor: UITextView, behind sheet: UIViewController, keyboard: CGRect) {
        guard let owner, owner.presentedViewController === sheet, field === editor,
              editor.isEditable, !editor.isSecureTextEntry, editor.isFirstResponder,
              let window = editor.window, window.isKeyWindow, let content = sheet.viewIfLoaded,
              content.window === window, !content.isHidden, !editor.isDescendant(of: content),
              !sheet.isBeingDismissed, !sheet.isBeingPresented else { return }
        let box = editor.convert(editor.bounds, to: window)
        let cover: CGRect?
        switch sheet.modalPresentationStyle {
        case .pageSheet, .formSheet:
            cover = nil
        case .overFullScreen:
            // A pass-through overlay can intentionally keep the field active.
            let point = window.convert(CGPoint(x: box.midX, y: box.midY), to: content)
            guard content.alpha == 1, let hit = content.hitTest(point, with: nil), hit !== content else { return }
            cover = window.bounds
        default: return
        }
        let frame = window.convert(keyboard, from: window.screen.coordinateSpace)
        if EditorGeometry.obscuresSheet(content.convert(content.bounds, to: window),
                                        editor: box, keyboard: frame, coveringWindow: cover) {
            editor.resignFirstResponder()
        }
    }

    private func fitPanel(in window: UIWindow) {
        guard let keyboard, let field, field.isFirstResponder, !field.isSecureTextEntry,
              let main = field.window, main.isKeyWindow, window.windowScene === main.windowScene,
              !window.isKeyWindow, !window.isHidden, window.alpha == 1,
              Bundle(for: type(of: window)).bundlePath.hasPrefix(Bundle.main.bundlePath + "/") ||
                Bundle(for: type(of: window)) == Bundle.main else { return }
        let frame = window.convert(keyboard, from: window.screen.coordinateSpace)
        let safe = window.bounds.inset(by: main.safeAreaInsets)
        var matches: [(UIView, CGRect)] = []
        for parent in window.subviews where !parent.isHidden && parent.isUserInteractionEnabled {
            for panel in parent.subviews where !panel.isHidden && panel.isUserInteractionEnabled {
                let box = panel.convert(panel.bounds, to: window)
                guard panel.transform.isIdentity, panel.layer.cornerRadius > 0,
                      let target = EditorGeometry.aboveKeyboard(box, safeArea: safe, keyboard: frame),
                      containsFittingScroll(panel, size: box.size) else { continue }
                matches.append((panel, window.convert(target, to: parent)))
            }
        }
        guard matches.count == 1, let (panel, target) = matches.first else { return }
        // Preserve the original bounds, including fractional scroll heights.
        UIView.performWithoutAnimation { panel.center.y += target.minY - panel.frame.minY }
    }

    private func containsFittingScroll(_ view: UIView, size: CGSize) -> Bool {
        if let scroll = view as? UIScrollView {
            return !(scroll is UITextView) && EditorGeometry.matchesSize(scroll.bounds.size, size)
                && EditorGeometry.matchesSize(scroll.contentSize, size)
        }
        return view.subviews.contains { !$0.isHidden && containsFittingScroll($0, size: size) }
    }

    @objc private func edit(_ notification: Notification) {
        guard let editor = notification.object as? UITextView,
              let root = owner?.viewIfLoaded, editor.isDescendant(of: root),
              editor.isEditable, !editor.isSecureTextEntry else { return }
        if editor !== field {
            guard editor.isFirstResponder else { return }
            restore()
            hint = nil
            field = editor
        }
        resample()
        // SwiftUI may replace the placeholder when it measures a new line.
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.resample() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(100), execute: work)
    }

    // A compact measurement can leave the backing text container capped
    // at one line, even while the editor is trying to grow. Repair only
    // an invalid caret in a hosted editor. No text or selection changes.
    private func checkLineLimit(_ editor: UITextView) {
        guard lineLimit == nil, editor.isFirstResponder, editor.hasText,
              editor.textContainer.maximumNumberOfLines == 1,
              let host = hostingView(of: editor), host.window != nil else { return }
        let first = editor.caretRect(for: editor.beginningOfDocument)
        let last = editor.caretRect(for: editor.endOfDocument)
        let padding = editor.textContainerInset.top + editor.textContainerInset.bottom
        guard EditorGeometry.hasClippedCaret(first: first, last: last, height: editor.bounds.height - padding,
                                             contentHeight: editor.contentSize.height,
                                             padding: editor.isScrollEnabled ? padding : 0) else { return }
        let box = editor.textContainer
        lineLimit = box.observe(\.maximumNumberOfLines, options: [.new]) { box, change in
            if change.newValue == 1 { box.maximumNumberOfLines = 0 }
        }
        box.maximumNumberOfLines = 0
        editor.invalidateIntrinsicContentSize()
        editor.setNeedsLayout()
    }

    private func restore() {
        if lineLimit != nil {
            lineLimit = nil
            if field?.textContainer.maximumNumberOfLines == 0 { field?.textContainer.maximumNumberOfLines = 1 }
        }
        restoreHint()
    }

    private func restoreHint() {
        if hiddenByUs { hint?.isHidden = false }
        hiddenByUs = false
    }

    func resample() {
        guard let field, field.window != nil else { return }
        if owner?.presentedViewController != nil { checkPresentation() }
        checkLineLimit(field)
        if !field.hasText {
            restore()
            if field.isFirstResponder { hint = placeholder(in: field) }
            return
        }
        if hiddenByUs, let hint, hint.isHidden, hint.window === field.window { return }
        guard field.isFirstResponder, let match = placeholder(in: field) else { return }
        if hint !== match { restoreHint() }
        hint = match
        match.isHidden = true
        hiddenByUs = true
    }

    private func hostingView(of editor: UITextView) -> UIView? {
        var parent = editor.superview
        while let host = parent {
            if String(describing: type(of: host)).hasPrefix("_UIHostingView") { return host }
            parent = host.superview
        }
        return nil
    }

    private func placeholder(in editor: UITextView) -> UIView? {
        let position = editor.caretRect(for: editor.beginningOfDocument)
        guard position.height > 0, position.midX.isFinite, position.midY.isFinite else { return nil }
        guard let host = hostingView(of: editor) else { return nil }
        let box = editor.convert(editor.bounds, to: host)
        let caret = editor.convert(position, to: host)
        let matches = host.subviews.filter { view in
            let rect = view.frame
            guard !view.isUserInteractionEnabled, !view.isHidden, view.alpha > 0,
                  EditorGeometry.matches(rect, in: box, caret: caret, restored: editor.hasText),
                  String(describing: type(of: view)) == "CGDrawingView" else { return false }
            return true
        }
        return matches.count == 1 ? matches[0] : nil
    }
}

// An eager WindowGroup can contain an editing form even when none of its
// observed models have changed. Listen for focus once per SwiftUI app.
#if ENCORE_IOS15
@objc(EncoreHostedInputObserver)
#endif
@MainActor final class HostedInputObserver: NSObject {
    static let shared = HostedInputObserver()
    private weak var focusedInput: UITextField?
    private var reveal: DispatchWorkItem?
    private var keyboard: CGRect?

    #if ENCORE_IOS15
    private weak var composer: UITextView?
    private weak var pendingSheet: UIViewController?
    private let backgroundTap = ComposerBackgroundTap()

    @objc static func observeSheetEditors() {
        for name in [UITextView.textDidBeginEditingNotification, UITextView.textDidEndEditingNotification] {
            NotificationCenter.default.addObserver(shared, selector: #selector(composerFocusChanged(_:)),
                                                   name: name, object: nil)
        }
    }

    @objc private func composerFocusChanged(_ notification: Notification) {
        guard let editor = notification.object as? UITextView else { return }
        if notification.name == UITextView.textDidEndEditingNotification {
            guard composer === editor else { return }
            composer = nil
        } else {
            guard editor.isEditable, !editor.isSecureTextEntry else { return }
            composer = editor
        }
        updateBackgroundTap()
    }

    private func updateBackgroundTap() {
        var owner = composer?.window?.rootViewController
        while let sheet = owner?.presentedViewController { owner = sheet }
        guard let composer, let keyboard, let window = composer.window, window.isKeyWindow,
              window.windowLevel == .normal, let root = owner?.viewIfLoaded,
              composer.isDescendant(of: root) else {
            backgroundTap.stop()
            return
        }
        backgroundTap.watch(composer, in: root, keyboard: root.convert(keyboard, from: window.screen.coordinateSpace))
    }

    @objc static func checkSheet(_ sheet: UIViewController) {
        guard sheet.modalPresentationStyle == .pageSheet, sheet !== shared.pendingSheet,
              let editor = shared.composer, editor.isFirstResponder, shared.keyboard != nil else { return }
        shared.pendingSheet = sheet
        let check: @MainActor @Sendable () -> Void = { [weak sheet, weak editor] in
            guard let sheet, shared.pendingSheet === sheet else { return }
            shared.pendingSheet = nil
            guard let editor, editor === shared.composer, let keyboard = shared.keyboard else { return }
            shared.revealSheet(sheet, editor: editor, keyboard: keyboard)
        }
        let scheduled = sheet.transitionCoordinator?.animate(alongsideTransition: nil) { [weak sheet] context in
            if context.isCancelled {
                if shared.pendingSheet === sheet { shared.pendingSheet = nil }
            } else {
                DispatchQueue.main.async(execute: check)
            }
        }
        if scheduled != true {
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(sheet.isBeingPresented ? 650 : 0),
                                          execute: check)
        }
    }

    private func revealSheet(_ sheet: UIViewController, editor: UITextView, keyboard: CGRect) {
        guard editor.isFirstResponder, editor.isEditable, !editor.isSecureTextEntry,
              let window = editor.window, window.isKeyWindow, window.windowLevel == .normal,
              window.windowScene?.activationState == .foregroundActive,
              let owner = window.rootViewController, owner.presentedViewController === sheet,
              let root = owner.viewIfLoaded, editor.isDescendant(of: root),
              !sheet.isBeingPresented, !sheet.isBeingDismissed, sheet.presentedViewController == nil,
              let content = sheet.viewIfLoaded, content.window === window, !content.isHidden,
              !editor.isDescendant(of: content) else { return }
        let box = editor.convert(editor.bounds, to: window)
        let frame = window.convert(keyboard, from: window.screen.coordinateSpace)
        guard EditorGeometry.hidesBottomSheet(content.convert(content.bounds, to: window),
                                              editor: box, keyboard: frame, window: window.bounds),
              let hit = window.hitTest(CGPoint(x: box.midX, y: box.midY), with: nil),
              NSStringFromClass(type(of: hit)) == "UIDimmingView",
              hit.superview === sheet.presentationController?.presentedView?.superview else { return }
        editor.resignFirstResponder()
    }
    #endif

    private override init() {
        super.init()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(focused(_:)), name: UITextField.textDidBeginEditingNotification,
                           object: nil)
        for name in [UIResponder.keyboardDidShowNotification, UIResponder.keyboardDidChangeFrameNotification,
                     UIResponder.keyboardDidHideNotification] {
            center.addObserver(self, selector: #selector(keyboardChanged(_:)), name: name, object: nil)
        }
    }

    @objc private func keyboardChanged(_ notification: Notification) {
        keyboard = notification.name == UIResponder.keyboardDidHideNotification ? nil :
            notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
        #if ENCORE_IOS15
        updateBackgroundTap()
        #endif
        scheduleReveal()
    }

    @objc private func focused(_ notification: Notification) {
        guard let input = notification.object as? UITextField, !input.isSecureTextEntry,
              input.window?.isKeyWindow == true else { return }
        focusedInput = input
        scheduleReveal()
    }

    private func scheduleReveal() {
        reveal?.cancel()
        guard keyboard != nil, let input = focusedInput, input.isFirstResponder else { return }
        let work = DispatchWorkItem { [weak self, weak input] in
            guard let self, let input, input === self.focusedInput else { return }
            self.revealInput(input)
        }
        reveal = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(150), execute: work)
    }

    private func revealInput(_ input: UITextField) {
        guard let keyboard, input.isFirstResponder, !input.isSecureTextEntry,
              let window = input.window, window.isKeyWindow, window.windowLevel == .normal else { return }
        let field = input.convert(input.bounds, to: window)
        var control = field
        var parent = input.superview
        while let view = parent {
            let box = view.convert(view.bounds, to: window)
            if let scroll = view as? UIScrollView {
                guard let host = scroll.superview, String(describing: type(of: host)).hasPrefix("_UIHostingView"),
                      scroll.isScrollEnabled, !scroll.isPagingEnabled, !scroll.isTracking,
                      !scroll.isDragging, !scroll.isDecelerating, scroll.zoomScale == 1 else { return }
                let inset = scroll.adjustedContentInset
                let viewport = box.intersection(window.bounds).inset(by: UIEdgeInsets(top: inset.top, left: 0,
                                                                                    bottom: 0, right: 0))
                let keys = window.convert(keyboard, from: window.screen.coordinateSpace)
                let available = scroll.contentSize.height + inset.bottom - scroll.bounds.maxY
                guard let lift = EditorGeometry.fieldLift(control, viewport: viewport,
                                                          keyboard: keys, available: available) else { return }
                var target = scroll.contentOffset
                target.y += lift
                scroll.setContentOffset(target, animated: !UIAccessibility.isReduceMotionEnabled)
                return
            }
            // Only include compact padding around the input, never a form or entire row group.
            if box.contains(field), box.height <= field.height + 32, box.width <= field.width + 64,
               abs(box.midY - field.midY) < 2 { control = box }
            parent = view.superview
        }
    }
}
#endif
