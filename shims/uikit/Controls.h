#pragma once
// Compiled only into the guarded plug-in. Keep Objective-C retain conventions
// for the factory methods (+0) and timing parameters' init methods (+1).
#include "../common/PrimaryAction.h"
#import <UIKit/UIKit.h>
#include "Traits.h"

static void showIndicators(UIScrollView *view, SEL cmd, void (^changes)(void)) {
    CGPoint before = view.contentOffset;
    changes();
    if (!CGPointEqualToPoint(before, view.contentOffset)) [view flashScrollIndicators];
}

static BOOL prefersRTFD(NSAttributedString *string, SEL cmd, NSRange range) {
    return [string containsAttachmentsInRange:range];
}

static CGAffineTransform caretTransform(id input, SEL cmd, UITextPosition *position) {
    // The documented default for controls that don't rotate their caret.
    return CGAffineTransformIdentity;
}

static id timing(UISpringTimingParameters *parameters, SEL cmd, double duration,
                 CGFloat bounce, CGVector velocity) {
    // Unit mass. Model the duration as the undamped period and map bounce
    // to a damping ratio. Bound the extremes for iOS 16's spring solver.
    CGFloat ratio = bounce < 0 ? 1. / MAX(.05, 1. + bounce) : MAX(.01, 1. - bounce);
    if (duration <= 0 || !isfinite(duration))
        return [parameters initWithDampingRatio:MIN(1., ratio) initialVelocity:velocity];
    CGFloat frequency = 2 * M_PI / MAX(duration, .001);
    return [parameters initWithMass:1 stiffness:frequency * frequency
                           damping:2 * ratio * frequency initialVelocity:velocity];
}

static id timingAtRest(UISpringTimingParameters *parameters, SEL cmd, double duration, CGFloat bounce) {
    return timing(parameters, cmd, duration, bounce, CGVectorMake(0, 0));
}

// On iOS 16 haptics are device-wide. Preserve style, type, and intensity
// without attaching a generator to the view or synthesizing locations.
static id feedback(Class cls, SEL cmd, UIView *view) {
    return [[[cls alloc] init] autorelease];
}

static id impactFeedback(Class cls, SEL cmd, UIImpactFeedbackStyle style, UIView *view) {
    return [[(UIImpactFeedbackGenerator *)[cls alloc] initWithStyle:style] autorelease];
}

static void impact(UIImpactFeedbackGenerator *generator, SEL cmd, CGPoint point) {
    [generator impactOccurred];
}

static void impactIntensity(UIImpactFeedbackGenerator *generator, SEL cmd, CGFloat intensity, CGPoint point) {
    [generator impactOccurredWithIntensity:intensity];
}

static void notifyFeedback(UINotificationFeedbackGenerator *generator, SEL cmd,
                           UINotificationFeedbackType type, CGPoint point) {
    [generator notificationOccurred:type];
}

static void selectionFeedback(UISelectionFeedbackGenerator *generator, SEL cmd, CGPoint point) {
    [generator selectionChanged];
}

// Newer generic list configurations default to plain lists when no list
// environment is available. Use the corresponding plain iOS 16 factories.
static id backgroundCell(Class cls, SEL cmd) { return [cls listPlainCellConfiguration]; }
static id backgroundSection(Class cls, SEL cmd) { return [cls listPlainHeaderFooterConfiguration]; }
static id contentHeader(Class cls, SEL cmd) { return [cls plainHeaderConfiguration]; }
static id contentFooter(Class cls, SEL cmd) { return [cls plainFooterConfiguration]; }
static NSInteger defaultEnvironment(id traits, SEL cmd) { return 0; }

// iOS 15 asks UIKit to reevaluate rotation globally. It has no per-controller invalidation.
static void updateOrientations(UIViewController *controller, SEL cmd) {
    [UIViewController attemptRotationToDeviceOrientation];
}

static void install_controls(void) {
    add_missing(objc_getClass("UIViewController"), "setNeedsUpdateOfSupportedInterfaceOrientations",
                (IMP)updateOrientations, "v@:");
    add_missing(objc_getClass("UIScrollView"), "withScrollIndicatorsShownForContentOffsetChanges:",
                (IMP)showIndicators, "v@:@?");
    add_missing(objc_getClass("UIControl"), "performPrimaryAction", (IMP)encorePerformPrimaryAction, "v@:");
    add_missing(objc_getClass("NSAttributedString"), "prefersRTFDInRange:", (IMP)prefersRTFD,
                "B@:{_NSRange=QQ}");
    add_missing(objc_getClass("UITextField"), "caretTransformForPosition:", (IMP)caretTransform,
                "{CGAffineTransform=dddddd}@:@");
    add_missing(objc_getClass("UITextView"), "caretTransformForPosition:", (IMP)caretTransform,
                "{CGAffineTransform=dddddd}@:@");
    Class spring = objc_getClass("UISpringTimingParameters");
    add_missing(spring, "initWithDuration:bounce:initialVelocity:", (IMP)timing, "@@:dd{CGVector=dd}");
    add_missing(spring, "initWithDuration:bounce:", (IMP)timingAtRest, "@@:dd");

    add_missing(objc_getMetaClass("UIFeedbackGenerator"), "feedbackGeneratorForView:", (IMP)feedback, "@@:@");
    add_missing(objc_getMetaClass("UIImpactFeedbackGenerator"), "feedbackGeneratorWithStyle:forView:",
                (IMP)impactFeedback, "@@:q@");
    Class generator = objc_getClass("UIImpactFeedbackGenerator");
    add_missing(generator, "impactOccurredAtLocation:", (IMP)impact, "v@:{CGPoint=dd}");
    add_missing(generator, "impactOccurredWithIntensity:atLocation:", (IMP)impactIntensity, "v@:d{CGPoint=dd}");
    add_missing(objc_getClass("UINotificationFeedbackGenerator"), "notificationOccurred:atLocation:",
                (IMP)notifyFeedback, "v@:q{CGPoint=dd}");
    add_missing(objc_getClass("UISelectionFeedbackGenerator"), "selectionChangedAtLocation:",
                (IMP)selectionFeedback, "v@:{CGPoint=dd}");

    Class background = objc_getMetaClass("UIBackgroundConfiguration");
    add_missing(background, "listCellConfiguration", (IMP)backgroundCell, "@@:");
    add_missing(background, "listHeaderConfiguration", (IMP)backgroundSection, "@@:");
    add_missing(background, "listFooterConfiguration", (IMP)backgroundSection, "@@:");
    Class content = objc_getMetaClass("UIListContentConfiguration");
    add_missing(content, "headerConfiguration", (IMP)contentHeader, "@@:");
    add_missing(content, "footerConfiguration", (IMP)contentFooter, "@@:");
    add_missing(objc_getClass("UITraitCollection"), "listEnvironment", (IMP)defaultEnvironment, "q@:");
}
