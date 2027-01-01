#define ENCORE_TEST_OCTETS
#include "../../tweak/ios17/compat/SQLiteOctets17.c"
#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static int number(sqlite3 *db, const char *sql) {
    sqlite3_stmt *s = NULL;
    if (sqlite3_prepare_v2(db, sql, -1, &s, NULL) != SQLITE_OK) {
        fprintf(stderr, "Unexpected SQLite error: %s\n", sqlite3_errmsg(db));
        abort();
    }
    assert(sqlite3_step(s) == SQLITE_ROW);
    int n = sqlite3_column_int(s, 0);
    sqlite3_finalize(s);
    return n;
}

static void custom(sqlite3_context *ctx, int count, sqlite3_value **args) {
    (void)count;
    (void)args;
    sqlite3_result_int(ctx, 91);
}

static void checkCommonQueries(sqlite3 *db, int utf16) {
    assert(sqlite3_exec(db, "CREATE TABLE Article(content TEXT); BEGIN; INSERT INTO Article VALUES('文🙂'); COMMIT;", NULL, NULL, NULL) == SQLITE_OK);
    assert(number(db, "SELECT octet_length(content) AS contentByteCount FROM Article") == (utf16 ? 6 : 7));
    assert(number(db, "SELECT octet_length('a'||char(0)||'b')") == (utf16 ? 6 : 3));
    assert(number(db, "SELECT octet_length(x'ff00ef')") == 3);
    assert(number(db, "SELECT octet_length(NULL) IS NULL") == 1);
    assert(number(db, "SELECT octet_length('')") == 0);
    assert(number(db, "SELECT octet_length(zeroblob(17))") == 17);
    if (!utf16) assert(number(db, "SELECT octet_length(-123)") == 4);
}

int main(void) {
    sqlite3 *db = NULL;
    assert(sqlite3_open(":memory:", &db) == SQLITE_OK);
    sqlite3_stmt *s = NULL;
    int before = sqlite3_prepare_v2(db, "SELECT octet_length('文')", -1, &s, NULL);
    printf("SQLite %s initial octet_length prepare: %d\n", sqlite3_libversion(), before);
    if (sqlite3_libversion_number() < 3043000 && before == SQLITE_ERROR)
        assert(strstr(sqlite3_errmsg(db), "no such function: octet_length"));
    sqlite3_finalize(s);
    assert(octetsMissing(db) == (before == SQLITE_ERROR));
    assert(sqlite3_create_function(db, "octet_length", 1, SQLITE_UTF8, NULL, custom, NULL, NULL) == SQLITE_OK);
    assert(!octetsMissing(db));
    assert(number(db, "SELECT octet_length('x')") == 91);
    sqlite3_close(db);

    // sqlite3_open wrapper
    assert(encoreOpen(":memory:", &db) == SQLITE_OK);
    assert(number(db, "SELECT octet_length('文')") == 3);
    if (!enableOctets) addOctets(db);
    checkCommonQueries(db, 0);
    sqlite3_close(db);
    db = NULL;
    assert(encoreOpen("/encore-no-such-dir/octets.sqlite", &db) != SQLITE_OK);
    sqlite3_close(db);
    db = NULL;

    // sqlite3_open16 wrapper (native-endian UTF-16 database encoding)
    static const uint16_t mem16[] = {':', 'm', 'e', 'm', 'o', 'r', 'y', ':', 0};
    static const uint16_t bad16[] = {'/', 'e', 'n', 'c', 'o', 'r', 'e', '-', 'n', 'o', '-', 'd', 'i', 'r', '/', 'x', 0};
    assert(encoreOpen16(mem16, &db) == SQLITE_OK);
    assert(number(db, "SELECT octet_length('文')") == 2);
    if (!enableOctets) addOctets(db);
    checkCommonQueries(db, 1);
    sqlite3_close(db);
    db = NULL;
    assert(encoreOpen16(bad16, &db) != SQLITE_OK);
    sqlite3_close(db);
    db = NULL;

    // sqlite3_open_v2 wrapper
    int flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE;
    assert(encoreOpenV2(":memory:", &db, flags, NULL) == SQLITE_OK);
    assert(number(db, "SELECT octet_length('文')") == 3);
    sqlite3_close(db);
    db = NULL;
    assert(encoreOpenV2(":memory:", &db, flags, "encore-no-such-vfs") != SQLITE_OK);
    sqlite3_close(db);
    db = NULL;
    for (int utf16 = 0; utf16 <= 1; ++utf16) {
        assert(encoreOpenV2(":memory:", &db, flags, NULL) == SQLITE_OK);
        if (!enableOctets) addOctets(db); // exercise the fallback on modern CI too
        if (utf16) assert(sqlite3_exec(db, "PRAGMA encoding='UTF-16le'", NULL, NULL, NULL) == SQLITE_OK);
        checkCommonQueries(db, utf16);
        sqlite3_close(db);
        db = NULL;
    }
    puts("SQLite byte length compatibility passed");
}
