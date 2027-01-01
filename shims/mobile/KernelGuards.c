#include "KernelGuards.h"

__attribute__((constructor)) static void start(void) { encore_allow_kernel_mistakes(); }
