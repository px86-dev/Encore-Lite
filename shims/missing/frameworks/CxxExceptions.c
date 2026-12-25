// libc++ passes on more of libc++abi since iOS 17, and newer compilers take these from there. iOS 16 has them in libc++abi only, so an app
// that asks libc++ does not start (T3 Code, issue 24).
#include <dlfcn.h>
#include <stdlib.h>

static void *find(const char *name) {
    void *library = dlopen("/usr/lib/libc++abi.dylib", RTLD_LAZY), *function = library ? dlsym(library, name) : NULL;
    if (!function) abort();
    return function;
}
#define PASS_ON(result, name, parameters, arguments) \
    __attribute__((visibility("default"))) result name parameters { \
        static result (*real) parameters; \
        result (*function) parameters = __atomic_load_n(&real, __ATOMIC_ACQUIRE); \
        if (!function) __atomic_store_n(&real, function = (result (*) parameters)find(#name), __ATOMIC_RELEASE); \
        return function arguments; \
    }
PASS_ON(void, __cxa_increment_exception_refcount, (void *object), (object))
PASS_ON(void, __cxa_decrement_exception_refcount, (void *object), (object))
PASS_ON(void *, __cxa_current_primary_exception, (void), ())
