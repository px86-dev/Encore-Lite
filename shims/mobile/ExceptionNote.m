// The reason of an Objective-C exception, for the crash report (../common/CrashNote.h). iOS 15 and 16 leave it out, and the reports of LINE (issue 164) and
// Deezer (issue 320) end in Apple's code without a word about what was wrong. Exceptions that the app catches are noted as well: the last three count.
#import <Foundation/Foundation.h>
#import <objc/objc-exception.h>
#include "../common/CrashNote.h"

static objc_exception_preprocessor before;

static id encore_note_exception(id exception) {
    static _Thread_local int noting;                            // making the note can throw as well
    if (!noting && [exception isKindOfClass:NSException.class]) {
        noting = 1;
        @try { encore_crash_note("exception %s: %.300s", [[exception name] UTF8String] ?: "?", [[exception reason] UTF8String] ?: "no reason"); } @catch (id other) {}
        noting = 0;
    }
    return before ? before(exception) : exception;
}

__attribute__((constructor)) static void install(void) { before = objc_setExceptionPreprocessor(encore_note_exception); }
