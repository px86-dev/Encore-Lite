// Shared by the overlay and the portable raster tests. Coordinates are
// normalized to the paint box. The render pass keeps two rows of vertices.
import Foundation

enum EncoreMeshMath17 {
    typealias Point = SIMD2<Float>
    typealias Color4 = SIMD4<Float>

    static func rasterSize(width: Double, height: Double, scale: Double) -> (Int, Int)? {
        guard width > 0, height > 0, width.isFinite, height.isFinite else { return nil }
        let pixelScale = scale > 0 && scale.isFinite ? scale : 1
        // Interpolate a bounded sample image for large canvases. Tiny meshes
        // are still painted and the aspect ratio is retained.
        let ratio = min(pixelScale, 512 / max(width, height))
        let w = min(512, max(1, ceil(width * ratio)))
        let h = min(512, max(1, ceil(height * ratio)))
        return (Int(w), Int(h))
    }

    static func curve(_ a: Point, _ b: Point, _ c: Point, _ d: Point, _ t: Float) -> Point {
        let s = 1 - t
        let ab = a * s + b * t
        let bc = b * s + c * t
        let cd = c * s + d * t
        return (ab * s + bc * t) * s + (bc * s + cd * t) * t
    }

    // A Coons patch interpolates all four cubic boundary curves exactly.
    // Subtract the bilinear corners once because each edge pair includes them.
    static func patch(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ u: Float, _ v: Float,
                      _ p: [Point], _ h: [Point]) -> Point {
        let top = curve(p[a], h[4*a+2], h[4*b], p[b], u)
        let bottom = curve(p[c], h[4*c+2], h[4*d], p[d], u)
        let left = curve(p[a], h[4*a+3], h[4*c+1], p[c], v)
        let right = curve(p[b], h[4*b+3], h[4*d+1], p[d], v)
        let corners = (p[a] * (1-u) + p[b] * u) * (1-v) + (p[c] * (1-u) + p[d] * u) * v
        let across = top * (1-v) + bottom * v
        let down = left * (1-u) + right * u
        return across + down - corners
    }

    // OKLab approximates perceptually even interpolation. Premultiply in
    // the interpolation space so invisible colors cannot tint their neighbors.
    private static func linear(_ s: Float) -> Float {
        s <= 0.04045 ? s / 12.92 : powf((s + 0.055) / 1.055, 2.4)
    }
    private static func encoded(_ s: Float) -> Float {
        s <= 0.0031308 ? 12.92 * s : 1.055 * powf(s, 1 / 2.4) - 0.055
    }
    static func ink(_ color: Color4, perceptual: Bool) -> Color4 {
        guard color.x.isFinite, color.y.isFinite, color.z.isFinite, color.w.isFinite else { return .zero }
        let a = min(1, max(0, color.w))
        if !perceptual { return Color4(color.x * a, color.y * a, color.z * a, a) }
        let r = linear(color.x), g = linear(color.y), b = linear(color.z)
        let l = cbrtf(0.41222147*r + 0.53633254*g + 0.05144599*b)
        let m = cbrtf(0.21190350*r + 0.68069955*g + 0.10739696*b)
        let s = cbrtf(0.08830246*r + 0.28171884*g + 0.62997870*b)
        let lightness = 0.21045426*l + 0.79361779*m - 0.00407205*s
        let greenRed = 1.97799850*l - 2.42859221*m + 0.45059371*s
        let blueYellow = 0.02590404*l + 0.78277177*m - 0.80867577*s
        return Color4(lightness * a, greenRed * a, blueYellow * a, a)
    }
    static func rgba(_ color: Color4, perceptual: Bool) -> Color4 {
        guard color.x.isFinite, color.y.isFinite, color.z.isFinite, color.w.isFinite, color.w > 0 else { return .zero }
        let a = min(1, color.w)
        func channel(_ value: Float) -> Float { value.isFinite ? min(a, max(0, value)) : 0 }
        if !perceptual { return Color4(channel(color.x), channel(color.y), channel(color.z), a) }
        let x = color.x/color.w, y = color.y/color.w, z = color.z/color.w
        func cube(_ v: Float) -> Float { v*v*v }
        let l = cube(x + 0.39633778*y + 0.21580376*z)
        let m = cube(x - 0.10556135*y - 0.06385417*z)
        let s = cube(x - 0.08948418*y - 1.29148555*z)
        let r = encoded(4.07674166*l - 3.30771159*m + 0.23096993*s)
        let g = encoded(-1.26843800*l + 2.60975740*m - 0.34131940*s)
        let b = encoded(-0.00419609*l - 0.70341861*m + 1.70761470*s)
        return Color4(channel(r*a), channel(g*a), channel(b*a), a)
    }

    static func weights(_ t: Float) -> Color4 {
        Color4(((-0.5 * t + 1) * t - 0.5) * t, (1.5 * t - 2.5) * t * t + 1,
               ((-1.5 * t + 2) * t + 0.5) * t, (0.5 * t - 0.5) * t * t)
    }

