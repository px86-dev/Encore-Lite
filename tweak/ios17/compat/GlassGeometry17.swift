import CoreGraphics

// All rectangles are in the same coordinate space, in points. These are
// decorations of a single control. Never reposition the button or its hit box.
enum EncoreGlassGeometry {
    // Image-backed backgrounds, transition snapshots and progress tracks
    // covering the entire item aren't independent foreground marks.
    static func foreground(_ rect: CGRect, in bounds: CGRect) -> Bool {
        !bounds.isEmpty && !rect.isInfinite && !rect.isEmpty &&
        rect.intersects(bounds) && !rect.contains(bounds)
    }

    static func pair(in bounds: CGRect, cloud: CGRect, glyph: CGRect, rtl: Bool) -> (CGRect, CGRect)? {
        guard !bounds.isEmpty, !bounds.isInfinite, !cloud.isEmpty, !glyph.isEmpty else { return nil }
        let overlap = cloud.intersection(glyph)
        guard !overlap.isEmpty else { return nil }
        let gap = min(bounds.width, bounds.height) / 22
        let w = (bounds.width - 3 * gap) * 0.5
        func fit(_ source: CGRect, trailing: Bool) -> CGRect {
            let scale = min(1, w / source.width, (bounds.height - 2 * gap) / source.height)
            let cx = bounds.midX + ((trailing != rtl) ? 1 : -1) * (w + gap) / 2
            return CGRect(x: cx - source.width * scale / 2, y: bounds.midY - source.height * scale / 2,
                          width: source.width * scale, height: source.height * scale)
        }
        return (fit(cloud, trailing: false), fit(glyph, trailing: true))
    }

    // A path-based progress cloud surrounds an inner format mark. Leave
    // room for the track and its stroke even before the animation begins.
    static func inner(_ glyph: CGRect, in cloud: CGRect) -> CGRect? {
        guard !cloud.isEmpty, !cloud.isInfinite, !glyph.isEmpty, cloud.contains(CGPoint(x: glyph.midX, y: glyph.midY)) else { return nil }
        let scale = min(1, cloud.width * 0.56 / glyph.width, cloud.height * 0.44 / glyph.height)
        guard scale < 0.98 else { return nil }
        return CGRect(x: cloud.midX - glyph.width * scale / 2,
                      y: cloud.midY + cloud.height * 0.07 - glyph.height * scale / 2,
                      width: glyph.width * scale, height: glyph.height * scale)
    }
}
