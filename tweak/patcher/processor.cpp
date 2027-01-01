// See processor.h. tweak/tests/processor.py runs every instruction next to what takes its place.
#include "processor.h"
#include <algorithm>
#include <cstdint>
#include <cstring>
#include <functional>
#include <string>
#include <vector>

namespace {

template <class T> T get(const Bytes &d, uint64_t at) { T v{}; if (at <= d.size() && d.size() - at >= sizeof v) memcpy(&v, d.data() + at, sizeof v); return v; }
template <class T> void put(Bytes &d, uint64_t at, T v) { if (at <= d.size() && d.size() - at >= sizeof v) memcpy(d.data() + at, &v, sizeof v); }

enum Kind { None, Crc, Swap, Compare, ComparePair, Acquire, Unscaled };
Kind kindOf(uint32_t w) {
    if ((w & 0x7FE0E000) == 0x1AC04000 && ((w >> 31) == ((w >> 10 & 3) == 3))) return Crc;
    if ((w & 0x3FFFFC00) == 0x38BFC000) return Acquire;                             // LDAPR
    if ((w & 0x3F200C00) == 0x38200000) return (w & 0x8000) && (w & 0x7000) ? None : Swap;                  // SWP, or LD<op>
    if ((w & 0x3FA07C00) == 0x08A07C00) return Compare;
    if ((w & 0xBFA07C00) == 0x08207C00 && !(w & 1) && !(w >> 16 & 1)) return ComparePair;
    if ((w & 0x3F200C00) == 0x19000000 && !((w >> 30) == 3 && (w >> 22 & 2)) && !((w >> 30) == 2 && (w >> 22 & 3) == 3)) return Unscaled;
    return None;
}
bool missing(Kind k, const Processor &has) {
    switch (k) {
    case Crc: return !has.crc;
    case Swap: case Compare: case ComparePair: return !has.atomics;
    case Acquire: return !has.rcpc;
    case Unscaled: return !has.rcpc2;
    case None: break;
    }
    return false;
}

// Tables lie between functions, mostly in what was written by hand. A word is taken for an instruction when a function gets there from its start,
// or, where it goes by an address (a table of cases, an exception), when all around it could be instructions too.
struct Flow {
    const uint32_t *words; size_t count; std::vector<bool> reached; bool walked = false;
    static bool plausible(uint32_t w) { const uint32_t op = w >> 25 & 15; return w != 0 && w != 0xffffffff && op > 3; }
    void walk() {
        walked = true; reached.assign(count, false);
        std::vector<size_t> open{0};
        while (!open.empty()) {
            size_t i = open.back(); open.pop_back();
            for (; i < count && !reached[i]; i++) {
                const uint32_t w = words[i]; reached[i] = true;
                auto to = [&](int64_t words) { const int64_t t = (int64_t)i + words; if (t >= 0 && t < (int64_t)count && !reached[(size_t)t]) open.push_back((size_t)t); };
                if ((w & 0xFC000000) == 0x14000000) { to((int32_t)(w << 6) >> 6); break; }                              // B
                if ((w & 0xFF000010) == 0x54000000 || (w & 0x7E000000) == 0x34000000) to((int32_t)(w << 8) >> 13);      // B.cond, CBZ
                else if ((w & 0x7E000000) == 0x36000000) to((int32_t)(w << 13) >> 18);                                   // TBZ
                else if ((w & 0xFE000000) == 0xD6000000 && (w >> 21 & 15) != 1) break;                                   // RET, BR; not BLR
                else if ((w & 0xFFE0001F) == 0xD4200000 || !(w >> 16)) break;                                            // BRK, UDF
            }
        }
    }
    bool isCode(size_t at) {
        if (!walked) walk();
        if (reached[at]) return true;
        for (size_t i = at > 8 ? at - 8 : 0; i < count && i <= at + 8; i++) if (!plausible(words[i])) return false;
        return true;
    }
};

// Words that never run: what a compiler puts after a call that does not come back, unless something else in the function goes there.
void unusedWords(const uint32_t *words, size_t count, const std::function<void(size_t)> &body) {
    std::vector<size_t> found;
    for (size_t i = 1; i < count; i++) if ((words[i] & 0xFFE0001F) == 0xD4200000 && (words[i - 1] & 0xFC000000) == 0x94000000) found.push_back(i);
    if (found.empty()) return;
    std::vector<bool> named(count, false);
    for (size_t i = 0; i < count; i++) {
        const uint32_t w = words[i]; int64_t to = -1;
        if ((w & 0xFC000000) == 0x14000000) to = (int64_t)i + ((int32_t)(w << 6) >> 6);
        else if ((w & 0xFF000010) == 0x54000000 || (w & 0x7E000000) == 0x34000000) to = (int64_t)i + ((int32_t)(w << 8) >> 13);
        else if ((w & 0x7E000000) == 0x36000000) to = (int64_t)i + ((int32_t)(w << 13) >> 18);
        else if ((w & 0x9F000000) == 0x10000000) to = (int64_t)i + ((int32_t)(w << 8) >> 13);                            // ADR
        if (to >= 0 && to < (int64_t)count) named[(size_t)to] = true;
    }
    for (size_t i : found) if (!named[i]) body(i);
}

struct Code {
    std::vector<uint32_t> words;
    void add(uint32_t w) { words.push_back(w); }
    // Below the 128 bytes that a function may use under its stack pointer without saying so.
    static constexpr uint32_t kRoom = 192;
};
constexpr uint32_t kStack = 31;

// `count` registers that the instruction does not name.
std::vector<uint32_t> spare(size_t count, std::initializer_list<uint32_t> named) {
    std::vector<uint32_t> out;
    for (uint32_t r = 17; out.size() < count; r--) if (std::find(named.begin(), named.end(), r) == named.end()) out.push_back(r);
    return out;
}
void save(Code &c, const std::vector<uint32_t> &r) {        // stp r0, r1, [sp, #-192]!; the others above
    for (size_t i = 0; i < r.size(); i += 2) {
        const uint32_t second = i + 1 < r.size() ? r[i + 1] : 31;
        c.add((i ? 0xA9000000 : 0xA9800000) | ((i ? (uint32_t)(i) : (uint32_t)(-(int)Code::kRoom / 8)) & 0x7F) << 15 | second << 10 | kStack << 5 | r[i]);
    }
}
void restore(Code &c, const std::vector<uint32_t> &r) {
    for (size_t i = r.size() + (r.size() & 1); i > 0;) {
        i -= 2; const uint32_t second = i + 1 < r.size() ? r[i + 1] : 31;
        c.add((i ? 0xA9400000 : 0xA8C00000) | (i ? (uint32_t)i : Code::kRoom / 8) << 15 | second << 10 | kStack << 5 | r[i]);
    }
}
// Where the instruction's address is now: the stack pointer has moved.
uint32_t base(Code &c, uint32_t rn, uint32_t scratch) {
    if (rn != kStack) return rn;
    c.add(0x91000000 | Code::kRoom << 10 | kStack << 5 | scratch); return scratch;                                       // add scratch, sp, #192
}
void branchIfNot(Code &c, uint32_t reg, size_t to) { c.add(0x35000000 | ((uint32_t)((int64_t)to - (int64_t)c.words.size()) & 0x7FFFF) << 5 | reg); }     // cbnz wR
void move(Code &c, bool wide, uint32_t to, uint32_t from) { if (to != 31) c.add((wide ? 0xAA0003E0 : 0x2A0003E0) | from << 16 | to); }

void swap(Code &c, uint32_t w) {
    const uint32_t size = w >> 30, rs = w >> 16 & 31, rn = w >> 5 & 31, rt = w & 31, op = w >> 12 & 7; const bool wide = size == 3, exchange = w & 0x8000;
    const bool compares = !exchange && op >= 4;
    auto r = spare(compares ? 6 : 4, {rs, rn, rt}); const uint32_t old = r[0], made = r[1], state = r[2];
    save(c, r); const uint32_t at = base(c, rn, r[3]), sf = wide ? 1u << 31 : 0;
    uint32_t value = rs;
    if (compares) {
        c.add(0xD53B4200 | r[4]);                                                                                       // mrs flags
        if (size < 2) { value = r[5]; c.add((op < 6 ? 0x13000000 : 0x53000000) | (size ? 15 : 7) << 10 | rs << 5 | value); }                 // sxtb or uxtb
    }
    const size_t again = c.words.size();
    c.add(0x085FFC00 | size << 30 | at << 5 | old);                                                                     // ldaxr
    uint32_t result = made;
    if (exchange) result = rs;
    else if (op < 4) {
        static const uint32_t ops[] = {0x0B000000, 0x0A200000, 0x4A000000, 0x2A000000};                                 // add, bic, eor, orr
        c.add(ops[op] | sf | rs << 16 | old << 5 | made);
    } else {
        // smax gt, smin lt, umax hi, umin lo: keep the old one if it is that against the other
        static const uint32_t conditions[] = {12, 11, 8, 3};
        uint32_t compared = old;
        if (size < 2 && op < 6) { c.add(0x13000000 | (size ? 15 : 7) << 10 | old << 5 | made); compared = made; }                         // sxtb made, old
        c.add(0x6B00001F | sf | value << 16 | compared << 5);                                                           // cmp
        c.add(0x1A800000 | sf | value << 16 | conditions[op - 4] << 12 | compared << 5 | made);                         // csel
    }
    c.add(0x0800FC00 | size << 30 | state << 16 | at << 5 | result);                                                    // stlxr
    branchIfNot(c, state, again);
    if (compares) c.add(0xD51B4200 | r[4]);
    move(c, wide, rt, old);
    restore(c, r);
}

void compare(Code &c, uint32_t w) {
    const uint32_t size = w >> 30, rs = w >> 16 & 31, rn = w >> 5 & 31, rt = w & 31; const bool wide = size == 3;
    auto r = spare(4, {rs, rn, rt}); const uint32_t old = r[0], differ = r[1], state = r[2];
    save(c, r); const uint32_t at = base(c, rn, r[3]);
    const size_t again = c.words.size();
    c.add(0x085FFC00 | size << 30 | at << 5 | old);                                                                     // ldaxr
    c.add((wide ? 0xCA000000 : 0x4A000000) | rs << 16 | old << 5 | differ);                                             // eor
    if (size < 2) c.add(0x53000000 | (size ? 15 : 7) << 10 | differ << 5 | differ);                                     // uxtb: only so much of rs counts
    c.add((wide ? 0xB5000000 : 0x35000000) | 4 << 5 | differ);                                                          // cbnz -> clrex
    c.add(0x0800FC00 | size << 30 | state << 16 | at << 5 | rt);                                                        // stlxr
    branchIfNot(c, state, again);
    c.add(0x14000002);
    c.add(0xD5033F5F);                                                                                                  // clrex
    move(c, wide, rs, old);
    restore(c, r);
}

void comparePair(Code &c, uint32_t w) {
    const uint32_t rs = w >> 16 & 31, rn = w >> 5 & 31, rt = w & 31; const bool wide = w >> 30 & 1; const uint32_t sf = wide ? 1u << 31 : 0, size = wide ? 1u << 30 : 0;
    auto r = spare(6, {rs, rs + 1, rn, rt, rt + 1}); const uint32_t low = r[0], high = r[1], first = r[2], second = r[3], state = r[4];
    save(c, r); const uint32_t at = base(c, rn, r[5]);
    const size_t again = c.words.size();
    c.add(0x887F8000 | size | high << 10 | at << 5 | low);                                                              // ldaxp
    c.add(0x4A000000 | sf | rs << 16 | low << 5 | first);
    c.add(0x4A000000 | sf | (rs + 1) << 16 | high << 5 | second);
    c.add(0x2A000000 | sf | second << 16 | first << 5 | first);                                                         // orr
    c.add(0x35000000 | sf | 4 << 5 | first);                                                                            // cbnz -> what was there goes back
    c.add(0x88208000 | size | state << 16 | (rt + 1) << 10 | at << 5 | rt);                                             // stlxp
    branchIfNot(c, state, again);
    c.add(0x14000003);
    c.add(0x88208000 | size | state << 16 | high << 10 | at << 5 | low);                                                // so that both were read at once
    branchIfNot(c, state, again);
    move(c, wide, rs, low); move(c, wide, rs + 1, high);
    restore(c, r);
}

void unscaled(Code &c, uint32_t w) {
    const uint32_t size = w >> 30, op = w >> 22 & 3, offset = w >> 12 & 0x1FF, rn = w >> 5 & 31, rt = w & 31;
    int32_t distance = (int32_t)(offset << 23) >> 23;
    auto r = spare(2, {rn, rt}); save(c, r);
    if (rn == kStack) distance += Code::kRoom;
    c.add((distance < 0 ? 0xD1000000 : 0x91000000) | (uint32_t)std::abs(distance) << 10 | rn << 5 | r[0]);              // add or sub
    if (!op) c.add(0x089FFC00 | size << 30 | r[0] << 5 | rt);                                                           // stlr
    else {
        c.add(0x08DFFC00 | size << 30 | r[0] << 5 | rt);                                                                // ldar
        if (op > 1 && rt != 31) c.add((op == 2 ? 0x93400000 : 0x13000000) | ((8u << size) - 1) << 10 | rt << 5 | rt);   // sxtb and so on
    }
    restore(c, r);
}

uint64_t inverse(uint64_t polynomial) {                     // of the polynomial, its bits from the highest power down, modulo x^64
    uint64_t left = 1, out = 0;
    for (int i = 0; i < 64; i++) if (left >> i & 1) { out |= 1ULL << i; left ^= polynomial << i; }
    return out;
}
void constant(Code &c, uint32_t to, uint64_t value) {
    c.add(0xD2800000 | (uint32_t)(value & 0xffff) << 5 | to);
    for (uint32_t i = 1; i < 4; i++) if (const uint32_t part = value >> 16 * i & 0xffff) c.add(0xF2800000 | i << 21 | part << 5 | to);
}
// The remainder by two multiplications without carries, which every phone with 64 bits has.
void crc(Code &c, uint32_t w) {
    const uint32_t rm = w >> 16 & 31, bits = 8u << (w >> 10 & 3), rn = w >> 5 & 31, rd = w & 31;
    const uint64_t polynomial = (w >> 12 & 1 ? 0x82F63B78ULL : 0xEDB88320ULL) << 1 | 1;
    auto r = spare(4, {rm, rn, rd}); const uint32_t value = r[0], work = r[1], rest = r[2];
    save(c, r);
    c.add(0xAD000000 | 2 << 15 | 1 << 10 | kStack << 5 | 0);                                                            // stp q0, q1, [sp, #32]
    move(c, false, rest, rn);
    c.add(0xCA000000 | rm << 16 | rest << 5 | value);                                                                   // eor value, rest, rm
    if (bits < 64) c.add(0xD3400000 | bits << 16 | (bits - 1) << 10 | value << 5 | value);                              // lsl value, value, #(64 - bits)
    c.add(0x9E670000 | value << 5 | 0);                                                                                 // fmov d0, value
    constant(c, work, inverse(polynomial)); c.add(0x9E670000 | work << 5 | 1);
    c.add(0x0EE1E000);                                                                                                  // pmull v0.1q, v0.1d, v1.1d
    constant(c, work, polynomial); c.add(0x9E670000 | work << 5 | 1);
    c.add(0x0EE1E000);
    c.add(0x9EAE0000 | 0 << 5 | value);                                                                                 // fmov value, v0.d[1]
    if (bits < 32) c.add(0x4A400000 | rest << 16 | bits << 10 | value << 5 | value);                                    // eor value, value, rest, lsr #bits
    c.add(0xAD400000 | 2 << 15 | 1 << 10 | kStack << 5 | 0);
    move(c, false, rd, value);
    restore(c, r);
}

Code replacement(uint32_t w) {
    Code c;
    switch (kindOf(w)) {
    case Crc: crc(c, w); break;
    case Swap: swap(c, w); break;
    case Compare: compare(c, w); break;
    case ComparePair: comparePair(c, w); break;
    case Unscaled: unscaled(c, w); break;
    case Acquire: case None: break;
    }
    return c;
}

// Chained fixups count the segments. The list of them needs a word more, which is there between it and what follows, or in front of it.
// `change` false: only whether that can be done.
bool countSegment(Bytes &d, uint64_t fixups, uint64_t bytes, bool change) {
    if (!fixups || bytes < 32) return true;
    const uint32_t starts = get<uint32_t>(d, fixups + 4); uint64_t image = fixups + starts;
    const uint32_t count = get<uint32_t>(d, image);
    if (starts < 28 || starts >= bytes || !count || count > 256) return false;
    uint32_t next = get<uint32_t>(d, fixups + 8) > starts ? get<uint32_t>(d, fixups + 8) - starts : 0;      // what follows the list: the imports, or
    for (uint32_t i = 0; i < count; i++) if (const uint32_t o = get<uint32_t>(d, image + 4 + 4ULL * i)) next = std::min(next, o);      // a segment's part
    if (4 + 4ULL * (count + 1) <= next) {
        if (change) { put<uint32_t>(d, image, count + 1); put<uint32_t>(d, image + 4 + 4ULL * count, 0); }
        return true;
    }
    if (starts < 32 || get<uint32_t>(d, image - 4)) return false;
    if (change) {
        put<uint32_t>(d, fixups + 4, starts - 4); put<uint32_t>(d, image - 4, count + 1);
        for (uint32_t i = 0; i < count; i++) { const uint32_t o = get<uint32_t>(d, image + 4 + 4ULL * i); put<uint32_t>(d, image + 4ULL * i, o ? o + 4 : 0); }
        put<uint32_t>(d, image + 4ULL * count, 0);
    }
    return true;
}

struct Segment { uint64_t at, address, size, offset, bytes; uint32_t protection; std::string name; };

}

