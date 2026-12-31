// On iOS 15 with Encore, call ImageRenderer15.check(in:) on a visible view after launch.
// Expect no failures with either a scene or an app-delegate window. The latter also
// exercises window presentation at an offscreen frame on a display with rounded corners.
import SwiftUI
import UIKit

@MainActor private final class LayoutCounter: UIView {
    private(set) var passes = 0

    override func layoutSubviews() {
        super.layoutSubviews()
        passes += 1
    }
}

@MainActor enum ImageRenderer15 {
    static func check(in parent: UIView) -> [String] {
        let probe = LayoutCounter(frame: CGRect(x: 0, y: 0, width: 8, height: 8))
        parent.addSubview(probe)
        defer { probe.removeFromSuperview() }
        probe.layoutIfNeeded()
        let before = probe.passes
        // A renderer inside a layout pass must leave other windows' pending layout alone.
        probe.setNeedsLayout()

        var failures = [String]()
        let view = HStack(spacing: 0) {
            Color.red
            Color.clear
            Color.blue
        }.frame(width: 300, height: 150)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2

        guard let image = renderer.uiImage, let pixels = image.cgImage else { return ["uiImage missing"] }
        if image.scale != 2 || pixels.width != 600 || pixels.height != 300 { failures.append("wrong size") }
        if !hasBands(pixels) { failures.append("uiImage pixels") }
        guard let second = renderer.cgImage else { return failures + ["cgImage missing"] }
        if !hasBands(second) { failures.append("cgImage pixels") }
        if probe.passes != before { failures.append("flushed outer layout") }
        probe.layoutIfNeeded()
        if probe.passes == before { failures.append("probe had no pending layout") }
        return failures
    }

    private static func hasBands(_ image: CGImage) -> Bool {
        let bitmap = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let context = CGContext(data: nil, width: image.width, height: image.height,
                                      bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: bitmap),
              let data = context.data else { return false }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let row = data.advanced(by: context.bytesPerRow * (image.height / 2)).assumingMemoryBound(to: UInt8.self)
        let left = 4 * (image.width / 6)
        let middle = 4 * (image.width / 2)
        let right = 4 * (5 * image.width / 6)
        return row[left] > 180 && row[left + 2] < 100 && row[middle + 3] == 0 &&
            row[right + 2] > 180 && row[right] < 100
    }
}
