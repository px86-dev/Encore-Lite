// Protocol requirements iOS 17.0's WidgetKit does not have, as absolute NULL: see shims/missing/runtime/Descriptors.s.
// method TimelineProvider.relevance() async -> WidgetRelevance<()>
.globl _$s9WidgetKit16TimelineProviderP9relevanceAA0A9RelevanceVyytGyYaFTq
_$s9WidgetKit16TimelineProviderP9relevanceAA0A9RelevanceVyytGyYaFTq = 0
// method AppIntentTimelineProvider.relevance() async -> WidgetRelevance<Intent>
.globl _$s9WidgetKit25AppIntentTimelineProviderP9relevanceAA0A9RelevanceVy0D0QzGyYaFTq
_$s9WidgetKit25AppIntentTimelineProviderP9relevanceAA0A9RelevanceVy0D0QzGyYaFTq = 0

// PhotosUI on 17.0 has didFinishPicking but no primary/secondary
// requirements. The resilient witness records MUST be skipped by dyld/Swift.
// These are NULL requirement markers, never callable implementations.
// The two default functions themselves are compiled in PickerActions17.swift.
.globl _$s8PhotosUI30PHPickerViewControllerDelegateP29pickerDidPerformPrimaryActionyySo0cdE0CFTq
_$s8PhotosUI30PHPickerViewControllerDelegateP29pickerDidPerformPrimaryActionyySo0cdE0CFTq = 0
.globl _$s8PhotosUI30PHPickerViewControllerDelegateP31pickerDidPerformSecondaryActionyySo0cdE0CFTq
_$s8PhotosUI30PHPickerViewControllerDelegateP31pickerDidPerformSecondaryActionyySo0cdE0CFTq = 0

// SwiftUI's ScrollTargetBehavior on 17.0 lacks _updateEnvironment(_:context:).
// The default witness is exported by WebCredentials17.m; the resilient witness
// record's requirement descriptor must be NULL so iOS 17.0's Swift runtime skips it.
.globl _$s7SwiftUI20ScrollTargetBehaviorP18_updateEnvironment_7contextyAA0G6ValuesVz_AA01_cdeG7ContextVtFTq
_$s7SwiftUI20ScrollTargetBehaviorP18_updateEnvironment_7contextyAA0G6ValuesVz_AA01_cdeG7ContextVtFTq = 0

// iOS 17.0 has the native TextRenderer.draw witness and the matching
// Text.Layout/GraphicsContext. Only these later witness slots are absent.
// Swift skips resilient entries with a NULL requirement descriptor. The
// callable default thunks live in TextLayout.swift, never at these addresses.
.globl _$s7SwiftUI12TextRendererP12sizeThatFits8proposal4textSo6CGSizeVAA16ProposedViewSizeV_AA0C5ProxyVtFTq
_$s7SwiftUI12TextRendererP12sizeThatFits8proposal4textSo6CGSizeVAA16ProposedViewSizeV_AA0C5ProxyVtFTq = 0
.globl _$s7SwiftUI12TextRendererP14displayPaddingAA10EdgeInsetsVvgTq
_$s7SwiftUI12TextRendererP14displayPaddingAA10EdgeInsetsVvgTq = 0
