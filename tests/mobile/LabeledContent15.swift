// Render with the iOS 15 compatibility library in a visible UIKit window.
import SwiftUI
import UIKit

@MainActor private final class StyleTrace {
    var calls: [String] = []
}

private struct ForwardingStyle: LabeledContentStyle {
    let name: String
    let trace: StyleTrace

    func makeBody(configuration: Configuration) -> some View {
        trace.calls.append(name)
        // Bound the old failure so a regression reports the repeated style before the stack fills.
        if trace.calls.count > 4 { return AnyView(EmptyView()) }
        return AnyView(LabeledContent(configuration))
    }
}

@MainActor enum LabeledContent15 {
    static func check(in parent: UIView) -> [String] {
        let single = StyleTrace()
        let nested = StyleTrace()
        let content = VStack {
            LabeledContent("Name", value: "Value")
                .labeledContentStyle(ForwardingStyle(name: "only", trace: single))
            LabeledContent("Label", value: "Content")
                .labeledContentStyle(ForwardingStyle(name: "inner", trace: nested))
                .labeledContentStyle(ForwardingStyle(name: "outer", trace: nested))
        }
        let host = UIHostingController(rootView: content)
        host.view.frame = CGRect(x: 0, y: 0, width: 280, height: 120)
        parent.addSubview(host.view)
        defer { host.view.removeFromSuperview() }
        host.view.layoutIfNeeded()
        var failures: [String] = []
        if single.calls != ["only"] { failures.append("single=" + single.calls.joined(separator: "/")) }
        if nested.calls != ["inner", "outer"] { failures.append("nested=" + nested.calls.joined(separator: "/")) }
        return failures
    }
}
