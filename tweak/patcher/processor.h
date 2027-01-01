#pragma once
#include <cstddef>
#include "bytes.h"

// Instructions that came with later processors. Apps for iOS 26 are built for an A12 or A13, those for iOS 16 to 18 for an A10 or A11, and none of
// them asks first. A phone that does not know one ends the app there.
struct Processor {
    bool crc = true;        // CRC32B ... CRC32CX: A10
    bool atomics = true;    // CAS, CASP, SWP, LDADD ...: A11
    bool rcpc = true;       // LDAPR: A12
    bool rcpc2 = true;      // LDAPUR, STLUR: A13
    // Whether code may be in a segment of its own. On an A12 programs with such a segment ended at their first instruction (Muse, Coolapk and Netflix's
    // NFStoreCrypto: issues 228, 231 and 259), and nowhere else. It is the only one that lacks an instruction and has the processor's own check of
    // code pages (PMAP_CS, from the A12 on), which is taken for the reason; there was no A12 to try it on. The code goes into free space of __TEXT
    // there, or the instruction is left as it is.
    bool ownSegment = true;
    bool complete() const { return crc && atomics && rcpc && rcpc2; }
};
struct Fitted { size_t replaced = 0, left = 0; };       // `left`: too far from the new code, or no room for it

// Has a program do without what `has` says is missing. LDAPR becomes LDAR in its place, which orders memory more strictly. All others become a
// branch to a few instructions of our own that do the same and return: in a segment before __LINKEDIT, which nothing refers to by address, or between the load commands and the first section.
Fitted encore_fit_processor(Bytes &d, const Processor &has);
