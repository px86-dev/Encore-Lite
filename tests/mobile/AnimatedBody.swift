import SwiftUI
import UIKit
import QuartzCore

// animation(_:body:) and transaction(_:body:): what the body puts around the content has to show, with the body's own animation.
// The content keeps the animation of the change itself.
@MainActor private final class Seen { var body: [CGFloat] = [], content: [CGFloat] = [] }

@MainActor private final class Model: ObservableObject { @Published var on = false }

// Is given every value on the way from one to the other.
private struct Way: ViewModifier, Animatable {
    var value: CGFloat
    let note: @MainActor (CGFloat) -> Void
    var animatableData: CGFloat { get { value } set { value = newValue } }
    func body(content: Content) -> some View { note(value); return content.opacity(value) }
}

private struct Watched: View {
    @ObservedObject var model: Model
    let seen: Seen
    let plain: Bool
    var body: some View {
        let value: CGFloat = model.on ? 1 : 0, seen = seen
        let content = Color.red.frame(width: 20, height: 20).modifier(Way(value: value) { seen.content.append($0) })
        if plain {
            content.transaction({ $0.animation = .linear(duration: 0.6) }) { $0.modifier(Way(value: value) { seen.body.append($0) }) }
        } else {
            content.animation(.linear(duration: 0.6)) { $0.modifier(Way(value: value) { seen.body.append($0) }) }
        }
    }
}

// Reads all of the environment, as a view of UIKit in SwiftUI does. The modifiers must not wake it.
@MainActor private final class Reads { var count = 0 }
private struct Reader: View {
    let reads: Reads
    @Environment(\.self) private var environment
    var body: some View {
        reads.count += 1
        _ = environment
        return Color.red.frame(width: 20, height: 20)
    }
}
private struct Woken: View {
    @ObservedObject var model: Model
    let reads: Reads
    var body: some View {
        Reader(reads: reads).animation(.default) { $0.opacity(model.on ? 1 : 0.5) }.transaction({ _ in }) { $0.opacity(model.on ? 1 : 0.5) }
    }
}

@main struct AnimatedBody {
    @MainActor static func main() {
        var wrong: Int32 = 0
        func verify(_ name: String, _ ok: Bool, _ seen: Any) { print(ok ? "ok" : "WRONG", name, seen); if !ok { wrong += 1 } }
        func size<V: View>(_ view: V) -> CGSize { UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: 300, height: 300)) }
        // How much of the first point is covered, 0 to 255.
        func covered<V: View>(_ view: V) -> UInt8 {
            guard let image = ImageRenderer(content: view).cgImage else { return 1 }
            var pixel: [UInt8] = [9, 9, 9, 9]
            let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.clear(CGRect(x: 0, y: 0, width: 1, height: 1))
            context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return pixel[3]
        }
        let square = Color.red.frame(width: 20, height: 20)

        verify("Hidden by the body", covered(square.animation(.default) { $0.opacity(0) }) == 0, covered(square.animation(.default) { $0.opacity(0) }))
        verify("Shown by the body", covered(square.animation(.default) { $0.opacity(1) }) == 255, covered(square.animation(.default) { $0.opacity(1) }))
        verify("Hidden in a transaction", covered(square.transaction({ _ in }) { $0.opacity(0) }) == 0, covered(square.transaction({ _ in }) { $0.opacity(0) }))
        verify("Padding", size(square.animation(nil) { $0.padding(5) }) == CGSize(width: 30, height: 30), size(square.animation(nil) { $0.padding(5) }))
        let twice = square.animation(.default) { $0.padding(5) }.animation(.default) { $0.padding(10) }
        verify("One in another", size(twice) == CGSize(width: 50, height: 50), size(twice))
        let row = HStack(spacing: 0) { square.animation(.default) { $0.padding(5) }; square.animation(.default) { $0.padding(10) } }
        verify("Two of a type side by side", size(row) == CGSize(width: 70, height: 40), size(row))

        let phases = square.phaseAnimator([5, 5]) { $0.padding(CGFloat($1)) }
        verify("Phases", size(phases) == CGSize(width: 30, height: 30), size(phases))
        let keyframes = square.keyframeAnimator(initialValue: CGFloat(5), trigger: 0) { $0.padding($1) } keyframes: { _ in LinearKeyframe(5, duration: 1) }
        verify("Keyframes", size(keyframes) == CGSize(width: 30, height: 30), size(keyframes))

        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        for plain in [false, true] {
            for outer in [nil, Animation.linear(duration: 3)] as [Animation?] {
                let model = Model(), seen = Seen()
                let host = UIHostingController(rootView: Watched(model: model, seen: seen, plain: plain))
                window.rootViewController = host
                window.isHidden = false
                host.view.layoutIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.1))
                seen.body = []; seen.content = []
                func change() { model.on = true; host.view.setNeedsLayout(); host.view.layoutIfNeeded() }
                if let outer { withAnimation(outer, change) } else { change() }
                CATransaction.flush()               // without an app, this is what makes the frames come
                RunLoop.main.run(until: Date().addingTimeInterval(0.3))
                let name = (plain ? "transaction" : "animation") + (outer == nil ? ", change without" : ", change with one")
                let body = seen.body.last ?? -1, content = seen.content.last ?? -1
                verify("Body of " + name, seen.body.count > 5 && body > 0.2 && body < 0.9, [body, CGFloat(seen.body.count)])
                verify("Content of " + name, outer == nil ? seen.content.allSatisfy { $0 == 1 } && content == 1 : content > 0.02 && content < 0.2, [content, CGFloat(seen.content.count)])
                RunLoop.main.run(until: Date().addingTimeInterval(0.6))
                verify("End of " + name, seen.body.last == 1, seen.body.last ?? -1)
            }
        }

        let model = Model(), reads = Reads(), host = UIHostingController(rootView: Woken(model: model, reads: reads))
        window.rootViewController = host
        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        let before = reads.count
        for _ in 0..<20 {
            model.on.toggle()
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        verify("The environment stays as it was", before > 0 && reads.count == before, [before, reads.count])
        exit(wrong)
    }
}
