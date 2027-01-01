// decrypt.day is one global switch. The file is present while it is on. On: every App Store download is replaced by the
// pre-decrypted decrypt.day copy. Off: apps download from the App Store at the reported (spoofed) version and are
// decrypted on the device by encore-patch (hermes). The control app writes it; EncoreStore (the buttons), EncoreInstaller
// (the reported version) and Install.m read it. It lives in /private/var/tmp so every process can read it. Before 0.5.8
// this was a three-way choice (off / newest only / all); on-device v5 decrypt made the per-app distinction unnecessary.
// Nothing writes it while decrypt.day is off for everyone. When that ends it belongs in ELShared (Places.h), for RootHide.
#pragma once
#include <stdlib.h>
#include <unistd.h>

#define EL_DECRYPT_DAY_FILE "/private/var/tmp/encore-decryptday.on"

// Off for everyone for now: the site refuses many downloads (its quota, sign-in), and apps for iOS 26 and 27 are decrypted on the
// device since 0.6.0. The setting is hidden, and the file of someone who had turned it on counts for nothing. 1 brings it all back.
#ifndef EL_DECRYPT_DAY_AVAILABLE
#define EL_DECRYPT_DAY_AVAILABLE 0
#endif

// Whether decrypt.day downloads are turned on, for every app.
static inline int ELDecryptDayOn(void) { return EL_DECRYPT_DAY_AVAILABLE && access(EL_DECRYPT_DAY_FILE, F_OK) == 0; }

// Whether an app needs iOS 26 or later: its App Store build is FairPlay-encrypted in a way iOS 16 cannot open directly, so
// it is decrypted on the device (or taken already decrypted from decrypt.day).
static inline int ELNeedsDecryptDay(const char *minimum) { return minimum && atoi(minimum) >= 26; }
