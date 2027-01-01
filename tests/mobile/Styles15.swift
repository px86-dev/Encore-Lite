// Styles that iOS 15 does not have, drawn on the phone: each row is a colored bar, ring or word; an empty row is a style that draws nothing
// (gradients until 0.6.7, GradientStyle15.swift). Build for arm64-apple-ios15.0 with -disable-availability-checking and -undefined dynamic_lookup, call
// encore_draw_probe from a constructor, and load it into a patched app.
import SwiftUI
import UIKit
struct Row<V: View>: View { let name: String; let v: V
    var body: some View { HStack { Text(name).font(.system(size: 11)).foregroundColor(.black).frame(width: 150, alignment: .leading); v.frame(height: 22) } } }
struct Gradients: View {
    let g = Gradient(colors: [.red, .blue]); let l = LinearGradient(gradient: Gradient(colors: [.red, .blue]), startPoint: .top, endPoint: .bottom)
    var body: some View {
        VStack(spacing: 4) {
            Row(name: "fill(LinearGradient) iOS 15", v: Rectangle().fill(l))
            Row(name: "fill(Gradient)", v: Rectangle().fill(g))
            Row(name: "stroke(Gradient)", v: Circle().stroke(g, lineWidth: 4))
            Row(name: "foregroundStyle(Gradient)", v: Rectangle().foregroundStyle(g))
            Row(name: "background(Gradient)", v: Color.clear.background(g))
            Row(name: "AnyShapeStyle(LinearGrad.)", v: Rectangle().fill(AnyShapeStyle(l)))
            Row(name: "AnyShapeStyle(Gradient)", v: Rectangle().fill(AnyShapeStyle(g)))
            Row(name: "Text, LinearGradient", v: Text("Hello").font(.headline).foregroundStyle(l))
            Row(name: "Text, Gradient", v: Text("Hello").font(.headline).foregroundStyle(g))
            Row(name: "fill(Color.blue.gradient)", v: Rectangle().fill(Color.blue.gradient))
            Row(name: "linearGradient(AnyGradient)", v: Rectangle().fill(.linearGradient(Color.red.gradient, startPoint: .leading, endPoint: .trailing)))
            Row(name: "radialGradient(AnyGradient)", v: Rectangle().fill(.radialGradient(Color.red.gradient, center: .center, startRadius: 0, endRadius: 60)))
        }
    }
}
struct OtherStyles: View {
    var body: some View {
        VStack(spacing: 4) {
            Row(name: "fill(Color) iOS 15", v: Rectangle().fill(Color.green))
            Row(name: "fill(.separator)", v: Rectangle().fill(.separator))
            Row(name: "fill(.link)", v: Rectangle().fill(.link))
            Row(name: "fill(.placeholder)", v: Rectangle().fill(.placeholder))
            Row(name: "fill(.fill)", v: Rectangle().fill(.fill))
            Row(name: "fill(.windowBackground)", v: Rectangle().fill(.windowBackground).border(Color.black))
            Row(name: "fill(.blue.secondary)", v: Rectangle().fill(Color.blue.secondary))
            Row(name: "background(.blue.secondary)", v: Color.clear.background(Color.blue.secondary))
            Row(name: "Text .blue.secondary", v: Text("Hello").font(.headline).foregroundStyle(Color.blue.secondary))
            Row(name: "fill(MeshGradient)", v: Rectangle().fill(MeshGradient(width: 2, height: 2, points: [[0, 0], [1, 0], [0, 1], [1, 1]], colors: [.red, .blue, .green, .yellow])))
            Row(name: "fill(.blue.shadow(.drop))", v: Rectangle().fill(Color.blue.shadow(.drop(radius: 3))))
        }
    }
}
@_cdecl("encore_draw_probe") public func start() {
    DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
        guard let w = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let window = UIWindow(windowScene: w); window.windowLevel = .alert + 1; window.rootViewController = UIHostingController(rootView: VStack(spacing: 4) { Gradients(); OtherStyles() }.padding(12).background(Color.white)); window.makeKeyAndVisible(); kept = window
    }
}
var kept: UIWindow?
