#if ENCORE_MOBILE && ENCORE_IOS15
import UIKit

// A hosted composer and a UIKit transcript can be siblings. On iOS 15 the
// scroll view handles a drag, but a tap on its empty background can stop
// there without reaching the host's dismissal gesture.
@MainActor final class ComposerBackgroundTap: NSObject, UIGestureRecognizerDelegate {
    private weak var editor: UITextView?
    private weak var background: UIView?
    private var keyboard = CGRect.zero
    private lazy var tap: UITapGestureRecognizer = {
        let tap = UITapGestureRecognizer(target: self, action: #selector(complete(_:)))
        tap.delegate = self
        tap.cancelsTouchesInView = false
        tap.delaysTouchesBegan = false
        tap.delaysTouchesEnded = false
        tap.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        return tap
    }()

    func watch(_ field: UITextView, in root: UIView, keyboard: CGRect) {
        guard !keyboard.isEmpty, !keyboard.isInfinite,
              keyboard.minX <= root.bounds.minX, keyboard.maxX >= root.bounds.maxX,
              keyboard.minY < root.bounds.maxY, keyboard.maxY >= root.bounds.maxY else {
            stop()
            return
        }
        self.keyboard = keyboard
        if editor === field, tap.view === root { return }
        stop()
        editor = field
        root.addGestureRecognizer(tap)
    }

    func stop() {
        background = nil
        editor = nil
        tap.view?.removeGestureRecognizer(tap)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let hit = touch.view, let root = tap.view, isBackground(hit, at: touch.location(in: root)) else {
            return false
        }
        background = hit
        return true
    }

    // Use the original hit instead of hit-testing twice. A control, message,
    // link, supplementary view or another editor must keep its own gesture.
    func isBackground(_ hit: UIView, at point: CGPoint) -> Bool {
        guard let root = tap.view, let editor, editor.isFirstResponder,
              editor.isEditable, !editor.isSecureTextEntry, editor.isDescendant(of: root),
              let list = (hit as? UIScrollView) ?? (hit.superview as? UIScrollView),
              list.isDescendant(of: root), !editor.isDescendant(of: list), !(list is UITextView),
              !list.isDragging, !list.isDecelerating, !list.isPagingEnabled else { return false }
        let field = editor.convert(editor.bounds, to: root)
        let area = list.convert(list.bounds, to: root)
        guard root.bounds.contains(field), !field.isEmpty, field.width >= root.bounds.width / 3,
              field.maxY <= keyboard.minY + 1, keyboard.minY - field.maxY <= 88,
              area.width >= root.bounds.width * 0.75, area.minX <= field.midX, area.maxX >= field.midX,
              area.maxY >= field.minY - 88, area.contains(point),
              point.y >= root.bounds.minY + root.safeAreaInsets.top + 44, point.y < field.minY - 16
        else { return false }
        let local = list.convert(point, from: root)
        if let collection = list as? UICollectionView {
            return (hit === collection || hit === collection.backgroundView) && collection.indexPathForItem(at: local) == nil
        }
        if let table = list as? UITableView {
            return (hit === table || hit === table.backgroundView) && table.indexPathForRow(at: local) == nil
        }
        // Plain scroll views have no index paths. Only their exposed inset,
        // outside the content rectangle, is unambiguously empty.
        return hit === list && list.keyboardDismissMode != .none &&
            !CGRect(origin: .zero, size: list.contentSize).contains(local)
    }

    @objc private func complete(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended, let root = recognizer.view, let hit = background else { return }
        background = nil
        guard isBackground(hit, at: recognizer.location(in: root)) else { return }
        editor?.resignFirstResponder()
    }
}
#endif
