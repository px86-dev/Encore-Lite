// BrowserEngineCore calls that iOS 16 lacks. Chromium's iOS message pump uses
// be_kevent64 the way other platforms use kevent64 with a null timeout, and V8
// asks whether the JIT restrict calls are available.
//
// iOS 16 has kevent64, so the kqueue wrappers forward to it. A zero answer
// would stall that pump, so these names are exported and the rewriter binds
// them here. The restrict implementations themselves are in BrowserEngineJIT.s.
#include <sys/event.h>
#include <sys/time.h>
#include <sys/types.h>

#define EXPORT __attribute__((visibility("default")))

enum { BE_KEVENT_RETURN_IMMEDIATELY = 0x1 };

EXPORT int be_kevent64(int kq, const struct kevent64_s *changelist, int nchanges,
                       struct kevent64_s *eventlist, int nevents, unsigned int flags) {
    return kevent64(kq, changelist, nchanges, eventlist, nevents, flags, 0);
}

EXPORT int be_kevent(int kq, const struct kevent *changelist, int nchanges,
                     struct kevent *eventlist, int nevents, unsigned int flags) {
    if (flags & BE_KEVENT_RETURN_IMMEDIATELY) {
        struct timespec immediately = {0, 0};
        return kevent(kq, changelist, nchanges, eventlist, nevents, &immediately);
    }
    return kevent(kq, changelist, nchanges, eventlist, nevents, 0);
}

EXPORT int be_memory_inline_jit_restrict_with_witness_supported(void) {
    return 0;
}
