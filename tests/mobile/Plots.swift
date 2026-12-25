import Charts
import SwiftUI
import UIKit

// LinePlot and AreaPlot (iOS 18) as RevenueCat uses them: a series and a style by element. Draws them and looks at the colors.
struct Reading: Identifiable { let id: Int; let day: Date; let amount: Double; let kind: String; let dash: String }
func reading(_ n: Int, _ kind: String) -> Reading {
    let amount: Double = kind == "red" ? Double(n) : 30 - Double(n)
    return Reading(id: kind == "red" ? n : n + 100, day: Date(timeIntervalSince1970: Double(n) * 86400), amount: amount, kind: kind, dash: kind)
}
let readings: [Reading] = (0..<20).map { reading($0, "red") } + (0..<20).map { reading($0, "blue") }

@available(iOS 18, macOS 15, *)
struct Plots: View {
    var body: some View {
        VStack {
            Chart {
                LinePlot(readings, x: .value("Day", \.day), y: .value("Amount", \.amount), series: .value("Kind", \.kind))
                    .foregroundStyle(by: .value("Kind", \.kind))
                    .lineStyle(by: .value("Dash", \.dash))
            }.chartForegroundStyleScale(["red": Color.red, "blue": Color.blue])
            Chart {
                AreaPlot(readings, x: .value("Day", \.day), y: .value("Amount", \.amount), series: .value("Kind", \.kind), stacking: .unstacked)
                    .foregroundStyle(by: .value("Kind", \.kind))
                RuleMark(y: .value("Limit", 25.0)).foregroundStyle(.black)
            }.chartForegroundStyleScale(["red": Color.green, "blue": Color.orange])
            Chart { LinePlot(readings.filter { $0.kind == "red" }, x: .value("Day", \.day), y: .value("Amount", \.amount)).foregroundStyle(.purple).lineStyle(StrokeStyle(lineWidth: 4)) }
        }.frame(width: 300, height: 600).background(Color.white)
    }
}

@main struct Main {
    @MainActor static func main() {
        setbuf(stdout, nil)
        guard #available(iOS 18, macOS 15, *) else { return }
        guard let image = ImageRenderer(content: Plots()).cgImage else { print("nothing drawn"); exit(1) }
        try? UIImage(cgImage: image).pngData()?.write(to: URL(fileURLWithPath: "/private/var/tmp/encore-plots.png"))
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            .draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        func count(_ part: Range<Int>, _ like: (Int, Int, Int) -> Bool) -> Int {
            var found = 0
            for y in part { for x in 0..<width { let at = (y * width + x) * 4; if like(Int(pixels[at]), Int(pixels[at + 1]), Int(pixels[at + 2])) { found += 1 } } }
            return found
        }
        let third = height / 3
        let colors = [count(0..<third) { $0 > 200 && $1 < 110 && $2 < 110 }, count(0..<third) { $0 < 80 && $1 < 160 && $2 > 200 },
                      count(third..<2 * third) { $0 < 120 && $1 > 170 && $2 < 140 }, count(third..<2 * third) { $0 > 220 && $1 > 120 && $1 < 190 && $2 < 90 },
                      count(2 * third..<height) { $0 > 140 && $0 < 210 && $1 < 130 && $2 > 180 }]
        print("red, blue, green, orange, purple pixels:", colors)
        let good = colors.allSatisfy { $0 > 150 }
        print(good ? "Plots passed" : "Plots FAILED"); exit(good ? 0 : 1)
    }
}
