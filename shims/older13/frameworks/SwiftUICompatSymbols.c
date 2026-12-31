#include <stddef.h>
#include <stdint.h>

// Symbols Swift declarations cannot name directly on iOS 13: enum case
// constants added after iOS 13, protocol requirement descriptors added to
// existing protocols, and aliases for shimmed types whose ABI names changed
// when the SDK we compile against moved the source declarations.
__asm__(
// Constant enum cases (tags follow the modern SDK declaration order).
".section __TEXT,__const\n"
".p2align 2\n"
".globl _$s7SwiftUI11ControlSizeO5largeyA2CmFWC\n"
"_$s7SwiftUI11ControlSizeO5largeyA2CmFWC:\n"
".long 3\n"
".globl _$s7SwiftUI4FontV9TextStyleO6title2yA2EmFWC\n"
"_$s7SwiftUI4FontV9TextStyleO6title2yA2EmFWC:\n"
".long 2\n"
".globl _$s7SwiftUI4FontV9TextStyleO6title3yA2EmFWC\n"
"_$s7SwiftUI4FontV9TextStyleO6title3yA2EmFWC:\n"
".long 3\n"
".globl _$s7SwiftUI4FontV9TextStyleO8caption2yA2EmFWC\n"
"_$s7SwiftUI4FontV9TextStyleO8caption2yA2EmFWC:\n"
".long 10\n"

// Requirements added to protocols that already existed in iOS 13. The Swift
// runtime skips a resilient witness whose requirement descriptor is NULL.
".globl _$s7SwiftUI10ShapeStyleP6_apply2toyAA01_cd1_C0Vz_tFTq\n"
".set _$s7SwiftUI10ShapeStyleP6_apply2toyAA01_cd1_C0Vz_tFTq, 0\n"
".globl _$s7SwiftUI10ShapeStyleP6_apply2toyAA01_cd1_C4TypeVz_tFZTq\n"
".set _$s7SwiftUI10ShapeStyleP6_apply2toyAA01_cd1_C4TypeVz_tFZTq, 0\n"
".globl _$s7SwiftUI12ViewModifierP14_viewListCount6inputs4bodySiSgAA01_cfG6InputsV_AgIXEtFZTq\n"
".set _$s7SwiftUI12ViewModifierP14_viewListCount6inputs4bodySiSgAA01_cfG6InputsV_AgIXEtFZTq, 0\n"
".globl _$s7SwiftUI15DynamicPropertyP18_propertyBehaviorss6UInt32VvgZTq\n"
".set _$s7SwiftUI15DynamicPropertyP18_propertyBehaviorss6UInt32VvgZTq, 0\n"
".globl _$s7SwiftUI19UIViewRepresentableP24_modifyBridgedViewInputsyyAA01_gH0VzFZTq\n"
".set _$s7SwiftUI19UIViewRepresentableP24_modifyBridgedViewInputsyyAA01_gH0VzFZTq, 0\n"
".globl _$s7SwiftUI4ViewP14_viewListCount6inputsSiSgAA01_ceF6InputsV_tFZTq\n"
".set _$s7SwiftUI4ViewP14_viewListCount6inputsSiSgAA01_ceF6InputsV_tFZTq, 0\n"
".globl _$s7SwiftUI5ShapeP4roleAA0C4RoleOvgZTq\n"
".set _$s7SwiftUI5ShapeP4roleAA0C4RoleOvgZTq, 0\n"

// Text.Case and Text.LineStyle are nested in SDK SwiftUI, so our shim uses
// top-level mirror types. Their layout and conformances match.
".globl _$s7SwiftUI4TextV4CaseO9uppercaseyA2EmFWC\n"
".set _$s7SwiftUI4TextV4CaseO9uppercaseyA2EmFWC, _$s7SwiftUI14EncoreTextCaseO9uppercaseyA2CmFWC\n"
".globl _$s7SwiftUI4TextV4CaseOMa\n"
".set _$s7SwiftUI4TextV4CaseOMa, _$s7SwiftUI14EncoreTextCaseOMa\n"
".globl _$s7SwiftUI4TextV4CaseOMn\n"
".set _$s7SwiftUI4TextV4CaseOMn, _$s7SwiftUI14EncoreTextCaseOMn\n"
".globl _$s7SwiftUI4TextV9LineStyleV6singleAEvgZ\n"
".set _$s7SwiftUI4TextV9LineStyleV6singleAEvgZ, _$s7SwiftUI19EncoreTextLineStyleV6singleACvgZ\n"
".globl _$s7SwiftUI4TextV9LineStyleVMa\n"
".set _$s7SwiftUI4TextV9LineStyleVMa, _$s7SwiftUI19EncoreTextLineStyleVMa\n"
".globl _$s7SwiftUI4TextV9LineStyleVMn\n"
".set _$s7SwiftUI4TextV9LineStyleVMn, _$s7SwiftUI19EncoreTextLineStyleVMn\n"
".globl _$s7SwiftUI17EnvironmentValuesV8textCaseAA4TextV0F0OSgvg\n"
".set _$s7SwiftUI17EnvironmentValuesV8textCaseAA4TextV0F0OSgvg, _$s7SwiftUI17EnvironmentValuesVAAE8textCaseAA010EncoreTextF0OSgvg\n"
".globl _$s7SwiftUI17EnvironmentValuesV8textCaseAA4TextV0F0OSgvpMV\n"
".set _$s7SwiftUI17EnvironmentValuesV8textCaseAA4TextV0F0OSgvpMV, _$s7SwiftUI17EnvironmentValuesVAAE8textCaseAA010EncoreTextF0OSgvpMV\n"
".globl _$s7SwiftUI17EnvironmentValuesV8textCaseAA4TextV0F0OSgvs\n"
".set _$s7SwiftUI17EnvironmentValuesV8textCaseAA4TextV0F0OSgvs, _$s7SwiftUI17EnvironmentValuesVAAE8textCaseAA010EncoreTextF0OSgvs\n"

// AttributeScopes.SwiftUIAttributes is an extension of a Foundation type, so
// our shim defines the same attribute keys at top level in SwiftUI.
".globl _$s10Foundation15AttributeScopesO7SwiftUIE0D12UIAttributesV014UnderlineStyleB0ON\n"
".set _$s10Foundation15AttributeScopesO7SwiftUIE0D12UIAttributesV014UnderlineStyleB0ON, _$s7SwiftUI0A12UIAttributesV23UnderlineStyleAttributeON\n"
".globl _$s10Foundation15AttributeScopesO7SwiftUIE0D12UIAttributesV014UnderlineStyleB0OAA19AttributedStringKeyADMc\n"
".set _$s10Foundation15AttributeScopesO7SwiftUIE0D12UIAttributesV014UnderlineStyleB0OAA19AttributedStringKeyADMc, _$s7SwiftUI0A12UIAttributesV23UnderlineStyleAttributeO10Foundation19AttributedStringKeyAAMc\n"
".globl _$s10Foundation15AttributeScopesO7SwiftUIE0D12UIAttributesV015ForegroundColorB0ON\n"
".set _$s10Foundation15AttributeScopesO7SwiftUIE0D12UIAttributesV015ForegroundColorB0ON, _$s7SwiftUI0A12UIAttributesV24ForegroundColorAttributeON\n"
".globl _$s10Foundation15AttributeScopesO7SwiftUIE0D12UIAttributesV015ForegroundColorB0OAA19AttributedStringKeyADMc\n"
".set _$s10Foundation15AttributeScopesO7SwiftUIE0D12UIAttributesV015ForegroundColorB0OAA19AttributedStringKeyADMc, _$s7SwiftUI0A12UIAttributesV24ForegroundColorAttributeO10Foundation19AttributedStringKeyAAMc\n"
".globl _$s10Foundation15AttributeScopesO7SwiftUIE0D12UIAttributesV018StrikethroughStyleB0ON\n"
".set _$s10Foundation15AttributeScopesO7SwiftUIE0D12UIAttributesV018StrikethroughStyleB0ON, _$s7SwiftUI0A12UIAttributesV27StrikethroughStyleAttributeON\n"
".globl _$s10Foundation15AttributeScopesO7SwiftUIE0D12UIAttributesV018StrikethroughStyleB0OAA19AttributedStringKeyADMc\n"
".set _$s10Foundation15AttributeScopesO7SwiftUIE0D12UIAttributesV018StrikethroughStyleB0OAA19AttributedStringKeyADMc, _$s7SwiftUI0A12UIAttributesV27StrikethroughStyleAttributeO10Foundation19AttributedStringKeyAAMc\n"
".globl _$s10Foundation15AttributeScopesO7SwiftUIE0D12UIAttributesV04FontB0ON\n"
".set _$s10Foundation15AttributeScopesO7SwiftUIE0D12UIAttributesV04FontB0ON, _$s7SwiftUI0A12UIAttributesV13FontAttributeON\n"
".globl _$s10Foundation15AttributeScopesO7SwiftUIE0D12UIAttributesV04FontB0OAA19AttributedStringKeyADMc\n"
".set _$s10Foundation15AttributeScopesO7SwiftUIE0D12UIAttributesV04FontB0OAA19AttributedStringKeyADMc, _$s7SwiftUI0A12UIAttributesV13FontAttributeO10Foundation19AttributedStringKeyAAMc\n"

// The Swift 5 compiler omits the @Sendable marker from the mangled initializer.
".globl _$s7SwiftUI18_TaskValueModifierV5value8priority6actionACyxGx_ScPyyYaYbctcfC\n"
".set _$s7SwiftUI18_TaskValueModifierV5value8priority6actionACyxGx_ScPyyYaYbctcfC, _$s7SwiftUI18_TaskValueModifierV5value8priority6actionACyxGx_ScPyyYactcfC\n"

// AVFoundation's SDK interface spells these constrained extensions without
// our generic parameter's requirement spelling.
".globl _$s12AVFoundation22AVPartialAsyncPropertyCAASo12AVAssetTrackCRbzlE11naturalSizeAA07AVAsyncD0CyxSo6CGSizeVGvgZ\n"
".set _$s12AVFoundation22AVPartialAsyncPropertyCAASo12AVAssetTrackCRbzlE11naturalSizeAA07AVAsyncD0CyxSo6CGSizeVGvgZ, _$s12AVFoundation22AVPartialAsyncPropertyCAASo12AVAssetTrackCRbzrlE11naturalSizeAA07AVAsyncD0CyxSo6CGSizeVGvgZ\n"
".globl _$s12AVFoundation22AVPartialAsyncPropertyCAASo12AVAssetTrackCRbzlE18preferredTransformAA07AVAsyncD0CyxSo08CGAffineH0VGvgZ\n"
".set _$s12AVFoundation22AVPartialAsyncPropertyCAASo12AVAssetTrackCRbzlE18preferredTransformAA07AVAsyncD0CyxSo08CGAffineH0VGvgZ, _$s12AVFoundation22AVPartialAsyncPropertyCAASo12AVAssetTrackCRbzrlE18preferredTransformAA07AVAsyncD0CyxSo08CGAffineH0VGvgZ\n"
".globl _$s12AVFoundation22AVPartialAsyncPropertyCAASo7AVAssetCRbzlE8durationAA07AVAsyncD0CyxSo6CMTimeaGvgZ\n"
".set _$s12AVFoundation22AVPartialAsyncPropertyCAASo7AVAssetCRbzlE8durationAA07AVAsyncD0CyxSo6CMTimeaGvgZ, _$s12AVFoundation22AVPartialAsyncPropertyCAASo7AVAssetCRbzrlE8durationAA07AVAsyncD0CyxSo6CMTimeaGvgZ\n"
);

