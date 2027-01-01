// STRICT tables (SQLite 3.37), for iOS 15.0 to 15.3, whose SQLite is 3.36: "near "STRICT": syntax error". Claude makes its
// whole database that way and ends itself when it cannot (issues 263, 265 and 268).
// The word is replaced with spaces, so the text keeps its length and the tail that SQLite reports stays right. The table is
// then an ordinary one: it takes values of another type, which no program that worked with STRICT gives it.
#include <ctype.h>
#include <dlfcn.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>

#ifndef ENCORE_SQLITE
#define ENCORE_SQLITE "/usr/lib/libsqlite3.dylib"
#endif
#define STRICT_SINCE 3037000
#define EXPORT(name) __asm__("_" name) __attribute__((visibility("default")))

typedef struct sqlite3 sqlite3;
typedef struct sqlite3_stmt sqlite3_stmt;
typedef int (*prepare_fn)(sqlite3 *, const char *, int, sqlite3_stmt **, const char **);
typedef int (*prepare3_fn)(sqlite3 *, const char *, int, unsigned, sqlite3_stmt **, const char **);
typedef int (*exec_fn)(sqlite3 *, const char *, int (*)(void *, int, char **, char **), void *, char **);

static struct { prepare_fn v1, v2; prepare3_fn v3; exec_fn exec; int old; } g_sqlite;
static pthread_once_t g_once = PTHREAD_ONCE_INIT;

static void load(void) {
    void *library = dlopen(ENCORE_SQLITE, RTLD_LAZY);
    if (!library) return;
    g_sqlite.v1 = (prepare_fn)dlsym(library, "sqlite3_prepare");
    g_sqlite.v2 = (prepare_fn)dlsym(library, "sqlite3_prepare_v2");
    g_sqlite.v3 = (prepare3_fn)dlsym(library, "sqlite3_prepare_v3");
    g_sqlite.exec = (exec_fn)dlsym(library, "sqlite3_exec");
    int (*version)(void) = (int (*)(void))dlsym(library, "sqlite3_libversion_number");
    g_sqlite.old = version && version() < STRICT_SINCE;
}

static int word_byte(unsigned char c) { return isalnum(c) || c == '_' || c == '$' || c >= 0x80; }
static int is_word(const char *s, size_t n, const char *word) { return strlen(word) == n && !strncasecmp(s, word, n); }

// The end of the token at s, which is not empty. Comments and blanks are tokens of their own.
static const char *token_end(const char *s) {
    if (isspace((unsigned char)*s)) { while (isspace((unsigned char)*s)) s++; return s; }
    if (s[0] == '-' && s[1] == '-') { while (*s && *s != '\n') s++; return s; }
    if (s[0] == '/' && s[1] == '*') { const char *end = strstr(s + 2, "*/"); return end ? end + 2 : s + strlen(s); }
    if (*s == '\'' || *s == '"' || *s == '`') {
        const char quote = *s++;
        for (; *s; s++) if (*s == quote) { if (s[1] != quote) return s + 1; s++; }
        return s;
    }
    if (*s == '[') { while (*s && *s != ']') s++; return *s ? s + 1 : s; }
    if (word_byte((unsigned char)*s)) { while (word_byte((unsigned char)*s)) s++; return s; }
    return s + 1;
}

