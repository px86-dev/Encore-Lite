// Open the existential for the iOS 17 generic initializer. Give both
// overloads distinct Swift labels to prevent accidental recursion when
// building with an SDK that also declares the newer initializer.
import SwiftUI
import TipKit
import UIKit

extension TipUIPopoverViewController {
    @_silgen_name("$s6TipKit0A23UIPopoverViewControllerC_10sourceItem13actionHandlerACx_So0c12Presentatione6SourceG0_pyAA4TipsO6ActionVctcAA0A0RzlufC")
    private convenience init<T: Tip>(ios17Tip tip: T,
                                    sourceItem: any UIPopoverPresentationControllerSourceItem,
                                    actionHandler: @escaping (Tips.Action) -> Void)

    @_silgen_name("$s6TipKit0A23UIPopoverViewControllerC_10sourceItem13actionHandlerAcA0A0_p_So0c12Presentatione6SourceG0_pyAA4TipsO6ActionVctcfC")
    public convenience init(encoreTip tip: any Tip,
                            sourceItem: any UIPopoverPresentationControllerSourceItem,
                            actionHandler: @escaping (Tips.Action) -> Void) {
        self.init(ios17Tip: tip, sourceItem: sourceItem, actionHandler: actionHandler)
    }
}

extension View {
    // Kept in EncoreTipPopover26 (separate module from EncoreTips) so Tips17.swift's
    // nativePopover helper still resolves to iOS 17's native generic popoverTip<T: Tip>.
    nonisolated public func popoverTip(
        _ tip: (any Tip)?,
        arrowEdge: Edge = .top,
        action: @escaping (Tips.Action) -> Void = { _ in }
    ) -> some View {
        self.popoverTip(tip, isPresented: nil, attachmentAnchor: .rect(.bounds), arrowEdge: arrowEdge, action: action)
    }
}

extension Tip {
    // iOS 17.0 has no per-tip reset. A datastore reset would erase unrelated
    // tips and their rules. Preserve those records and let the caller resume.
    public func resetEligibility() async {}
}
