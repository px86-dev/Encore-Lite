// The 17.0 ChartContent API can only place individual marks. Subdivide curved
// intervals until a chord fits both boundaries of the plot. Keep discontinuities
// separate so Charts will not join points across holes in a function's domain.
enum EncoreSampling17 {
    struct Sample {
        let x, lower, upper: Double
        var segment = 0
        init(_ x: Double, _ lower: Double, _ upper: Double) {
            self.x = x
            self.lower = lower
            self.upper = upper
        }
        var finite: Bool { x.isFinite && lower.isFinite && upper.isFinite }
    }

    static func samples(_ domain: ClosedRange<Double>?, _ evaluate: (Double) -> Sample) -> [Sample] {
        // Charts 17 does not expose the chart scale during mark creation.
        let range = domain ?? 0...1
        let lo = range.lowerBound, hi = range.upperBound
        guard lo.isFinite, hi.isFinite, lo <= hi else { return [] }
        let first = evaluate(lo)
        if lo == hi { return first.finite ? [first] : [] }
        var output: [Sample] = []
        var segment = 0
        var gap = false
        func append(_ sample: Sample) {
            guard sample.finite else { gap = true; return }
            if gap && !output.isEmpty { segment += 1 }
            gap = false
            var s = sample
            s.segment = segment
            output.append(s)
        }
        func refine(_ left: Double, _ a: Sample, _ right: Double, _ b: Sample, _ depth: Int) {
            let middle = left * 0.5 + right * 0.5
            guard left < middle && middle < right else { append(b); return }
            let m = evaluate(middle)
            func bend(_ v0: Double, _ vm: Double, _ v1: Double) -> Double {
                let scale = max(abs(v0), abs(vm), abs(v1))
                guard scale > 0 else { return 0 }
                return abs(vm / scale - ((v0 / scale + v1 / scale) * 0.5))
            }
            let valid = a.finite && b.finite && m.finite
            let error = valid ? max(bend(a.x, m.x, b.x), bend(a.lower, m.lower, b.lower),
                                    bend(a.upper, m.upper, b.upper)) : 1
            // Bound recursion on pathological closures. Even when the function
            // has no non-finite samples, reject a persistent jump at a pole.
            if depth < 5 && error > 0.001 && (a.finite || m.finite || b.finite) {
                refine(left, a, middle, m, depth + 1)
                refine(middle, m, right, b, depth + 1)
            } else {
                if !m.finite || error > 0.25 { gap = true }
                append(b)
            }
        }
        append(first)
        var left = lo, a = first
        for step in 1...64 {
            let f = Double(step) / 64
            let right = step == 64 ? hi : lo * (1 - f) + hi * f
            guard right > left else { continue }
            let b = evaluate(right)
            refine(left, a, right, b, 0)
            (left, a) = (right, b)
        }
        return output
    }
}
