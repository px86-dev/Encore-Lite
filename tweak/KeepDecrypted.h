// One global switch: whether the decrypted App Store files are kept as an IPA while an app is patched. It is off by default:
// while this file is there, encore-patch keeps them. The control app writes it; encore-patch checks it before keeping
// anything in Documents/Encore-Lite/Decrypted. It lives in /private/var/tmp so every process can read it.
#pragma once
#include <stdlib.h>
#include <unistd.h>

#define EL_KEEP_DECRYPTED_ON_FILE "/private/var/tmp/encore-keep-decrypted.on"

static inline int ELKeepDecryptedOn(void) { return access(EL_KEEP_DECRYPTED_ON_FILE, F_OK) == 0; }
