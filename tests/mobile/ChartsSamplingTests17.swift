@main
enum ChartsSamplingTests17 {
    static func main() {
        typealias Sample = EncoreSampling17.Sample
        let line = EncoreSampling17.samples(-1...1) { Sample($0, $0, $0) }
        precondition(line.first?.x == -1 && line.last?.x == 1 && line.count == 65)
        let curved = EncoreSampling17.samples(-1...1) { Sample($0, 0, $0 * $0) }
        precondition(curved.count > line.count && curved.allSatisfy { $0.upper == $0.x * $0.x })
        let split = EncoreSampling17.samples(-1...1) { Sample($0, 0, 1 / $0) }
        precondition(split.allSatisfy { $0.finite && ($0.x < 0 ? $0.segment == 0 : $0.segment == 1) })
        precondition(split.last?.segment == 1)
        let path = EncoreSampling17.samples(2...3) { Sample(-$0, 1, $0) }
        precondition(path.first?.x == -2 && path.last?.x == -3)
        precondition(EncoreSampling17.samples(nil) { Sample($0, .nan, 0) }.isEmpty)
        precondition(EncoreSampling17.samples(4...4) { Sample($0, 2, 2) }.count == 1)
        precondition(EncoreSampling17.samples(0...Double.infinity) { _ in fatalError() }.isEmpty)
        let huge = EncoreSampling17.samples(-Double.greatestFiniteMagnitude...Double.greatestFiniteMagnitude) { Sample($0, 1, 1) }
        precondition(huge.count == line.count)
        print("Charts 17 adaptive sampling OK")
    }
}
