// Styles of LabeledContent within each other, drawn on a phone with iOS 15 (built and loaded like Styles15.swift): each inner one gets the next style further out.
import SwiftUI
import UIKit
struct Outer: LabeledContentStyle { func makeBody(configuration: Configuration) -> some View { HStack { configuration.label.foregroundColor(.red); Text("OUTER"); configuration.content } } }
struct Inner: LabeledContentStyle { func makeBody(configuration: Configuration) -> some View { VStack { LabeledContent { configuration.content } label: { configuration.label }; Text("inner").font(.caption) }.padding(4).border(Color.blue) } }
struct Page: View { var body: some View { VStack(spacing: 24) {
    LabeledContent("Plain", value: "automatic")
    LabeledContent("Nested", value: "inner in automatic").labeledContentStyle(Inner())
    LabeledContent("Nested", value: "inner in outer").labeledContentStyle(Inner()).labeledContentStyle(Outer())
    LabeledContent("Twice", value: "inner in inner").labeledContentStyle(Inner()).labeledContentStyle(Inner())
}.padding().frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.white) } }
var kept: UIWindow?
@_cdecl("ir_start") public func start() { DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { MainActor.assumeIsolated {
    let w = UIWindow(windowScene: UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first!); w.windowLevel = .alert + 1; w.rootViewController = UIHostingController(rootView: Page()); w.isHidden = false; kept = w; NSLog("LCT shown") } } }
