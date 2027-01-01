// Programs linked for older systems, or by other linkers (GitHub), describe their imports with LC_DYLD_INFO opcodes. The rewriter and
// the passes of the compat library at run time know the newer chained fixups only, so such a program is converted to those first:
// the same pointers to the same symbols, written down differently. tweak/tests/classic_fixups.py compares both with Apple's dyld_info.
#include "rewrite.h"

#include <algorithm>
#include <cstring>
#include <map>
#include <stdexcept>
#include <tuple>

namespace {

enum : uint32_t { SEGMENT = 0x19, INFO = 0x22, INFO_ONLY = 0x80000022, CHAINED = 0x80000034, EXPORTS_TRIE = 0x80000033, SIGNATURE = 0x1D, SYMBOLS = 0x2, DYNAMIC = 0xB };
enum : uint64_t { PAGE = 0x4000 };
[[noreturn]] void fail(const std::string &why) { throw std::runtime_error(why); }

template <class T> T load(const Bytes &d, uint64_t at) {
    if (at > d.size() || d.size() - at < sizeof(T)) fail("truncated Mach-O");
    T v; memcpy(&v, d.data() + at, sizeof v); return v;
}
template <class T> void store(Bytes &d, uint64_t at, T v) {
    if (at > d.size() || d.size() - at < sizeof(T)) fail("truncated Mach-O");
    memcpy(d.data() + at, &v, sizeof v);
}
template <class T> void append(Bytes &d, T v) { const uint8_t *p = (const uint8_t *)&v; d.insert(d.end(), p, p + sizeof v); }

struct Segment { std::string name; uint64_t command, vmaddr, vmsize, fileoff, filesize; };
struct Layout {
    std::vector<Segment> segments;
    uint64_t info = 0, chained = 0, signature = 0, symbols = 0, base = 0;    // offsets of commands; address of the header
    uint64_t last = 0;                                                   // the highest place that a command names, strings and signature aside
    uint32_t rebase[2] = {}, bind[2] = {}, weak[2] = {}, lazy[2] = {}, exports[2] = {};
};

Layout layoutOf(const Bytes &d) {
    if (load<uint32_t>(d, 0) != 0xFEEDFACF) fail("not a thin arm64 Mach-O");
    Layout l; uint64_t at = 32; bool based = false;
    for (uint32_t i = 0, n = load<uint32_t>(d, 16); i < n; i++) {
        const uint32_t cmd = load<uint32_t>(d, at), size = load<uint32_t>(d, at + 4);
        if (size < 8) fail("bad load command");
        if (cmd == SEGMENT) {
            char name[17] = {}; load<uint8_t>(d, at + 71); memcpy(name, d.data() + at + 8, 16);
            Segment s{name, at, load<uint64_t>(d, at + 24), load<uint64_t>(d, at + 32), load<uint64_t>(d, at + 40), load<uint64_t>(d, at + 48)};
            if (!based && !s.fileoff && s.filesize) { l.base = s.vmaddr; based = true; }
            l.segments.push_back(s);
        } else if (cmd == INFO || cmd == INFO_ONLY) {
            l.info = at; uint32_t *parts[] = {l.rebase, l.bind, l.weak, l.lazy, l.exports};
            for (int k = 0; k < 5; k++) for (int j = 0; j < 2; j++) parts[k][j] = load<uint32_t>(d, at + 8 + (uint64_t)k * 8 + (uint64_t)j * 4);
        } else if (cmd == CHAINED) l.chained = at;
        else if (cmd == SIGNATURE) l.signature = at;
        else if (cmd == SYMBOLS) { l.symbols = at; l.last = std::max<uint64_t>(l.last, load<uint32_t>(d, at + 8)); }
        else if (cmd == DYNAMIC) { for (int k : {32, 40, 48, 56, 64, 72}) l.last = std::max<uint64_t>(l.last, load<uint32_t>(d, at + (uint64_t)k)); }
        else if (size == 16 && (cmd == 0x1E || cmd == 0x26 || cmd == 0x29 || cmd == 0x2B || cmd == 0x2E || cmd == EXPORTS_TRIE))   // tables of their own
            l.last = std::max<uint64_t>(l.last, load<uint32_t>(d, at + 8));
        at += size;
    }
    return l;
}

struct Reader {
    const Bytes &d; uint64_t at, end;
    Reader(const Bytes &data, const uint32_t part[2]) : d(data), at(part[0]), end((uint64_t)part[0] + part[1]) { if (end > d.size()) fail("fixups outside the file"); }
    bool more() const { return at < end; }
    uint8_t byte() { if (at >= end) fail("fixups end early"); return d[at++]; }
    uint64_t uleb() { uint64_t v = 0; for (unsigned shift = 0;; shift += 7) { uint8_t b = byte(); if (shift > 63) fail("bad number in fixups"); v |= (uint64_t)(b & 0x7f) << shift; if (!(b & 0x80)) return v; } }
    int64_t sleb() {
        int64_t v = 0; unsigned shift = 0; uint8_t b;
        do { b = byte(); if (shift > 63) fail("bad number in fixups"); v |= (int64_t)((uint64_t)(b & 0x7f) << shift); shift += 7; } while (b & 0x80);
        if (shift < 64 && (b & 0x40)) v |= (int64_t)(~0ULL << shift);
        return v;
    }
    std::string text() { std::string s; while (uint8_t c = byte()) s.push_back((char)c); return s; }
};

struct Bind { std::string name; int ordinal; bool weak; int64_t addend; };
using Place = std::pair<uint32_t, uint64_t>;                             // segment, offset in it

void readRebases(const Bytes &d, const Layout &l, std::set<Place> &out) {
    Reader r(d, l.rebase); uint32_t segment = 0; uint64_t offset = 0;
    auto put = [&](uint64_t count, uint64_t skip) {
        if (count > d.size()) fail("bad count in fixups");
        for (uint64_t i = 0; i < count; i++) { out.insert({segment, offset}); offset += 8 + skip; }
    };
    while (r.more()) {
        const uint8_t b = r.byte(), low = b & 15;
        switch (b & 0xF0) {
            case 0x00: return;
            case 0x10: if (low != 1) fail("a kind of pointer that is not known"); break;
            case 0x20: segment = low; offset = r.uleb(); break;
            case 0x30: offset += r.uleb(); break;
            case 0x40: offset += (uint64_t)low * 8; break;
            case 0x50: put(low, 0); break;
            case 0x60: put(r.uleb(), 0); break;
            case 0x70: put(1, r.uleb()); break;
            case 0x80: { uint64_t count = r.uleb(), skip = r.uleb(); put(count, skip); break; }
            default: fail("a rebase opcode that is not known");
        }
    }
}

enum Kind { Ordinary, Lazy, Coalesced };
void readBinds(const Bytes &d, const uint32_t part[2], Kind kind, const std::function<void(uint32_t, uint64_t, const Bind &)> &body) {
    Reader r(d, part); uint32_t segment = 0; uint64_t offset = 0; Bind b{"", kind == Coalesced ? -3 : 0, false, 0};
    auto put = [&](uint64_t skip) { body(segment, offset, b); offset += 8 + skip; };
    while (r.more()) {
        const uint8_t o = r.byte(), low = o & 15;
        switch (o & 0xF0) {
            case 0x00: if (kind != Lazy) return; break;                 // lazy ones: each is ended
            case 0x10: b.ordinal = low; break;
            case 0x20: { uint64_t v = r.uleb(); if (v > 65000) fail("too many libraries"); b.ordinal = (int)v; break; }
            case 0x30: b.ordinal = low ? (int)(int8_t)(0xF0 | low) : 0; break;
            case 0x40: b.name = r.text(); b.weak = low & 1; break;
            case 0x50: if (low != 1) fail("a kind of pointer that is not known"); break;
            case 0x60: b.addend = r.sleb(); break;
            case 0x70: segment = low; offset = r.uleb(); break;
            case 0x80: offset += r.uleb(); break;
            case 0x90: put(0); break;
            case 0xA0: put(r.uleb()); break;
            case 0xB0: put((uint64_t)low * 8); break;
            case 0xC0: { uint64_t count = r.uleb(), skip = r.uleb(); if (count > d.size()) fail("bad count in fixups"); for (uint64_t i = 0; i < count; i++) put(skip); break; }
            default: fail("a bind opcode that is not known");
        }
    }
}

// The names that the image gives to others.
std::set<std::string> exported(const Bytes &d, const Layout &l) {
    std::set<std::string> names; std::vector<std::pair<uint64_t, std::string>> next; std::set<uint64_t> seen;
    if (!l.exports[1]) return names;
    next.push_back({0, ""});
    while (!next.empty()) {
        const auto [node, name] = next.back(); next.pop_back();
        if (node >= l.exports[1] || !seen.insert(node).second) continue;
        const uint32_t rest[2] = {l.exports[0] + (uint32_t)node, l.exports[1] - (uint32_t)node}; Reader r(d, rest);
        const uint64_t terminal = r.uleb(); if (terminal) names.insert(name);
        r.at += terminal;
        for (int children = r.byte(); children > 0; children--) { std::string more = r.text(); const uint64_t child = r.uleb(); next.push_back({child, name + more}); }
    }
    return names;
}

} // namespace

