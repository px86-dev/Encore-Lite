// Build with shims/subviews/ComposerBackgroundTap.swift and ENCORE_MOBILE, ENCORE_IOS15.
import UIKit

private final class Editor: UITextView {
    var testFocus = false
    var permitsDismissal = true
    var dismissals = 0
    override var isFirstResponder: Bool { testFocus }
    override func resignFirstResponder() -> Bool {
        guard testFocus else { return true }
        dismissals += 1
        if permitsDismissal { testFocus = false }
        return permitsDismissal
    }
}

private final class Transcript: UICollectionView, UICollectionViewDataSource {
    var testDrag = false
    override var isDragging: Bool { testDrag }
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { 1 }
    func collectionView(_ collectionView: UICollectionView, cellForItemAt path: IndexPath) -> UICollectionViewCell {
        dequeueReusableCell(withReuseIdentifier: "message", for: path)
    }
}

private final class Touch: UITouch {
    weak var hit: UIView?
    var point = CGPoint.zero
    override var view: UIView? { hit }
    override func location(in view: UIView?) -> CGPoint { point }
}

private final class EndTap: UITapGestureRecognizer {
    var point = CGPoint.zero
    override var state: UIGestureRecognizer.State {
        get { .ended }
        set { super.state = newValue }
    }
    override func location(in view: UIView?) -> CGPoint { point }
}

@main private struct CheckBackgroundTap {
    @MainActor static func main() {
        let root = UIView(frame: CGRect(x: 0, y: 0, width: 428, height: 926))
        let keyboard = CGRect(x: 0, y: 554, width: 428, height: 372)
        let editor = Editor(frame: CGRect(x: 80, y: 488, width: 226, height: 44))
        let layout = UICollectionViewFlowLayout()
        layout.itemSize = CGSize(width: 400, height: 74)
        let list = Transcript(frame: CGRect(x: 0, y: 92, width: 428, height: 378), collectionViewLayout: layout)
        list.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "message")
        list.dataSource = list
        root.addSubview(list)
        root.addSubview(editor)
        list.layoutIfNeeded()
        editor.testFocus = true
        let blank = CGPoint(x: 214, y: 327)
        let message = CGPoint(x: 214, y: 120)
        let observer = ComposerBackgroundTap()
        observer.watch(editor, in: root, keyboard: keyboard)
        observer.watch(editor, in: root, keyboard: keyboard)
        let gestures = root.gestureRecognizers ?? []
        precondition(gestures.count == 1)
        let tap = gestures[0]
        precondition(!tap.cancelsTouchesInView && !tap.delaysTouchesBegan && !tap.delaysTouchesEnded)
        precondition(observer.gestureRecognizer(tap, shouldRecognizeSimultaneouslyWith: list.panGestureRecognizer))
        precondition(observer.isBackground(list, at: blank))
        precondition(!observer.isBackground(list, at: message))
        precondition(!observer.isBackground(editor, at: CGPoint(x: 130, y: 500)))
        let button = UIButton(frame: CGRect(x: 190, y: 220, width: 48, height: 48))
        list.addSubview(button)
        precondition(!observer.isBackground(button, at: blank))
        button.removeFromSuperview()
        editor.isSecureTextEntry = true
        precondition(!observer.isBackground(list, at: blank))
        editor.isSecureTextEntry = false
        list.testDrag = true
        precondition(!observer.isBackground(list, at: blank))
        list.testDrag = false
        let touch = Touch()
        touch.hit = list
        touch.point = blank
        let end = EndTap()
        root.addGestureRecognizer(end)
        func finish(at point: CGPoint) {
            end.point = point
            _ = observer.perform(NSSelectorFromString("complete:"), with: end)
        }
        precondition(observer.gestureRecognizer(tap, shouldReceive: touch))
        finish(at: message)
        precondition(editor.dismissals == 0)
        precondition(observer.gestureRecognizer(tap, shouldReceive: touch))
        editor.testFocus = false
        finish(at: blank)
        precondition(editor.dismissals == 0)
        editor.testFocus = true
        editor.permitsDismissal = false
        precondition(observer.gestureRecognizer(tap, shouldReceive: touch))
        finish(at: blank)
        precondition(editor.testFocus && editor.dismissals == 1)
        editor.permitsDismissal = true
        precondition(observer.gestureRecognizer(tap, shouldReceive: touch))
        finish(at: blank)
        precondition(!editor.testFocus && editor.dismissals == 2)
        observer.watch(editor, in: root, keyboard: keyboard.offsetBy(dx: 0, dy: 372))
        precondition(tap.view == nil)
        print("Composer background tap passed")
    }
}
