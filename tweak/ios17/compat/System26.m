// Small things of iOS 26 outside Swift.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>

#define EXPORT __attribute__((visibility("default")))

#if !defined(ENCORE_SYSTEM) || ENCORE_SYSTEM < 17
// None of the protections of iOS 26 is on.
extern uint64_t encoreSecurityConfig(void) __asm__("_os_security_config_get");
EXPORT uint64_t encoreSecurityConfig(void) { return 0; }

extern NSString *const encoreScreenTime __asm__("_WKWebsiteDataTypeScreenTime");
EXPORT NSString *const encoreScreenTime = @"WKWebsiteDataTypeScreenTime";

// CALayer.preferredDynamicRange. An older layer does not know the property, but the app reads the name first.
extern NSString *const encoreRangeAutomatic __asm__("_CADynamicRangeAutomatic"), *const encoreRangeStandard __asm__("_CADynamicRangeStandard"),
                *const encoreRangeConstrained __asm__("_CADynamicRangeConstrainedHigh"), *const encoreRangeHigh __asm__("_CADynamicRangeHigh");
EXPORT NSString *const encoreRangeAutomatic = @"automatic", *const encoreRangeStandard = @"standard", *const encoreRangeConstrained = @"constrainedHigh", *const encoreRangeHigh = @"high";

// Glass is a blur here. UIKit makes the object, of a class of its own; what only glass can be told is kept with it.
__attribute__((visibility("default"), objc_runtime_name("UIGlassEffect"))) @interface EncoreGlassEffect : UIBlurEffect
@end
static BOOL interactive(id self, SEL _cmd) { return [objc_getAssociatedObject(self, @selector(isInteractive)) boolValue]; }
static void setInteractive(id self, SEL _cmd, BOOL on) { objc_setAssociatedObject(self, @selector(isInteractive), @(on), OBJC_ASSOCIATION_RETAIN); }
static id tint(id self, SEL _cmd) { return objc_getAssociatedObject(self, @selector(tintColor)); }
static void setTint(id self, SEL _cmd, id color) { objc_setAssociatedObject(self, @selector(tintColor), color, OBJC_ASSOCIATION_COPY); }
@implementation EncoreGlassEffect
+ (void)initialize {
    if (self != EncoreGlassEffect.class) return;
    class_addMethod(UIBlurEffect.class, @selector(isInteractive), (IMP)interactive, "B@:");
    class_addMethod(UIBlurEffect.class, @selector(setInteractive:), (IMP)setInteractive, "v@:B");
    class_addMethod(UIBlurEffect.class, @selector(tintColor), (IMP)tint, "@@:");
    class_addMethod(UIBlurEffect.class, @selector(setTintColor:), (IMP)setTint, "v@:@");
}
+ (UIBlurEffect *)effectWithStyle:(UIBlurEffectStyle)style {       // 0 regular, 1 clear
    return [UIBlurEffect effectWithStyle:(NSInteger)style == 1 ? UIBlurEffectStyleSystemUltraThinMaterial : UIBlurEffectStyleSystemMaterial];
}
- (instancetype)init { return (id)[EncoreGlassEffect effectWithStyle:0]; }
@end
#endif

// Task.immediate starts the task on this very thread. A job that runs clears the thread's current task, which has to be there again afterwards.
// Its place is one the system keeps for Swift; if it is not what is expected there, the task starts like any other.
typedef struct { void *identity; uintptr_t implementation; } ExecutorRef;
extern void *swift_retain(void *);
extern void *swift_task_getCurrent(void) __attribute__((swiftcall));
extern void swift_job_run(void *job, ExecutorRef executor) __attribute__((swiftcall));
extern void swift_task_enqueue(void *job, ExecutorRef executor) __attribute__((swiftcall));
enum { CURRENT_TASK = 103 };
static void **threadValues(void) {
    uintptr_t base;
    __asm__("mrs %0, TPIDRRO_EL0" : "=r"(base));
    return (void **)(base & ~(uintptr_t)7);
}
EXPORT __attribute__((swiftcall)) void encoreTaskImmediate(void *task, ExecutorRef executor) __asm__("_swift_task_immediate");
EXPORT __attribute__((swiftcall)) void encoreTaskImmediate(void *task, ExecutorRef executor) {
    void **current = &threadValues()[CURRENT_TASK], *before = swift_task_getCurrent();
    swift_retain(task);
    if (*current != before) { swift_task_enqueue(task, executor); return; }
    *current = NULL;
    swift_job_run(task, executor);
    threadValues()[CURRENT_TASK] = before;
}