bool encore_has_classic_fixups(const Bytes &d) {
    const Layout l = layoutOf(d);
    return l.info && !l.chained;
}

void encore_classic_imports(const Bytes &d, const std::function<void(const std::string &, int, bool)> &body) {
    const Layout l = layoutOf(d);
    std::set<std::tuple<std::string, int, bool>> seen;
    auto note = [&](uint32_t, uint64_t, const Bind &b) { if (seen.emplace(b.name, b.ordinal, b.weak).second) body(b.name, b.ordinal, b.weak); };
    readBinds(d, l.bind, Ordinary, note);
    readBinds(d, l.lazy, Lazy, note);
}

Bytes encore_chain_fixups(Bytes original) {
    const Layout l = layoutOf(original);
    if (!l.info || l.chained) fail("no LC_DYLD_INFO");
    Bytes d = std::move(original);

    // What each pointer becomes. A later kind takes the place of an earlier one, as in dyld: a lazy pointer is set to its helper
    // first, and a symbol that several images may define is looked up last.
    std::set<Place> rebases; std::map<Place, Bind> binds;
    readRebases(d, l, rebases);
    auto note = [&](uint32_t segment, uint64_t offset, const Bind &b) { binds[{segment, offset}] = b; };
    readBinds(d, l.bind, Ordinary, note);
    // iOS looks a lazy one up when it is called, and in the new format all of them at launch. Protection adds some that nobody has and nothing calls, under names
    // like "3gwUBay7Zv": real ones begin with an underscore. Those can be missing (Marriott and VRChat).
    readBinds(d, l.lazy, Lazy, [&](uint32_t segment, uint64_t offset, Bind b) { b.weak |= b.name.empty() || b.name[0] != '_'; note(segment, offset, b); });
    // Such a symbol has a pointer to the image's own one as well, for when nobody else has it. The new format has room for one of them, and the lookup has to
    // find something there: where the image does not export its own, which protection takes away, its own is what stays (Marriott, issue 87).
    const std::set<std::string> own = exported(d, l);
    readBinds(d, l.weak, Coalesced, [&](uint32_t segment, uint64_t offset, const Bind &b) {
        if (own.count(b.name) || !rebases.count({segment, offset}) || binds.count({segment, offset})) note(segment, offset, b);
    });

    // The import table. Its ordinary entry has room for 8 bits of the library's number and 23 for the place of the name.
    using Key = std::tuple<std::string, int, bool, int64_t>;
    std::map<Key, uint32_t> indexes; std::vector<Key> imports;
    size_t names = 1; int libraries = 0; bool addends = false;
    auto small = [](int64_t a) { return a >= 0 && a <= 255; };          // fits into the pointer itself
    for (auto &[place, b] : binds) {
        Key key{b.name, b.ordinal, b.weak, small(b.addend) ? 0 : b.addend};
        if (!indexes.emplace(key, (uint32_t)imports.size()).second) continue;
        imports.push_back(key); names += b.name.size() + 1; libraries = std::max(libraries, b.ordinal);
        if (!small(b.addend)) { addends = true; if (b.addend != (int32_t)b.addend) fail("an addend that is too large"); }
    }
    if (imports.size() > 0xFFFFFF) fail("too many imports");
    const int format = names >= 1u << 23 || libraries > 200 ? 3 : addends ? 2 : 1;      // 200: the rewriter adds some
    Bytes table, symbols(1, 0);
    std::unordered_map<std::string, uint32_t> nameAt;
    for (auto &[name, ordinal, weak, addend] : imports) {
        auto [it, fresh] = nameAt.emplace(name, (uint32_t)symbols.size());
        if (fresh) symbols.insert(symbols.end(), name.c_str(), name.c_str() + name.size() + 1);
        if (format == 3) { append<uint64_t>(table, (uint64_t)(uint16_t)ordinal | (uint64_t)weak << 16 | (uint64_t)it->second << 32); append<uint64_t>(table, (uint64_t)addend); }
        else { append<uint32_t>(table, (uint32_t)(uint8_t)ordinal | (uint32_t)weak << 8 | it->second << 9); if (format == 2) append<int32_t>(table, (int32_t)addend); }
    }

    // The pointers of each page, each one with the distance to the next.
    std::vector<std::vector<uint64_t>> places(l.segments.size());
    auto place = [&](const Place &p) {
        if (p.first >= l.segments.size()) fail("a pointer outside the segments");
        const Segment &s = l.segments[p.first];
        if (p.second > s.filesize || s.filesize - p.second < 8 || s.fileoff > d.size() || d.size() - s.fileoff < s.filesize) fail("a pointer outside the file");
        if (p.second % 4 || p.second % PAGE > PAGE - 8) fail("a pointer that is not aligned");
        places[p.first].push_back(p.second);
    };
    for (auto &p : rebases) if (!binds.count(p)) place(p);
    for (auto &[p, b] : binds) place(p);
    Bytes starts; append<uint32_t>(starts, (uint32_t)l.segments.size());
    starts.resize((4 + l.segments.size() * 4 + 7) & ~7ULL);
    for (uint32_t i = 0; i < l.segments.size(); i++) {
        auto &all = places[i]; const Segment &s = l.segments[i];
        if (all.empty()) continue;
        std::sort(all.begin(), all.end());
        const uint64_t pages = all.back() / PAGE + 1;
        if (pages > 0xFFFF) fail("a segment that is too large");
        std::vector<uint16_t> first(pages, 0xFFFF);
        for (size_t k = 0; k < all.size(); k++) {
            const uint64_t at = all[k], page = at / PAGE;
            if (first[page] == 0xFFFF) first[page] = (uint16_t)(at % PAGE);
            const uint64_t distance = k + 1 < all.size() && all[k + 1] / PAGE == page ? all[k + 1] - at : 0;
            if (distance && distance < 8) fail("pointers that overlap");
            const uint64_t next = distance / 4 << 51;
            auto it = binds.find({i, at});
            if (it != binds.end()) {
                const Bind &b = it->second;
                const uint64_t index = indexes.at(Key{b.name, b.ordinal, b.weak, small(b.addend) ? 0 : b.addend});
                store<uint64_t>(d, s.fileoff + at, 1ULL << 63 | next | (small(b.addend) ? (uint64_t)b.addend : 0) << 24 | index);
            } else {
                const uint64_t value = load<uint64_t>(d, s.fileoff + at), high = value >> 56, target = (value & 0xFFFFFFFFFFFFFFULL) - l.base;
                if (target >> 36) fail("a pointer that is too large");
                store<uint64_t>(d, s.fileoff + at, next | high << 36 | target);
            }
        }
        store<uint32_t>(starts, 4 + (uint64_t)i * 4, (uint32_t)starts.size());
        append<uint32_t>(starts, (uint32_t)(22 + pages * 2)); append<uint16_t>(starts, (uint16_t)PAGE); append<uint16_t>(starts, 6);     // DYLD_CHAINED_PTR_64_OFFSET
        append<uint64_t>(starts, s.vmaddr - l.base); append<uint32_t>(starts, 0); append<uint16_t>(starts, (uint16_t)pages);
        for (uint16_t v : first) append<uint16_t>(starts, v);
        starts.resize((starts.size() + 7) & ~7ULL);
    }

    Bytes blob;
    const uint32_t importsAt = 32 + (uint32_t)starts.size(), symbolsAt = importsAt + (uint32_t)table.size();
    for (uint32_t v : {0u, 32u, importsAt, symbolsAt, (uint32_t)imports.size(), (uint32_t)format, 0u, 0u}) append<uint32_t>(blob, v);
    blob.insert(blob.end(), starts.begin(), starts.end());
    blob.insert(blob.end(), table.begin(), table.end());
    blob.insert(blob.end(), symbols.begin(), symbols.end());
    blob.resize((blob.size() + 7) & ~7ULL);

    // In place of the opcodes. They nearly always take more room. If not, before the names of symbols, which end the file: ldid puts
    // the new signature right behind those, whatever is there.
    uint64_t from = UINT64_MAX, to = 0, used = 0;
    for (auto *part : {l.rebase, l.bind, l.weak, l.lazy}) if (part[1]) {
        from = std::min<uint64_t>(from, part[0]); to = std::max<uint64_t>(to, (uint64_t)part[0] + part[1]); used += part[1];
    }
    const bool together = to && to <= d.size() && to - from - used < 64 && !(l.exports[1] && l.exports[0] >= from && l.exports[0] < to);
    uint64_t at = together ? (from + 7) & ~7ULL : 0;
    if (!together || at + blob.size() > to) {
        const Segment &link = l.segments.back();
        if (link.name != "__LINKEDIT" || link.fileoff + link.filesize != d.size()) fail("no room for chained fixups");
        const uint64_t strings = l.symbols ? load<uint32_t>(d, l.symbols + 16) : 0;
        if (strings < link.fileoff || strings > d.size() || std::max<uint64_t>(l.last, l.exports[0]) > strings || (to > strings)) fail("no room for chained fixups");
        at = (strings + 7) & ~7ULL;
        const uint64_t grown = (at - strings + blob.size() + 15) & ~15ULL;
        d.insert(d.begin() + (ptrdiff_t)strings, grown, 0);
        store<uint32_t>(d, l.symbols + 16, (uint32_t)(strings + grown));
        if (l.signature) store<uint32_t>(d, l.signature + 8, (uint32_t)(load<uint32_t>(d, l.signature + 8) + grown));
        const uint64_t size = d.size() - link.fileoff;
        store<uint64_t>(d, link.command + 48, size);
        store<uint64_t>(d, link.command + 32, std::max(link.vmsize, (size + PAGE - 1) & ~(PAGE - 1)));
    }
    if (together) memset(d.data() + from, 0, to - from);
    memcpy(d.data() + at, blob.data(), blob.size());

    // One load command becomes two shorter ones.
    const uint32_t commands = load<uint32_t>(d, 20), old = load<uint32_t>(d, l.info + 4), size = l.exports[1] ? 32 : 16;
    if (old < size || l.info + old > 32 + (uint64_t)commands || 32 + (uint64_t)commands > d.size()) fail("bad load command");
    Bytes fresh; for (uint32_t v : {(uint32_t)CHAINED, 16u, (uint32_t)at, (uint32_t)blob.size()}) append<uint32_t>(fresh, v);
    if (l.exports[1]) for (uint32_t v : {(uint32_t)EXPORTS_TRIE, 16u, l.exports[0], l.exports[1]}) append<uint32_t>(fresh, v);
    memcpy(d.data() + l.info, fresh.data(), size);
    memmove(d.data() + l.info + size, d.data() + l.info + old, 32 + (uint64_t)commands - l.info - old);
    memset(d.data() + 32 + commands - (old - size), 0, old - size);
    store<uint32_t>(d, 16, load<uint32_t>(d, 16) + (l.exports[1] ? 1 : 0)); store<uint32_t>(d, 20, commands - (old - size));
    return d;
}
