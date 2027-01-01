// STRICT tables on SQLite 3.36 (shims/older15/runtime/StrictTables.c). On a Mac:
//   clang -Wall -DENCORE_SQLITE='"/path/libsqlite336.dylib"' tests/mobile/StrictTables.c -o /tmp/strict && /tmp/strict
// Without ENCORE_SQLITE it uses the Mac's newer SQLite, told to behave as an old one: the texts are checked, the errors of 3.36 are not.
#include "../../shims/older15/runtime/StrictTables.c"
#include <stdio.h>

static int failures;
static void check(int good, const char *what) { printf("%s %s\n", good ? "ok  " : "FAIL", what); failures += !good; }

static void text(const char *sql, const char *expected) {
    char *copy = without_strict(sql, -1);
    const char *result = copy ? copy : sql;
    check(!strcmp(result, expected), sql);
    if (strcmp(result, expected)) printf("     got: %s\n", result);
    free(copy);
}

static int first(void *context, int count, char **values, char **names) {
    snprintf(context, 64, "%s", count && values[0] ? values[0] : "null");
    return 0;
}

int main(void) {
    text("CREATE TABLE a (x TEXT) STRICT", "CREATE TABLE a (x TEXT)       ");
    text("create temp table if not exists a(x INT, y ANY, PRIMARY KEY(x)) strict;", "create temp table if not exists a(x INT, y    , PRIMARY KEY(x))       ;");
    text("CREATE TABLE a (x INT PRIMARY KEY) WITHOUT ROWID, STRICT", "CREATE TABLE a (x INT PRIMARY KEY) WITHOUT ROWID        ");
    text("CREATE TABLE a (x INT PRIMARY KEY) STRICT, WITHOUT ROWID", "CREATE TABLE a (x INT PRIMARY KEY)         WITHOUT ROWID");
    text("CREATE TABLE a (x TEXT CHECK (x <> ')')) /* STRICT */ STRICT -- STRICT", "CREATE TABLE a (x TEXT CHECK (x <> ')')) /* STRICT */        -- STRICT");
    text("PRAGMA a; CREATE TABLE a (x) STRICT; CREATE TABLE b (y ANY)", "PRAGMA a; CREATE TABLE a (x)       ; CREATE TABLE b (y ANY)");
    // Nothing to change: a name, a value, another statement, a table of that name, a query.
    text("CREATE TABLE strict (strict TEXT, \"STRICT\" TEXT)", "CREATE TABLE strict (strict TEXT, \"STRICT\" TEXT)");
    text("INSERT INTO a VALUES (') STRICT')", "INSERT INTO a VALUES (') STRICT')");
    text("CREATE INDEX i ON a (x) STRICT", "CREATE INDEX i ON a (x) STRICT");
    text("CREATE TABLE a AS SELECT (1) STRICT", "CREATE TABLE a AS SELECT (1) STRICT");
    text("CREATE TABLE a (x TEXT", "CREATE TABLE a (x TEXT");
    text("CREATE TABLE a (x 'STRICT", "CREATE TABLE a (x 'STRICT");

    pthread_once(&g_once, load);
    void *library = dlopen(ENCORE_SQLITE, RTLD_LAZY);
    int (*open)(const char *, sqlite3 **) = (int (*)(const char *, sqlite3 **))dlsym(library, "sqlite3_open");
    int (*step)(sqlite3_stmt *) = (int (*)(sqlite3_stmt *))dlsym(library, "sqlite3_step");
    int (*finalize)(sqlite3_stmt *) = (int (*)(sqlite3_stmt *))dlsym(library, "sqlite3_finalize");
    const char *(*version)(void) = (const char *(*)(void))dlsym(library, "sqlite3_libversion");
    printf("SQLite %s, %s\n", version(), g_sqlite.old ? "older than STRICT" : "knows STRICT");
    sqlite3 *db = NULL; sqlite3_stmt *made = NULL; const char *tail = NULL; char value[64] = "";
    check(!open(":memory:", &db), "open");
    const char *one = "CREATE TABLE one (x TEXT) STRICT";
    if (g_sqlite.old) check(g_sqlite.exec(db, one, NULL, NULL, NULL) == 1, "the system's own function refuses the word");
    g_sqlite.old = 1;
    const char *two = "CREATE TABLE one (x TEXT) STRICT; SELECT 2";
    check(!encoreSqlitePrepare2(db, two, -1, &made, &tail) && step(made) == 101 && !finalize(made), "prepare_v2 makes the table");
    check(tail == strchr(two, ';') + 1, "the tail points into the caller's text");
    // A length that ends before the word, with more behind it
    check(!encoreSqlitePrepare3(db, "CREATE TABLE cut (x TEXT)garbage strict", 25, 0, &made, &tail) && step(made) == 101 && !finalize(made), "prepare_v3 stops at the length");
    check(!encoreSqliteExec(db, "CREATE TABLE three (x ANY) STRICT; INSERT INTO three VALUES ('007')", NULL, NULL, NULL), "exec, two statements");
    check(!encoreSqliteExec(db, "SELECT x FROM three", first, value, NULL) && !strcmp(value, "007"), "ANY keeps the text 007");
    char *error = NULL;
    check(encoreSqliteExec(db, "CREATE TABLE four (x TEXT) STRICT STRICT oops", NULL, NULL, &error) == 1 && error, "other mistakes are still mistakes");
    check(encoreSqlitePrepare2(db, NULL, -1, &made, &tail) != 0 || !made, "no text");
    printf("%d failed\n", failures);
    return failures != 0;
}
