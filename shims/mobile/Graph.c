// Observation reads can occur outside a SwiftUI update. Never ask for
// the current attribute unless SwiftUI has installed a subgraph.
#include "../common/ElleKit.h"
#include <stdint.h>
#include <pthread.h>
#include <CoreFoundation/CoreFoundation.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

// Diagnostic: /private/var/tmp/encore-log-observation also records how each refresh went.
static void refreshLog(const char *fmt, uint64_t a, uint64_t b, uint64_t c) {
    if (access("/private/var/tmp/encore-log-observation", F_OK)) return;
    FILE *f = fopen("/private/var/tmp/encore-observation.txt", "a");
    if (!f) return;
    fprintf(f, fmt, (unsigned long long)a, (unsigned long long)b, (unsigned long long)c);
    fputc('\n', f);
    fclose(f);
}

typedef struct { const void *const *type; const void *body; } AttributeInfo;
static AttributeInfo (*attributeInfo)(uint32_t);

// The Swift type of the rule behind an attribute, for the log.
static void typeLog(uint32_t attr) {
    if (access("/private/var/tmp/encore-log-observation", F_OK)) return;
    CFStringRef (*describe)(const void *) = dlsym(RTLD_DEFAULT, "AGTypeDescription");
    FILE *f = fopen("/private/var/tmp/encore-observation.txt", "a");
    if (!f) return;
    CFStringRef name = attributeInfo && describe && !(attr & 3) ? describe(*attributeInfo(attr).type) : NULL;
    char text[600] = "?";
    if (name) CFStringGetCString(name, text, sizeof text, kCFStringEncodingUTF8);
    if (name) CFRelease(name);
    fprintf(f, "  is %s\n", text);
    fclose(f);
}

typedef struct { uint32_t id, seed; } Weak;
static const uint32_t *none;

static uint32_t (*current)(void);
static uintptr_t (*clearUpdate)(void);
static void (*setUpdate)(uintptr_t);
static Weak (*create)(uint32_t);
static uint32_t (*resolve)(Weak);
static void (*invalidateValue)(uint32_t);
static CFTypeRef (*graphFor)(uint32_t);
static void (*needsUpdate)(CFTypeRef);
static const void *(*contextOf)(CFTypeRef);             // SwiftUI's object for the graph, which its hosting view holds

// A view with a property wrapper (@Environment, @Bindable, ...) is a DynamicBody. When its attribute is invalidated, it runs
// its body only if a wrapper or the view itself changed, or if it has no value yet. A changed model is neither, so such a
// view kept showing the old state: Claude's project list stayed on its loading rows. Claim "no value yet" once, for the
// invalidated attribute alone.
static uint32_t pendingBodies[256];
static unsigned pendingBodyCount;
static const void *(*outputValue)(const void *);

static const void *outputValueOnce(const void *type) {
    if (__builtin_expect(pendingBodyCount != 0, 0) && pthread_main_np()) {
        uint32_t attr = current();
        for (unsigned i = 0; i < pendingBodyCount; i++) {
            if (pendingBodies[i] != attr) continue;
            pendingBodies[i] = pendingBodies[--pendingBodyCount];
            return NULL;
        }
    }
    return outputValue(type);
}

// Other rules take a missing value for "set everything up", which must not happen twice.
static const char *ruleName(uint32_t attr) {
    if (!attributeInfo || (attr & 3)) return "";
    const uintptr_t *metadata = *attributeInfo(attr).type;
    if (!metadata || metadata[0] != 0x200) return "";      // a struct; its descriptor names it
    const int32_t *name = (const int32_t *)metadata[1] + 2;
    return (const char *)name + *name;
}
static _Bool isDynamicBody(uint32_t attr) { return !strcmp(ruleName(attr), "DynamicBody"); }

// Whether a reader is the body of a view: that runs as a whole, so a single read says that it has seen every change before it.
// A layout can read some of its models and not others.
_Bool encoreReaderIsBody(uint64_t reader) {
    if (!pthread_main_np() || !resolve || !none) return 0;
    const uint32_t attr = resolve((Weak){(uint32_t)reader, (uint32_t)(reader >> 32)});
    if (!attr || attr == *none) return 0;
    const char *name = ruleName(attr);
    return !strcmp(name, "DynamicBody") || !strcmp(name, "StaticBody");
}

// Whether a reader is the attribute that makes and updates a UIKit representable.
_Bool encoreReaderIsRepresentable(uint64_t reader) {
    if (!pthread_main_np() || !resolve || !none) return 0;
    const uint32_t attr = resolve((Weak){(uint32_t)reader, (uint32_t)(reader >> 32)});
    return attr && attr != *none && !strcmp(ruleName(attr), "PlatformViewChild");
}

