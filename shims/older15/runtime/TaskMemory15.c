// Memory of tasks on iOS 15.0 to 15.3, for `async let`.
//
// The library there rounds what a task asks for up to 8 bytes; since iOS 15.4 it is 16. A task made by `async let` lies in the memory of its parent,
// and the library changes 16 bytes of it at once, with an instruction (casp on A12 and later) that ends the app with SIGBUS unless the place is a
// multiple of 16. So Claude closed a few seconds after each start on iOS 15.0, with the main thread somewhere else each time (issues 277, 301, 325).
//
// - What the app asks for goes to a multiple of 16: 8 bytes further when the library's own place is not one, with that distance in front of it.
//   In front of the library's own places is the address of a slab, which is never that small.
// - The task of an `async let` lies in a variable of the parent, which is memory of the app, or is asked for by the library when it is too large. A
//   filler before it makes the next place right. It keeps where the app goes on after the `async let`, and is given back right before that.
#include <dlfcn.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define SWIFT __attribute__((swiftcall, visibility("default"), used))
#define ASYNC __attribute__((swiftasynccall))
#define CONTEXT __attribute__((swift_async_context))
#define SELF __attribute__((swift_context))

typedef __attribute__((swiftcall)) void *(*Allocate)(size_t);
typedef __attribute__((swiftcall)) void (*Free)(void *);
typedef __attribute__((swiftcall)) void *(*Current)(void);
typedef __attribute__((swiftcall)) void (*Begin)(void *, void *, const void *, void *, void *, void *);
typedef ASYNC void (*Continuation)(void *CONTEXT, void *SELF);
typedef ASYNC void (*End)(void *CONTEXT, void *, void *, Continuation, void *);
static Allocate allocate; static Free release; static Current current; static Begin begin; static End finish, consume, consumeThrowing;
static bool rounds8, fills;

#ifdef ENCORE_TEST_TASK_MEMORY
int encoreTestMode;         // 1: places as on iOS 15.0 without the repair, 2: every place moved by 16, 3: fillers (on a system that needs neither)
int encoreTestFillers, encoreTestEnded;
#endif

// Whether swift_task_alloc adds 7 to a size, and not 15: `add x8, xN, #7`.
static bool addsSeven(const uint32_t *code) {
    for (int i = 0; i < 100; i++) {
        const uint32_t add = code[i] & 0xfffffc1f;
        if (add == 0x91001c08) return true;
        if (add == 0x91003c08) return false;
    }
    return false;
}

__attribute__((constructor)) static void find(void) {
    if (allocate) return;
    const char *path = "/usr/lib/swift/libswift_Concurrency.dylib";
    void *library = dlopen(path, RTLD_LAZY | RTLD_NOLOAD);
    if (!library) library = dlopen(path, RTLD_LAZY);
    if (!library) return;
    release = (Free)dlsym(library, "swift_task_dealloc"); current = (Current)dlsym(library, "swift_task_getCurrent");
    begin = (Begin)dlsym(library, "swift_asyncLet_begin"); finish = (End)dlsym(library, "swift_asyncLet_finish");
    consume = (End)dlsym(library, "swift_asyncLet_consume"); consumeThrowing = (End)dlsym(library, "swift_asyncLet_consume_throwing");
    Allocate found = (Allocate)dlsym(library, "swift_task_alloc");
    rounds8 = fills = found && addsSeven((const uint32_t *)found);
    allocate = found;
}

SWIFT void *swift_task_alloc(size_t size) {
    if (!allocate) find();                                      // code that runs before our constructor
#ifdef ENCORE_TEST_TASK_MEMORY
    if (encoreTestMode == 1 || encoreTestMode == 2) {
        const uintptr_t distance = encoreTestMode == 1 ? 8 : 16, place = (uintptr_t)allocate(size + 16) + distance;
        ((uintptr_t *)place)[-1] = distance; return (void *)place;
    }
#endif
    if (!rounds8) return allocate(size);
    uintptr_t place = (uintptr_t)allocate(((size + 15) & ~(size_t)15) + 8);
    if (!(place & 15)) return (void *)place;
    *(uintptr_t *)place = 8;
    return (void *)(place + 8);
}

SWIFT void swift_task_dealloc(void *place) {
    if (!allocate) find();
    const uintptr_t distance = ((uintptr_t *)place)[-1];
    release(distance == 8 || distance == 16 ? (char *)place - distance : place);
}

typedef struct { uintptr_t mark; void *let; Continuation next; } Filler;
enum { kAllocator = 0x60, kHeader = 0x10 };                     // in a task: its last place, which begins with the address of the one before
static const uintptr_t kMark = 0x656e636f72656c74;

static Filler *fillerOf(void *let) {
    char *task = current();
    for (void **place = task ? *(void ***)(task + kAllocator) : NULL; place; place = *place) {
        Filler *filler = (Filler *)((char *)place + kHeader);
        if (filler->mark == kMark && (!let || filler->let == let)) return filler;
        if (!let) return NULL;                                  // only the last one
    }
    return NULL;
}

SWIFT void swift_asyncLet_begin(void *let, void *options, const void *result, void *entry, void *context, void *buffer) {
    if (!allocate) find();
#ifdef ENCORE_TEST_TASK_MEMORY
    if (encoreTestMode == 3) fills = true;
#endif
    if (fills) {
        void *next = allocate(8);
        const bool right = !((uintptr_t)next & 15);
        release(next);
        Filler *filler = allocate(right ? 32 : 24);             // with 16 in front of each: the place after it is right in both cases
        *filler = (Filler){kMark, let, NULL};
#ifdef ENCORE_TEST_TASK_MEMORY
        __atomic_add_fetch(&encoreTestFillers, 1, __ATOMIC_RELAXED);
#endif
    }
    begin(let, options, result, entry, context, buffer);
}

// The task is gone, and the filler is the last place again.
static ASYNC void ended(void *CONTEXT context, void *SELF error) {
    Filler *filler = fillerOf(NULL);
    if (!filler) __builtin_trap();
    Continuation next = filler->next;
    filler->mark = 0;
    release(filler);
#ifdef ENCORE_TEST_TASK_MEMORY
    __atomic_add_fetch(&encoreTestEnded, 1, __ATOMIC_RELAXED);
#endif
    __attribute__((musttail)) return next(context, error);
}

static Continuation after(void *let, Continuation next) {
    Filler *filler = fills ? fillerOf(let) : NULL;
    if (!filler) return next;                                   // begun by code that is not patched
    filler->next = next;
    return ended;
}

#define END(name, original) \
    __attribute__((visibility("default"), used)) ASYNC void name(void *CONTEXT context, void *let, void *buffer, Continuation next, void *frame) { \
        next = after(let, next); __attribute__((musttail)) return original(context, let, buffer, next, frame); }
END(swift_asyncLet_finish, finish)
END(swift_asyncLet_consume, consume)
END(swift_asyncLet_consume_throwing, consumeThrowing)
