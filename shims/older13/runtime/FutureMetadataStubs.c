// Placeholder Swift metadata accessors (*Ma) for unavailable iOS 14-26
// framework types that iOS 13.1's Swift 5.1 runtime eagerly touches during
// __swift5_proto conformance scans (e.g. Swift.Error bridging).
#if defined(__aarch64__)

#define ENC13_MA_VALUE(sym) \
    ".globl " #sym "\n" \
    ".set " #sym ", _encore13_placeholder_value_ma\n"

#define ENC13_MA_ENUM(sym) \
    ".globl " #sym "\n" \
    ".set " #sym ", _encore13_placeholder_enum_ma\n"

#define ENC13_MA_OBJECT(sym) \
    ".globl " #sym "\n" \
    ".set " #sym ", _encore13_placeholder_object_ma\n"

__asm__(
    ".text\n"
    ".p2align 2\n"
    ".private_extern _encore13_placeholder_value_ma\n"
    "_encore13_placeholder_value_ma:\n"
    "    stp x29, x30, [sp, #-16]!\n"
    "    mov x29, sp\n"
    "    bl _encore13_placeholder_value_meta\n"
    "    mov x1, #0\n"
    "    ldp x29, x30, [sp], #16\n"
    "    ret\n"

    ".p2align 2\n"
    ".private_extern _encore13_placeholder_enum_ma\n"
    "_encore13_placeholder_enum_ma:\n"
    "    stp x29, x30, [sp, #-16]!\n"
    "    mov x29, sp\n"
    "    bl _encore13_placeholder_enum_meta\n"
    "    mov x1, #0\n"
    "    ldp x29, x30, [sp], #16\n"
    "    ret\n"

    ".p2align 2\n"
    ".private_extern _encore13_placeholder_object_ma\n"
    "_encore13_placeholder_object_ma:\n"
    "    stp x29, x30, [sp, #-16]!\n"
    "    mov x29, sp\n"
    "    bl _encore13_placeholder_object_meta\n"
    "    mov x1, #0\n"
    "    ldp x29, x30, [sp], #16\n"
    "    ret\n"

    // AppIntents (9)
    ENC13_MA_OBJECT(_$s10AppIntents0A17DependencyManagerCMa)
    ENC13_MA_ENUM(_$s10AppIntents0A19ShortcutPhraseTokenOMa)
    ENC13_MA_VALUE(_$s10AppIntents0A8ShortcutVMa)
    ENC13_MA_VALUE(_$s10AppIntents11IntentModesV14ForegroundModeVMa)
    ENC13_MA_VALUE(_$s10AppIntents11IntentModesVMa)
    ENC13_MA_VALUE(_$s10AppIntents12IntentDialogVMa)
    ENC13_MA_VALUE(_$s10AppIntents21DisplayRepresentationV5ImageVMa)
    ENC13_MA_ENUM(_$s10AppIntents23InputConnectionBehaviorOMa)
    ENC13_MA_VALUE(_$s10AppIntents25TypeDisplayRepresentationVMa)

    // Foundation (8)
    ENC13_MA_VALUE(_$s10Foundation17KeyPathComparatorVMa)
    ENC13_MA_VALUE(_$s10Foundation23LocalizedStringResourceVMa)
    ENC13_MA_VALUE(_$s10Foundation6LocaleV10ComponentsVMa)
    ENC13_MA_VALUE(_$s10Foundation6LocaleV12LanguageCodeVMa)
    ENC13_MA_VALUE(_$s10Foundation6LocaleV6RegionVMa)
    ENC13_MA_VALUE(_$s10Foundation6LocaleV8CurrencyVMa)
    ENC13_MA_VALUE(_$s10Foundation6LocaleV8LanguageVMa)
    ENC13_MA_ENUM(_$s10Foundation6LocaleV9HourCycleOMa)

    // ActivityKit (14)
    ENC13_MA_VALUE(_$s11ActivityKit0A0C0A12StateUpdatesV8IteratorVMa)
    ENC13_MA_VALUE(_$s11ActivityKit0A0C0A12StateUpdatesVMa)
    ENC13_MA_VALUE(_$s11ActivityKit0A0C0A7UpdatesV8IteratorVMa)
    ENC13_MA_VALUE(_$s11ActivityKit0A0C0A7UpdatesVMa)
    ENC13_MA_VALUE(_$s11ActivityKit0A0C16PushTokenUpdatesV8IteratorVMa)
    ENC13_MA_VALUE(_$s11ActivityKit0A0C16PushTokenUpdatesVMa)
    ENC13_MA_OBJECT(_$s11ActivityKit0A0CMa)
    ENC13_MA_VALUE(_$s11ActivityKit0A17AuthorizationInfoC0A17EnablementUpdatesV8IteratorVMa)
    ENC13_MA_VALUE(_$s11ActivityKit0A17AuthorizationInfoC0A17EnablementUpdatesVMa)
    ENC13_MA_OBJECT(_$s11ActivityKit0A17AuthorizationInfoCMa)
    ENC13_MA_VALUE(_$s11ActivityKit0A17UIDismissalPolicyVMa)
    ENC13_MA_ENUM(_$s11ActivityKit0A5StateOMa)
    ENC13_MA_VALUE(_$s11ActivityKit0A7ContentVMa)
    ENC13_MA_VALUE(_$s11ActivityKit8PushTypeVMa)

    // DeclaredAgeRange (7)
    ENC13_MA_VALUE(_$s16DeclaredAgeRange0bC7ServiceV0bC0VMa)
    ENC13_MA_ENUM(_$s16DeclaredAgeRange0bC7ServiceV0bC11DeclarationOMa)
    ENC13_MA_VALUE(_$s16DeclaredAgeRange0bC7ServiceV16ParentalControlsVMa)
    ENC13_MA_ENUM(_$s16DeclaredAgeRange0bC7ServiceV17RegulatoryFeatureOMa)
    ENC13_MA_ENUM(_$s16DeclaredAgeRange0bC7ServiceV5ErrorOMa)
    ENC13_MA_ENUM(_$s16DeclaredAgeRange0bC7ServiceV8ResponseOMa)
    ENC13_MA_VALUE(_$s16DeclaredAgeRange0bC7ServiceVMa)

    // FoundationModels (25)
    ENC13_MA_VALUE(_$s16FoundationModels10TranscriptV14ResponseFormatVMa)
    ENC13_MA_ENUM(_$s16FoundationModels10TranscriptV5EntryOMa)
    ENC13_MA_ENUM(_$s16FoundationModels10TranscriptV7SegmentOMa)
    ENC13_MA_VALUE(_$s16FoundationModels10TranscriptVMa)
    ENC13_MA_VALUE(_$s16FoundationModels12GenerationIDVMa)
    ENC13_MA_ENUM(_$s16FoundationModels16GeneratedContentV4KindOMa)
    ENC13_MA_VALUE(_$s16FoundationModels16GeneratedContentVMa)
    ENC13_MA_VALUE(_$s16FoundationModels16GenerationSchemaV8PropertyVMa)
    ENC13_MA_VALUE(_$s16FoundationModels16GenerationSchemaVMa)
    ENC13_MA_VALUE(_$s16FoundationModels17GenerationOptionsV12SamplingModeVMa)
    ENC13_MA_VALUE(_$s16FoundationModels17GenerationOptionsVMa)
    ENC13_MA_VALUE(_$s16FoundationModels19SystemLanguageModelC10GuardrailsVMa)
    ENC13_MA_ENUM(_$s16FoundationModels19SystemLanguageModelC12AvailabilityO17UnavailableReasonOMa)
    ENC13_MA_ENUM(_$s16FoundationModels19SystemLanguageModelC12AvailabilityOMa)
    ENC13_MA_VALUE(_$s16FoundationModels19SystemLanguageModelC7UseCaseVMa)
    ENC13_MA_OBJECT(_$s16FoundationModels19SystemLanguageModelCMa)
    ENC13_MA_VALUE(_$s16FoundationModels20LanguageModelSessionC13ToolCallErrorVMa)
    ENC13_MA_VALUE(_$s16FoundationModels20LanguageModelSessionC15GenerationErrorO7ContextVMa)
    ENC13_MA_VALUE(_$s16FoundationModels20LanguageModelSessionC15GenerationErrorO7RefusalVMa)
    ENC13_MA_ENUM(_$s16FoundationModels20LanguageModelSessionC15GenerationErrorOMa)
    ENC13_MA_VALUE(_$s16FoundationModels20LanguageModelSessionC8ResponseVMa)
    ENC13_MA_OBJECT(_$s16FoundationModels20LanguageModelSessionCMa)
    ENC13_MA_VALUE(_$s16FoundationModels23DynamicGenerationSchemaV8PropertyVMa)
    ENC13_MA_VALUE(_$s16FoundationModels23DynamicGenerationSchemaVMa)
    ENC13_MA_VALUE(_$s16FoundationModels6PromptVMa)

    // VisualIntelligence (1)
    ENC13_MA_VALUE(_$s18VisualIntelligence25SemanticContentDescriptorVMa)

    // AuthenticationServices (1)
    ENC13_MA_OBJECT(_$s22AuthenticationServices19ASCredentialUpdaterCMa)

    // UIKit (13)
    ENC13_MA_VALUE(_$s5UIKit14UICornerRadiusVMa)
    ENC13_MA_VALUE(_$s5UIKit16UITraitOverridesVMa)
    ENC13_MA_VALUE(_$s5UIKit19UITraitDisplayScaleVMa)
    ENC13_MA_VALUE(_$s5UIKit21UICornerConfigurationVMa)
    ENC13_MA_VALUE(_$s5UIKit25UITraitUserInterfaceStyleVMa)
    ENC13_MA_VALUE(_$s5UIKit26UITraitHorizontalSizeClassVMa)
    ENC13_MA_ENUM(_$sSo10UITextItemC5UIKitE7ContentOMa)
    ENC13_MA_ENUM(_$sSo27UITextItemMenuConfigurationC5UIKitE7PreviewOMa)
    ENC13_MA_ENUM(_$sSo6UIViewC5UIKitE12LayoutRegionV14AdaptivityAxisOMa)
    ENC13_MA_VALUE(_$sSo6UIViewC5UIKitE12LayoutRegionVMa)
    ENC13_MA_VALUE(_$sSo6UIViewC5UIKitE14ReservedRegionV12QueryOptionsVMa)
    ENC13_MA_VALUE(_$sSo6UIViewC5UIKitE14ReservedRegionV4KindVMa)
    ENC13_MA_VALUE(_$sSo6UIViewC5UIKitE14ReservedRegionVMa)

    // StoreKit (12; InvalidRequestErrorVMa/VMn come from StoreKitCompat.swift)
    ENC13_MA_VALUE(_$s8StoreKit03AppA0O11EnvironmentVMa)
    ENC13_MA_VALUE(_$s8StoreKit11TransactionV5OfferV11PaymentModeVMa)
    ENC13_MA_VALUE(_$s8StoreKit11TransactionV5OfferVMa)
    ENC13_MA_VALUE(_$s8StoreKit11TransactionV6ReasonVMa)
    ENC13_MA_VALUE(_$s8StoreKit14AppTransactionVMa)
    ENC13_MA_ENUM(_$s8StoreKit26ExternalPurchaseCustomLinkO10NoticeTypeOMa)
    ENC13_MA_ENUM(_$s8StoreKit26ExternalPurchaseCustomLinkO12NoticeResultOMa)
    ENC13_MA_VALUE(_$s8StoreKit26ExternalPurchaseCustomLinkO5TokenVMa)
    ENC13_MA_VALUE(_$s8StoreKit7MessageV6ReasonVMa)
    ENC13_MA_VALUE(_$s8StoreKit7MessageV8MessagesV13AsyncIteratorVMa)
    ENC13_MA_VALUE(_$s8StoreKit7MessageV8MessagesVMa)
    ENC13_MA_VALUE(_$s8StoreKit7MessageVMa)

    // WidgetKit (2)
    ENC13_MA_VALUE(_$s9WidgetKit11ControlInfoVMa)
    ENC13_MA_OBJECT(_$s9WidgetKit13ControlCenterCMa)
);

#endif