Fitted encore_fit_processor(Bytes &d, const Processor &has) {
    Fitted out;
    if (has.complete() || d.size() < 32 || get<uint32_t>(d, 0) != 0xFEEDFACF) return out;
    auto each = [&](const std::function<void(uint32_t, uint32_t, uint64_t)> &body) {
        uint64_t at = 32;
        for (uint32_t i = 0, n = get<uint32_t>(d, 16); i < n; i++) {
            const uint32_t cmd = get<uint32_t>(d, at), size = get<uint32_t>(d, at + 4);
            if (size < 8 || at + size > d.size()) return;
            body(cmd, size, at); at += size;
        }
    };
    struct Site { uint64_t address, offset; uint32_t word; };
    struct Text { uint64_t address, offset, size; };
    std::vector<Segment> segments; std::vector<Text> texts; std::vector<uint64_t> starts; uint64_t firstData = d.size(), functions = 0, functionBytes = 0, fixups = 0, fixupBytes = 0; bool encrypted = false;
    each([&](uint32_t cmd, uint32_t size, uint64_t at) {
        if (cmd == 0x2c) encrypted |= get<uint32_t>(d, at + 16) != 0;
        if (cmd == 0x26) functions = get<uint32_t>(d, at + 8), functionBytes = get<uint32_t>(d, at + 12);
        if (cmd == 0x80000034) fixups = get<uint32_t>(d, at + 8), fixupBytes = get<uint32_t>(d, at + 12);
        if (cmd != 0x19) return;
        const char *name = (const char *)d.data() + at + 8;
        segments.push_back({at, get<uint64_t>(d, at + 24), get<uint64_t>(d, at + 32), get<uint64_t>(d, at + 40), get<uint64_t>(d, at + 48), get<uint32_t>(d, at + 60), std::string(name, strnlen(name, 16))});
        if (segments.back().offset) firstData = std::min(firstData, segments.back().offset);
        for (uint32_t i = 0, n = get<uint32_t>(d, at + 64); i < n && 72 + 80ULL * (i + 1) <= size; i++) {
            const uint64_t section = at + 72 + 80ULL * i, bytes = get<uint64_t>(d, section + 40), offset = get<uint32_t>(d, section + 48);
            if (offset) firstData = std::min(firstData, offset);
            if (!(get<uint32_t>(d, section + 64) & 0x80000400) || !offset || offset & 3 || offset > d.size() || bytes > d.size() - offset) continue;          // instructions only
            texts.push_back({get<uint64_t>(d, section + 32), offset, bytes});
        }
    });
    if (encrypted || segments.empty()) return out;
    uint64_t first = 0; for (auto &s : segments) if (s.name == "__TEXT") first = s.address;
    if (functions && functions <= d.size() && functionBytes <= d.size() - functions) {
        uint64_t address = first, value = 0; int shift = 0;
        for (uint64_t i = functions; i < functions + functionBytes; i++) {
            value |= (uint64_t)(d[i] & 0x7f) << shift; shift += 7;
            if (d[i] & 0x80) { if (shift > 63) break; continue; }
            if (!value) break;
            starts.push_back(address += value); value = 0; shift = 0;
        }
    }
    std::vector<Site> sites;
    for (auto &t : texts) {
        const uint32_t *words = (const uint32_t *)(d.data() + t.offset); const size_t count = t.size / 4;
        Flow flow{}; uint64_t from = 0, to = 0;             // the function that `flow` is about
        for (size_t i = 0; i < count; i++) {
            const Kind kind = kindOf(words[i]);
            if (!missing(kind, has)) continue;
            const uint64_t address = t.address + 4 * i;
            if (address < from || address >= to) {
                auto next = std::upper_bound(starts.begin(), starts.end(), address);
                from = next == starts.begin() ? t.address : std::max(t.address, *(next - 1)); to = next == starts.end() ? t.address + 4 * count : std::min(t.address + 4 * count, *next);
                if (from & 3 || to <= from) { from = address; to = address + 4; }
                flow = {words + (from - t.address) / 4, (size_t)(to - from) / 4, {}, false};
            }
            if (flow.isCode((address - from) / 4)) sites.push_back({address, t.offset + 4 * i, words[i]});
        }
    }
    // The same registers and size.
    sites.erase(std::remove_if(sites.begin(), sites.end(), [&](const Site &s) {
        if (kindOf(s.word) != Acquire) return false;
        put<uint32_t>(d, s.offset, (s.word & 0xC00003FF) | 0x08DFFC00); out.replaced++; return true;
    }), sites.end());
    if (sites.empty()) return out;

    std::sort(segments.begin(), segments.end(), [](const Segment &a, const Segment &b) { return a.address < b.address; });
    const Segment link = segments.back(); const uint64_t commands = get<uint32_t>(d, 20);
    if (!has.ownSegment) {
        // The end of what is free behind the load commands. Some of it stays for commands that come later.
        const uint64_t from = 32 + commands + 1024; uint64_t end = firstData & ~3ULL;
        const Segment *text = nullptr; for (auto &s : segments) if (s.name == "__TEXT" && !s.offset) text = &s;
        auto reaches = [](uint64_t a, uint64_t b) { return (a > b ? a - b : b - a) < (127ULL << 20); };
        auto jump = [](uint64_t a, uint64_t b) { return 0x14000000 | ((uint32_t)((int64_t)(b - a) >> 2) & 0x03FFFFFF); };
        for (auto &s : sites) {
            const Code c = replacement(s.word); const uint64_t bytes = 4 * (c.words.size() + 1);
            if (!text || c.words.empty() || end < from + bytes || !reaches(s.address, text->address) ||
                std::any_of(d.begin() + (ptrdiff_t)(end - bytes), d.begin() + (ptrdiff_t)end, [](uint8_t b) { return b != 0; })) { out.left++; continue; }
            end -= bytes; const uint64_t here = text->address + end;
            for (size_t i = 0; i < c.words.size(); i++) put<uint32_t>(d, end + 4 * i, c.words[i]);
            put<uint32_t>(d, end + bytes - 4, jump(here + bytes - 4, s.address + 4)); put<uint32_t>(d, s.offset, jump(s.address, here)); out.replaced++;
        }
        return out;
    }
    if (segments.size() < 2 || link.name != "__LINKEDIT" || link.offset > d.size() || link.address & 0x3fff || link.offset & 0x3fff || 32 + commands + 72 > firstData || !countSegment(d, fixups, fixupBytes, false)) { out.left = sites.size(); return out; }
    for (auto &s : segments) if (s.at > link.at) { out.left = sites.size(); return out; }           // the commands are in the order of the addresses
    // A branch reaches 128 MB. One that has farther to go takes a step in between, on a word that never runs.
    auto near = [](uint64_t a, uint64_t b) { return (a > b ? a - b : b - a) < (127ULL << 20); };
    auto branch = [](uint64_t from, uint64_t to) { return 0x14000000 | ((uint32_t)((int64_t)(to - from) >> 2) & 0x03FFFFFF); };
    struct Step { uint64_t address, offset; };
    std::vector<Step> steps; bool looked = false;
    auto step = [&](uint64_t from, uint64_t to, Step &found) {
        if (!looked) {
            looked = true;
            for (auto &t : texts) for (auto at = std::lower_bound(starts.begin(), starts.end(), t.address); at != starts.end() && *at < t.address + t.size && steps.size() < 4 * sites.size() + 4096; ++at) {
                const uint64_t end = at + 1 == starts.end() ? t.address + t.size : std::min(t.address + t.size, *(at + 1));
                if (*at & 3 || !near(*at, link.address)) continue;              // the others are no step on the way
                unusedWords((const uint32_t *)(d.data() + t.offset + (*at - t.address)), (size_t)(end - *at) / 4, [&](size_t i) { steps.push_back({*at + 4 * i, t.offset + (*at - t.address) + 4 * i}); });
            }
        }
        for (auto it = steps.begin(); it != steps.end(); ++it) if (near(it->address, from) && near(it->address, to)) { found = *it; steps.erase(it); return true; }
        return false;
    };
    std::vector<uint32_t> code;
    for (auto &s : sites) {
        const uint64_t here = link.address + 4 * code.size(); Code c = replacement(s.word);
        const uint64_t last = here + 4 * c.words.size(); Step in{}, back{};
        const bool far = !near(s.address, last);
        if (c.words.empty() || (far && (!step(s.address, here, in) || !step(last, s.address + 4, back)))) { out.left++; continue; }
        put<uint32_t>(d, s.offset, branch(s.address, far ? in.address : here));
        if (far) { put<uint32_t>(d, in.offset, branch(in.address, here)); put<uint32_t>(d, back.offset, branch(back.address, s.address + 4)); }
        code.insert(code.end(), c.words.begin(), c.words.end());
        code.push_back(branch(last, far ? back.address : s.address + 4)); out.replaced++;
    }
    if (code.empty()) return out;
    countSegment(d, fixups, fixupBytes, true);
    const uint64_t room = (4 * code.size() + 0x3fff) & ~0x3fffULL;
    // Everything that says where in __LINKEDIT something is.
    auto shift = [&](uint64_t at) { const uint32_t offset = get<uint32_t>(d, at); if (offset && offset >= link.offset) put<uint32_t>(d, at, (uint32_t)(offset + room)); };
    each([&](uint32_t cmd, uint32_t size, uint64_t at) {
        switch (cmd) {
        case 0x2: shift(at + 8); shift(at + 16); break;                                                                 // symbols, their names
        case 0xb: for (uint64_t o : {32, 40, 48, 56, 64, 72}) if (o + 8 <= size) shift(at + o); break;
        case 0x22: case 0x80000022: for (uint64_t o : {8, 16, 24, 32, 40}) shift(at + o); break;
        case 0x1d: case 0x1e: case 0x26: case 0x29: case 0x2b: case 0x2e: case 0x80000033: case 0x80000034: shift(at + 8); break;
        }
    });
    put<uint64_t>(d, link.at + 24, link.address + room); put<uint64_t>(d, link.at + 40, link.offset + room);
    uint8_t segment[72] = {0}; const uint32_t header[] = {0x19, 72}, last[] = {5, 5, 0, 0}; const uint64_t place[] = {link.address, room, link.offset, room};
    memcpy(segment, header, 8); memcpy(segment + 8, "__ENCORE", 8); memcpy(segment + 24, place, 32); memcpy(segment + 56, last, 16);
    memmove(d.data() + link.at + 72, d.data() + link.at, 32 + commands - link.at); memcpy(d.data() + link.at, segment, 72);
    put<uint32_t>(d, 16, get<uint32_t>(d, 16) + 1); put<uint32_t>(d, 20, (uint32_t)commands + 72);
    Bytes added(room, 0); memcpy(added.data(), code.data(), 4 * code.size());
    d.insert(d.begin() + (ptrdiff_t)link.offset, added.begin(), added.end());
    return out;
}