// One statement, up to and with its semicolon. With `any`, the type ANY goes too: in an ordinary table that name turns the
// text '007' into the number 7, and no type at all keeps every value as it is, as ANY does in a STRICT one.
static char *statement(char *s, int any, int *strict) {
    enum { START, CREATE, TABLE, OPTIONS, OTHER } state = START;
    int depth = 0, place = 0;       // place: the token's number in a column's definition
    while (*s) {
        char *end = (char *)token_end(s);
        const size_t n = (size_t)(end - s);
        if (isspace((unsigned char)*s) || (s[0] == '-' && s[1] == '-') || (s[0] == '/' && s[1] == '*')) { s = end; continue; }
        if (*s == ';') return end;
        if (state == START) state = is_word(s, n, "CREATE") ? CREATE : OTHER;
        else if (state == CREATE) {
            if (is_word(s, n, "TABLE")) state = TABLE;
            else if (!is_word(s, n, "TEMP") && !is_word(s, n, "TEMPORARY")) state = OTHER;
        } else if (state == TABLE) {
            if (*s == '(') { if (!depth++) place = 0; }
            else if (*s == ')') { if (!--depth) state = OPTIONS; }
            else if (!depth && is_word(s, n, "AS")) state = OTHER;
            else if (depth == 1 && *s == ',') place = 0;
            else if (depth == 1 && ++place == 2 && any && is_word(s, n, "ANY")) memset(s, ' ', n);
        } else if (state == OPTIONS) {
            if (is_word(s, n, "STRICT")) { memset(s, ' ', n); *strict = 1; }
            else if (*s == ',') *s = ' ';           // 3.36 knows WITHOUT ROWID alone, and no list
        }
        s = end;
    }
    return s;
}

// A copy of the text without the word, or NULL if there is nothing to change.
static char *without_strict(const char *sql, int bytes) {
    if (!sql) return NULL;
    const size_t length = bytes < 0 ? strlen(sql) : strnlen(sql, (size_t)bytes);
    int found = 0;
    for (size_t i = 0; !found && i + 6 <= length; i++) found = (sql[i] | 32) == 's' && !strncasecmp(sql + i, "strict", 6);
    if (!found) return NULL;
    char *copy = malloc(length + 1);
    if (!copy) return NULL;
    memcpy(copy, sql, length); copy[length] = 0;
    int changed = 0;
    for (char *s = copy; *s;) {
        int strict = 0;
        char *next = statement(s, 0, &strict);
        if (strict) { statement(s, 1, &strict); changed = 1; }
        s = next;
    }
    if (changed) return copy;
    free(copy);
    return NULL;
}

int encoreSqlitePrepare(sqlite3 *, const char *, int, sqlite3_stmt **, const char **) EXPORT("sqlite3_prepare");
int encoreSqlitePrepare2(sqlite3 *, const char *, int, sqlite3_stmt **, const char **) EXPORT("sqlite3_prepare_v2");
int encoreSqlitePrepare3(sqlite3 *, const char *, int, unsigned, sqlite3_stmt **, const char **) EXPORT("sqlite3_prepare_v3");
int encoreSqliteExec(sqlite3 *, const char *, int (*)(void *, int, char **, char **), void *, char **) EXPORT("sqlite3_exec");

#define PREPARE(function, ...) \
    pthread_once(&g_once, load); \
    if (!function) return 1;                        /* SQLITE_ERROR */ \
    char *copy = g_sqlite.old ? without_strict(sql, bytes) : NULL; \
    if (!copy) return function(db, sql, bytes, ##__VA_ARGS__, out, tail); \
    const char *rest = NULL; \
    const int result = function(db, copy, -1, ##__VA_ARGS__, out, &rest); \
    if (tail) *tail = rest ? sql + (rest - copy) : NULL; \
    free(copy); \
    return result;

int encoreSqlitePrepare(sqlite3 *db, const char *sql, int bytes, sqlite3_stmt **out, const char **tail) { PREPARE(g_sqlite.v1) }
int encoreSqlitePrepare2(sqlite3 *db, const char *sql, int bytes, sqlite3_stmt **out, const char **tail) { PREPARE(g_sqlite.v2) }
int encoreSqlitePrepare3(sqlite3 *db, const char *sql, int bytes, unsigned flags, sqlite3_stmt **out, const char **tail) { PREPARE(g_sqlite.v3, flags) }

int encoreSqliteExec(sqlite3 *db, const char *sql, int (*row)(void *, int, char **, char **), void *context, char **error) {
    pthread_once(&g_once, load);
    if (!g_sqlite.exec) return 1;
    char *copy = g_sqlite.old ? without_strict(sql, -1) : NULL;
    const int result = g_sqlite.exec(db, copy ? copy : sql, row, context, error);
    free(copy);
    return result;
}
