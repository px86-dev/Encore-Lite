// SQLite 3.43 added octet_length. Older engines count characters with
// length(text), which loses bytes for Unicode and stops at embedded NUL.
#include <sqlite3.h>
#include <string.h>
#include <strings.h>
#include <stddef.h>

static void octets(sqlite3_context *ctx, int count, sqlite3_value **args) {
    (void)count;
    sqlite3_value *v = args[0];
    int type = sqlite3_value_type(v);
    if (type == SQLITE_NULL) { sqlite3_result_null(ctx); return; }
    if (type == SQLITE_BLOB) {
        sqlite3_result_int(ctx, sqlite3_value_bytes(v));
        return;
    }
    if (sqlite3_user_data(ctx)) {
        if (!sqlite3_value_text16(v)) { sqlite3_result_error_nomem(ctx); return; }
        sqlite3_result_int(ctx, sqlite3_value_bytes16(v));
    } else {
        if (!sqlite3_value_text(v)) { sqlite3_result_error_nomem(ctx); return; }
        sqlite3_result_int(ctx, sqlite3_value_bytes(v));
    }
}

static void addOctets(sqlite3 *db) {
    // Register on this connection only. Never run a query against app data
    // or change sqlite3_open_v2's result if registration fails.
    static int utf16;
    const int flags = SQLITE_DETERMINISTIC | SQLITE_INNOCUOUS;
    const int encodings[] = {SQLITE_UTF8, SQLITE_UTF16LE, SQLITE_UTF16BE};
    for (int i = 0; i < 3; i++) {
        sqlite3_create_function_v2(db, "octet_length", 1, flags | encodings[i],
                                   i ? &utf16 : NULL, octets, NULL, NULL, NULL);
    }
}

// Probe only a disposable connection. Preserve vendor backports and
// extensions installed before this one. Never register on newer SQLite.
static int octetsMissing(sqlite3 *db) {
    sqlite3_stmt *query = NULL;
    int rc = sqlite3_prepare_v2(db, "SELECT octet_length(NULL)", -1, &query, NULL);
    int missing = rc == SQLITE_ERROR && strstr(sqlite3_errmsg(db), "no such function: octet_length") != NULL;
    sqlite3_finalize(query);
    return missing;
}

#include <pthread.h>
#include <dlfcn.h>

typedef int (*OpenFn)(const char *, sqlite3 **);
typedef int (*Open16Fn)(const void *, sqlite3 **);
typedef int (*OpenV2Fn)(const char *, sqlite3 **, int, const char *);
static OpenFn systemOpen;
static Open16Fn systemOpen16;
static OpenV2Fn systemOpenV2;
static pthread_once_t resolveOnce = PTHREAD_ONCE_INIT;
static pthread_once_t checkOnce = PTHREAD_ONCE_INIT;
static int enableOctets;

#if defined(__APPLE__) && !defined(ENCORE_TEST_OCTETS)
#define EXPORT_OPEN __asm__("_sqlite3_open") __attribute__((visibility("default"), used))
#define EXPORT_OPEN16 __asm__("_sqlite3_open16") __attribute__((visibility("default"), used))
#define EXPORT_OPEN_V2 __asm__("_sqlite3_open_v2") __attribute__((visibility("default"), used))
static void resolveOpen(void) {
    // Use the two-level system library handle, not our own exported names.
    void *library = dlopen("/usr/lib/libsqlite3.dylib", RTLD_LAZY | RTLD_LOCAL);
    if (library) {
        systemOpen = (OpenFn)dlsym(library, "sqlite3_open");
        systemOpen16 = (Open16Fn)dlsym(library, "sqlite3_open16");
        systemOpenV2 = (OpenV2Fn)dlsym(library, "sqlite3_open_v2");
    }
}
#else
#define EXPORT_OPEN
#define EXPORT_OPEN16
#define EXPORT_OPEN_V2
static void resolveOpen(void) {
    systemOpen = sqlite3_open;
    systemOpen16 = sqlite3_open16;
    systemOpenV2 = sqlite3_open_v2;
}
#endif

static void checkOctets(void) {
    // Probe a disposable connection on the first open. No string scan of
    // the main executable: injected dylibs can change dyld's image order, and
    // SQL may live outside __cstring or a vendor may report 3.43+ without the
    // function. SQLite is already being opened, so one :memory: probe is cheap.
    sqlite3 *probe = NULL;
    int rc = systemOpenV2
        ? systemOpenV2(":memory:", &probe, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, NULL)
        : (systemOpen ? systemOpen(":memory:", &probe) : SQLITE_CANTOPEN);
    enableOctets = rc == SQLITE_OK && probe && octetsMissing(probe);
    sqlite3_close(probe);
}

static void maybeAddOctets(int rc, sqlite3 **db) {
    if (rc == SQLITE_OK && db && *db) {
        pthread_once(&checkOnce, checkOctets);
        if (enableOctets) addOctets(*db);
    }
}

// Apple does not support process-global sqlite3_auto_extension. Use the
// existing per-app import table to adapt sqlite3_open/open16/open_v2 connections.
int encoreOpen(const char *, sqlite3 **) EXPORT_OPEN;
int encoreOpen(const char *path, sqlite3 **db) {
    pthread_once(&resolveOnce, resolveOpen);
    if (!systemOpen || systemOpen == encoreOpen) {
        if (db) *db = NULL;
        return SQLITE_CANTOPEN;
    }
    int rc = systemOpen(path, db);
    maybeAddOctets(rc, db);
    return rc;
}

int encoreOpen16(const void *, sqlite3 **) EXPORT_OPEN16;
int encoreOpen16(const void *path, sqlite3 **db) {
    pthread_once(&resolveOnce, resolveOpen);
    if (!systemOpen16 || systemOpen16 == encoreOpen16) {
        if (db) *db = NULL;
        return SQLITE_CANTOPEN;
    }
    int rc = systemOpen16(path, db);
    maybeAddOctets(rc, db);
    return rc;
}

int encoreOpenV2(const char *, sqlite3 **, int, const char *) EXPORT_OPEN_V2;
int encoreOpenV2(const char *path, sqlite3 **db, int flags, const char *vfs) {
    pthread_once(&resolveOnce, resolveOpen);
    if (!systemOpenV2 || systemOpenV2 == encoreOpenV2) {
        if (db) *db = NULL;
        return SQLITE_CANTOPEN;
    }
    int rc = systemOpenV2(path, db, flags, vfs);
    maybeAddOctets(rc, db);
    return rc;
}
