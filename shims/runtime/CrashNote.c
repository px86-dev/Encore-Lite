#include "../common/CrashNote.h"
#include <dispatch/dispatch.h>
#include <os/lock.h>
#include <stdarg.h>
#include <stdio.h>
#include <string.h>

enum { kNotes = 3, kMost = 40 };        // threads that wait at a time, and notes for as long as the app runs

static void encore_wait_as_note(void *end) { dispatch_semaphore_wait((dispatch_semaphore_t)end, DISPATCH_TIME_FOREVER); }

void encore_crash_note(const char *format, ...) {
    static os_unfair_lock lock = OS_UNFAIR_LOCK_INIT;
    static dispatch_semaphore_t shown[kNotes];
    static char last[400];
    static int count;
    char line[400] = "encore: ";
    va_list arguments; va_start(arguments, format); vsnprintf(line + 8, sizeof line - 8, format, arguments); va_end(arguments);
    os_unfair_lock_lock(&lock);
    if (count < kMost && strcmp(last, line)) {
        memcpy(last, line, sizeof last);
        dispatch_semaphore_t end = dispatch_semaphore_create(0), oldest = shown[count % kNotes];
        shown[count++ % kNotes] = end;
        dispatch_queue_t queue = dispatch_queue_create(line, DISPATCH_QUEUE_SERIAL);        // both stay: a few bytes for each note
        dispatch_async_f(queue, end, encore_wait_as_note);
        if (oldest) dispatch_semaphore_signal(oldest);
    }
    os_unfair_lock_unlock(&lock);
}