// The Swift 6 compiler encodes conformances to imported protocols as
// resilient witness lists inside the conformance descriptor instead of a
// static WP table. Rebuild the classic table iOS 13's runtime expects. The
// descriptor's relative pair entries already hold the exact witness values,
// including tagged associated-type metadata references.
// shortcut: reads Swift 6's resilient witness layout at load time; replace with
// compiler-emitted witness tables if the SDK layout or toolchain changes.
#define ENCORE_WITNESS_TABLE(name, size) \
    __attribute__((used, visibility("default"), section("__DATA,__data"))) \
    void *name[size]

ENCORE_WITNESS_TABLE(encoreInsetListStyleWP, 3) __asm__("_$s7SwiftUI14InsetListStyleVAA0dE0AAWP");
ENCORE_WITNESS_TABLE(encorePageTabViewStyleWP, 3) __asm__("_$s7SwiftUI16PageTabViewStyleVAA0deF0AAWP");
ENCORE_WITNESS_TABLE(encoreSafeAreaRegionsWP, 6) __asm__("_$s7SwiftUI30_SafeAreaRegionsIgnoringLayoutVAA12ViewModifierAAWP");

extern unsigned char encoreInsetListStyleAAMc[] __asm__("_$s7SwiftUI14InsetListStyleVAA0dE0AAMc");
extern unsigned char encorePageTabViewStyleAAMc[] __asm__("_$s7SwiftUI16PageTabViewStyleVAA0deF0AAMc");
extern unsigned char encoreSafeAreaRegionsAAMc[] __asm__("_$s7SwiftUI30_SafeAreaRegionsIgnoringLayoutVAA12ViewModifierAAMc");

