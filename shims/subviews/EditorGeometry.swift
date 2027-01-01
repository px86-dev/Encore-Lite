#if ENCORE_MOBILE
import CoreGraphics

enum EditorGeometry {
    // Converting a frame between windows can round a fractional point.
    // Keep the tolerance well below one pixel even on a 3x display.
    static func matchesSize(_ size: CGSize, _ other: CGSize) -> Bool {
        abs(size.width - other.width) < 0.001 && abs(size.height - other.height) < 0.001
    }

    // UIKit can scroll the insertion point exactly to the keyboard edge,
    // leaving part of the surrounding control underneath it.
    static func fieldLift(_ control: CGRect, viewport: CGRect, keyboard: CGRect,
                          available: CGFloat) -> CGFloat? {
        guard !control.isEmpty, !control.isInfinite, !viewport.isEmpty, !viewport.isInfinite,
              !keyboard.isEmpty, !keyboard.isInfinite, available.isFinite, available > 0,
              viewport.contains(control), keyboard.minX <= viewport.minX, keyboard.maxX >= viewport.maxX,
              keyboard.maxY >= viewport.maxY, control.minY < keyboard.minY, control.maxY > keyboard.minY
        else { return nil }
        let overlap = control.maxY - keyboard.minY
        let lift = min(overlap + 8, available, control.minY - viewport.minY)
        return lift >= overlap ? lift : nil
    }

    // Only adjust a floating panel that straddles a docked keyboard.
    // Preserve its width, content and horizontal position.
    static func aboveKeyboard(_ panel: CGRect, safeArea: CGRect, keyboard: CGRect) -> CGRect? {
        guard !panel.isEmpty, !panel.isInfinite, !keyboard.isEmpty, !keyboard.isInfinite,
              panel.width < safeArea.width, panel.minX >= safeArea.minX, panel.maxX <= safeArea.maxX,
              keyboard.minX <= safeArea.minX, keyboard.maxX >= safeArea.maxX,
              keyboard.maxY >= safeArea.maxY, keyboard.minY < safeArea.maxY,
              panel.minY < keyboard.minY, panel.maxY > keyboard.minY else { return nil }
        let bottom = keyboard.minY - 8
        guard bottom - safeArea.minY >= panel.height else { return nil }
        return CGRect(x: panel.minX, y: bottom - panel.height, width: panel.width, height: panel.height)
    }

    // The keyboard of a covered editor can remain above a presented sheet.
    // Require a docked keyboard, a covered insertion area and either a
    // mostly obscured sheet or an interactive cover filling the window.
    static func obscuresSheet(_ sheet: CGRect, editor: CGRect, keyboard: CGRect,
                              coveringWindow: CGRect? = nil) -> Bool {
        guard !sheet.isEmpty, !sheet.isInfinite, !editor.isEmpty, !editor.isInfinite,
              !keyboard.isEmpty, !keyboard.isInfinite,
              sheet.contains(CGPoint(x: editor.midX, y: editor.midY)),
              keyboard.minX <= sheet.minX, keyboard.maxX >= sheet.maxX,
              keyboard.maxY >= sheet.maxY, keyboard.minY < sheet.maxY else { return false }
        if let window = coveringWindow {
            return !window.isEmpty && sheet.contains(window) && window.contains(editor)
        }
        return sheet.intersection(keyboard).height > sheet.height / 2
    }

    static func hidesBottomSheet(_ sheet: CGRect, editor: CGRect, keyboard: CGRect, window: CGRect) -> Bool {
        guard !window.isEmpty, !window.isInfinite, !keyboard.isEmpty, !keyboard.isInfinite,
              !sheet.isEmpty, !editor.isEmpty, window.contains(editor), window.contains(sheet),
              sheet.minX == window.minX, sheet.maxX == window.maxX, sheet.maxY == window.maxY,
              editor.maxY <= keyboard.minY else { return false }
        return keyboard.contains(sheet)
    }

    // Match the insertion edge in either writing direction. The placeholder
    // must fit a single line and lie entirely inside the editor.
    static func matches(_ rect: CGRect, in box: CGRect, caret: CGRect, restored: Bool = false) -> Bool {
        guard caret.height > 0, caret.midX.isFinite, caret.midY.isFinite,
              !rect.isEmpty, box.contains(rect),
              rect.height >= 0.5 * caret.height, rect.height <= 1.25 * caret.height,
              abs(rect.midY - caret.midY) < 3 ||
                (restored && box.height > 1.9 * caret.height && abs(rect.midY - box.midY) < 0.5 * caret.height)
        else { return false }
        return min(abs(rect.minX - caret.midX), abs(rect.maxX - caret.midX)) < 3
    }

    static func hasClippedCaret(first: CGRect, last: CGRect, height: CGFloat,
                                contentHeight: CGFloat, padding: CGFloat = 0) -> Bool {
        guard first.height > 0, first.height.isFinite, first.midY.isFinite,
              height.isFinite, height > 0, contentHeight.isFinite, contentHeight > 0,
              !last.midY.isFinite || abs(last.midY) > max(10000, contentHeight * 2)
        else { return false }
        // After rapid edits the one-line limit can collapse measured content
        // to just the insets, so a self-sizing field never gets to grow.
        let collapsed = padding > 0 && abs(contentHeight - padding) < 0.5
        return height >= first.height * 1.45 || (collapsed && height >= first.height * 0.8)
    }
}
#endif
