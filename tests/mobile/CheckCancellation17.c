// Check the forwarding ABI and make sure the fallback never caches or
// invents a cancellation result. No Swift runtime required for this test.
#include <assert.h>
#include "../../shims/missing/runtime/TaskEntries.c"

static bool cancelled;
static int fakeTask;
__attribute__((swiftcall)) bool swift_task_isCancelled(void *task) {
    assert(task == &fakeTask);
    return cancelled;
}

__attribute__((swiftcall)) Executor swift_task_getMainExecutor(void) { return (Executor){0}; }
__attribute__((swiftcall)) void swift_job_run(void *job, Executor executor) {}
__attribute__((swiftcall)) void swift_taskGroup_initialize(void *group, const void *type) {}
__attribute__((swiftcall)) bool encore_is_current_executor(Executor executor) { return false; }

int main(void) {
    assert(!swift_task_isCancelledWithFlags(&fakeTask, 0));
    cancelled = true;
    assert(swift_task_isCancelledWithFlags(&fakeTask, 0));
    assert(swift_task_isCancelledWithFlags(&fakeTask, 1));
    return 0;
}