// Whether a reader is a container that makes its children: what is read then belongs to a value being set up, such as the first
// value of a @State. Newer versions do not watch that, and the container does not read it again.
_Bool encoreReaderIsContainer(uint64_t reader) {
    if (!pthread_main_np() || !resolve || !none) return 0;
    const uint32_t attr = resolve((Weak){(uint32_t)reader, (uint32_t)(reader >> 32)});
    return attr && attr != *none && !strcmp(ruleName(attr), "DynamicContainerInfo");
}

static void runBodyOnce(uint32_t attr) {
    if (!outputValue || !isDynamicBody(attr)) return;
    for (unsigned i = 0; i < pendingBodyCount; i++) if (pendingBodies[i] == attr) return;
    if (pendingBodyCount < sizeof pendingBodies / sizeof *pendingBodies) pendingBodies[pendingBodyCount++] = attr;
}

static void loadGraph(void) {
    CFTypeRef (*makeGraph)(void) = dlsym(RTLD_DEFAULT, "AGGraphCreate");
    if (!makeGraph) return;
    CFTypeRef bootstrap = makeGraph();
    if (!bootstrap) return;
    CFRelease(bootstrap);
    clearUpdate = dlsym(RTLD_DEFAULT, "AGGraphClearUpdate");
    setUpdate = dlsym(RTLD_DEFAULT, "AGGraphSetUpdate");
    current = dlsym(RTLD_DEFAULT, "AGGraphGetCurrentAttribute");
    none = dlsym(RTLD_DEFAULT, "AGAttributeNil");
    create = dlsym(RTLD_DEFAULT, "AGCreateWeakAttribute");
    resolve = dlsym(RTLD_DEFAULT, "AGWeakAttributeGetAttribute");
    invalidateValue = dlsym(RTLD_DEFAULT, "AGGraphInvalidateValue");
    graphFor = dlsym(RTLD_DEFAULT,"AGGraphGetAttributeGraph");
    needsUpdate = dlsym(RTLD_DEFAULT,"AGGraphSetNeedsUpdate");
    contextOf = dlsym(RTLD_DEFAULT, "AGGraphGetContext");
    attributeInfo = dlsym(RTLD_DEFAULT, "AGGraphGetAttributeInfo");
    EncoreHookFunction hook = encoreHookFunction();
    void *output = dlsym(RTLD_DEFAULT, "AGGraphGetOutputValue");
    if (hook && output && current) hook(output, (void *)outputValueOnce, (void **)&outputValue);
}

uint64_t encoreViewReader(void) {
    if (!pthread_main_np()) return 0;
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, loadGraph);
    if (!clearUpdate || !setUpdate || !current || !none || !create || !resolve) return 0;
    uintptr_t saved = clearUpdate();
    uintptr_t update = saved & ~(uintptr_t)1;
    if (!update) {
        setUpdate(saved);
        return 0;
    }
    setUpdate(update);
    uint32_t attr = current();
    setUpdate(saved);
    if (!attr || attr == *none) return 0;
    Weak handle = create(attr);
    return ((uint64_t)handle.seed << 32) | handle.id;
}

// Whether a reader's view is still there and on the screen.
_Bool encoreReaderIsShown(uint64_t reader) {
    extern _Bool encoreGraphIsShown(const void *);
    if (!pthread_main_np() || !resolve || !none || !graphFor || !contextOf) return 0;
    const uint32_t attr = resolve((Weak){(uint32_t)reader, (uint32_t)(reader >> 32)});
    CFTypeRef graph = attr && attr != *none ? graphFor(attr) : NULL;
    return graph && encoreGraphIsShown(contextOf(graph));
}

void encoreRefreshReader(uint64_t reader) {
    if (!pthread_main_np() || !reader || !resolve || !none) return;
    uint32_t attr = resolve((Weak){(uint32_t)reader, (uint32_t)(reader >> 32)});
    refreshLog("refresh reader=%llu attr=%llx none=%llx", reader, attr, *none);
    if (attr && attr != *none) {
        typeLog(attr);
        extern void encoreNudgeHostingViews(const void *);
        CFTypeRef graph = graphFor ? graphFor(attr) : NULL;
        const void *context = graph && contextOf ? contextOf(graph) : NULL;
        extern _Bool encoreSignalForView(uint64_t);
        if (encoreSignalForView(reader)) {
            refreshLog("  signalled reader %llu%.0llu%.0llu", reader, 0, 0);
            encoreNudgeHostingViews(context);
            return;
        }
        if (!invalidateValue || (attr & 3)) { refreshLog("  skipped attr&3 %llx%.0llu%.0llu", attr, 0, 0); return; }
        runBodyOnce(attr);
        invalidateValue(attr);
        if (needsUpdate) {
           refreshLog("  invalidated; graph=%llx%.0llu%.0llu", (uint64_t)(uintptr_t)graph, 0, 0);
           if (graph) needsUpdate(graph);
        }
        encoreNudgeHostingViews(context);
    }
}
