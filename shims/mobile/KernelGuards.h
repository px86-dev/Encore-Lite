// A program that names a port wrongly, or gives back memory that is not there, gets an error from the kernel or nothing at all. A program that counts as part
// of iOS is ended for it, and the entitlements that a changed app is signed with on a jailbroken phone make it count as one: Quora (vm_deallocate over a gap)
// and Netflix (a reply that does not fit) went away after a second, Quora without a crash report, as Crashlytics took it. A task can say itself what happens.
#pragma once
#include <mach/mach.h>

static inline void encore_allow_kernel_mistakes(void) { task_set_exc_guard_behavior(mach_task_self(), 0); }