    private struct Vertex {
        let p: Point
        let c: Color4
    }
    static func render(width: Int, height: Int, points: [Point], handles: [Point],
                       colors: [Color4], background: Color4, smooth: Bool, perceptual: Bool,
                       rasterWidth w: Int, rasterHeight h: Int) -> [UInt8]? {
        guard width > 1, height > 1, width <= points.count / height, width <= colors.count / height,
              handles.isEmpty || width <= handles.count / height / 4,
              w > 0, h > 0, w <= 512, h <= 512 else { return nil }
        let inks = colors.prefix(width * height).map { ink($0, perceptual: perceptual) }
        var buffer = [Color4](repeating: ink(background, perceptual: perceptual), count: w*h)
        let extent = Point(Float(w), Float(h))
        let sx = max(1, min(32, w / (width - 1)))
        let sy = max(1, min(32, h / (height - 1)))
        let columns = (width - 1) * sx + 1
        let rows = (height - 1) * sy + 1
        func at(_ x: Int, _ y: Int) -> Int {
            min(max(y, 0), height-1) * width + min(max(x, 0), width-1)
        }
        func point(_ column: Int, _ row: Int) -> Point {
            func line(_ y: Int) -> Point {
                if column < 0 { return 2 * points[at(0, y)] - points[at(1, y)] }
                if column >= width { return 2 * points[at(width - 1, y)] - points[at(width - 2, y)] }
                return points[at(column,y)]
            }
            if row < 0 { return 2 * line(0) - line(1) }
            if row >= height { return 2 * line(height - 1) - line(height - 2) }
            return line(row)
        }
        var previous = [Vertex]()
        for row in 0..<rows {
            let y = min(row / sy, height - 2)
            let v = Float(row - y * sy) / Float(sy)
            let down = weights(v)
            var current = [Vertex]()
            current.reserveCapacity(columns)
            for column in 0..<columns {
                let x = min(column / sx, width - 2)
                let u = Float(column - x * sx) / Float(sx)
                let along = weights(u)
                let a = at(x, y), b = a+1, c = a+width, d = c+1
                var pos = Point.zero, shade = Color4.zero
                if handles.isEmpty || smooth {
                    for j in 0..<4 {
                        for i in 0..<4 {
                            let weight = along[i] * down[j]
                            let xx = x+i-1, yy = y+j-1
                            if handles.isEmpty { pos += point(xx, yy) * weight }
                            if smooth { shade += inks[at(xx, yy)] * weight }
                        }
                    }
                }
                if !handles.isEmpty { pos = patch(a, b, c, d, u, v, points, handles) }
                if !smooth {
                    let top = inks[a] * (1-u) + inks[b] * u
                    let bottom = inks[c] * (1-u) + inks[d] * u
                    shade = top * (1-v) + bottom * v
                }
                current.append(Vertex(p: pos * extent, c: shade))
                if row > 0 && column > 0 {
                    let p = previous[column-1], q = previous[column]
                    let r = current[column-1], s = current[column]
                    triangle(p,q,r,w,h,&buffer)
                    triangle(q,s,r,w,h,&buffer)
                }
            }
            previous = current
        }
        var data = [UInt8](repeating: 0, count: w*h*4)
        for i in buffer.indices {
            let color = rgba(buffer[i], perceptual: perceptual)
            for j in 0..<4 { data[4*i+j] = UInt8(color[j]*255 + 0.5) }
        }
        return data
    }
    private static func triangle(_ a: Vertex, _ b: Vertex, _ c: Vertex, _ w: Int, _ h: Int, _ pixels: inout [Color4]) {
        let ab = b.p - a.p, ac = c.p - a.p
        let area = ab.x * ac.y - ab.y * ac.x
        guard abs(area) > Float.ulpOfOne, area.isFinite else { return }
        // Clip floating coordinates before converting to Int. Very large
        // control points are valid input even when far outside the viewport.
        let l = max(0, min(a.p.x,b.p.x,c.p.x) - 0.5)
        let r = min(Float(w-1), max(a.p.x,b.p.x,c.p.x) - 0.5)
        let t = max(0, min(a.p.y,b.p.y,c.p.y) - 0.5)
        let bottom = min(Float(h-1), max(a.p.y,b.p.y,c.p.y) - 0.5)
        guard l <= r, t <= bottom else { return }
        for j in Int(t)...Int(bottom) {
            for i in Int(l)...Int(r) {
                let v = Point(Float(i)+0.5,Float(j)+0.5) - a.p
                let u = (v.x*ac.y - v.y*ac.x) / area
                let q = (ab.x*v.y - ab.y*v.x) / area
                let f = 1 - u - q
                if f >= -0.0001 && u >= -0.0001 && q >= -0.0001 {
                    pixels[j*w+i] = a.c * f + b.c * u + c.c * q
                }
            }
        }
    }
}