static void encoreFillWitnessTable(void *const *table, size_t outputCount,
                                   const unsigned char *descriptor,
                                   const unsigned *indices) {
    unsigned char *out = (unsigned char *)table;
    for (size_t i = 0; i < outputCount; i++) {
        unsigned index = indices ? indices[i] : (unsigned)i;
        const unsigned char *field = descriptor + 20 + index * 8 + 4;
        int32_t relative;
        __builtin_memcpy(&relative, field, sizeof(relative));
        const void *witness = (const void *)(field + relative);
        __builtin_memcpy(out + (i + 1) * sizeof(void *), &witness, sizeof(witness));
    }
    const void *header = (const void *)descriptor;
    __builtin_memcpy(out, &header, sizeof(header));
}

__attribute__((constructor))
static void encoreInstallSwiftUIWitnessTables(void) {
    // ListStyle and TabViewStyle each have the same two requirements on iOS 13.
    encoreFillWitnessTable(encoreInsetListStyleWP, 2, encoreInsetListStyleAAMc, 0);
    encoreFillWitnessTable(encorePageTabViewStyleWP, 2, encorePageTabViewStyleAAMc, 0);
    // ViewModifier order on iOS 13 skips _viewListCount (added in iOS 14).
    static const unsigned viewModifierWitnessIndices[] = { 0, 1, 2, 3, 5 };
    encoreFillWitnessTable(encoreSafeAreaRegionsWP, 5, encoreSafeAreaRegionsAAMc,
                           viewModifierWitnessIndices);
}
