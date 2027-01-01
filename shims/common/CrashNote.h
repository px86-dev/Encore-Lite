// The last things that went wrong, for the crash report. A report has no log, and "type name failed" or what the shader compiler said is often the whole
// answer (Leica LUX on an iPhone 14 Pro, issue 237). iOS leaves out what a library puts into its __crash_info, but a report names the queue of every
// thread: each note is the name of a queue with a thread that waits. In a report it reads "queue":"encore: shader ...".
#pragma once
#ifdef __cplusplus
extern "C"
#endif
__attribute__((visibility("hidden"), format(printf, 1, 2))) void encore_crash_note(const char *format, ...);
