// Point an app binary's missing imports at the compatibility library.
//
// C++ port of rewrite_macho() in scripts/rewrite_app.py for apps that stay on iOS 16's SwiftUI. The two must give the same
// bytes for the same findings (tweak/tests/parity_macho.py); the reasons behind each rule are documented there and in
// docs/REWRITE-IOS16.md.
#include "rewrite.h"

#include <algorithm>
#include <cstring>
#include <functional>
#include <stdexcept>

namespace {

enum : uint32_t {
    MAGIC = 0xFEEDFACF, MH_EXECUTE = 2, LC_SEGMENT = 0x19, LC_DYLIB = 0xC, LC_WEAK = 0x80000018, LC_REEXPORT = 0x8000001F, LC_UPWARD = 0x80000023,
    LC_LAZY = 0x20, LC_ID = 0xD, LC_RPATH = 0x8000001C, LC_CHAINED = 0x80000034, LC_SYMBOLS = 0x2, READ_ONLY = 0x10,
};
[[noreturn]] void fail(const std::string &why) { throw std::runtime_error(why); }

template <class T> T load(const Bytes &d, uint64_t at) {
    if (at > d.size() || d.size() - at < sizeof(T)) fail("truncated Mach-O");
    T v; memcpy(&v, d.data() + at, sizeof v); return v;
}
template <class T> void store(Bytes &d, uint64_t at, T v) {
    if (at > d.size() || d.size() - at < sizeof(T)) fail("truncated Mach-O");
    memcpy(d.data() + at, &v, sizeof v);
}
std::string cstring(const Bytes &d, uint64_t at) {
    if (at >= d.size()) fail("name outside the file");
    const void *end = memchr(d.data() + at, 0, d.size() - at);
    if (!end) fail("unterminated name");
    return std::string((const char *)d.data() + at, (const char *)end);
}
bool starts(const std::string &s, const char *p) { return s.compare(0, strlen(p), p) == 0; }
bool ends(const std::string &s, const std::string &p) { return s.size() >= p.size() && !s.compare(s.size() - p.size(), p.size(), p); }
bool isSystem(const std::string &p) { return starts(p, "/System/") || starts(p, "/usr/lib/"); }
bool isLoad(uint32_t c) { return c == LC_DYLIB || c == LC_WEAK || c == LC_REEXPORT || c == LC_UPWARD || c == LC_LAZY; }

// A saved probe can name an unavailable library without enumerating all its
// imports. Do not apply that leaf name to a bundled framework or override a known export list.
bool unavailable(const std::string &path, const std::string &leaf, const Findings &found, ExportSource &sys) {
    return found.unavailable.count(leaf) && (starts(path, "/System/Library/") || starts(path, "/usr/lib/swift/")) &&
           !sys.listed(path);
}

void eachCommand(const Bytes &d, const std::function<void(uint32_t cmd, uint32_t size, uint64_t at)> &body) {
    uint32_t n = load<uint32_t>(d, 16); uint64_t at = 32;
    for (uint32_t i = 0; i < n; i++) {
        uint32_t cmd = load<uint32_t>(d, at), size = load<uint32_t>(d, at + 4);
        if (size < 8) fail("bad load command");
        body(cmd, size, at); at += size;
    }
}

const std::string kSwiftUI = "/System/Library/Frameworks/SwiftUI.framework/SwiftUI";

std::string overlayLeaf(const std::string &path) {           // /usr/lib/swift/libswiftNetwork.dylib -> Network
    std::string base = path.substr(path.rfind('/') + 1);
    return starts(base, "libswift") && ends(base, ".dylib") ? base.substr(8, base.size() - 14) : "";
}

// In the table of exports the number has as many bytes as the old one took: 7 bits in each.
bool setPassedOn(Bytes &d, const Import &e, uint32_t ordinal) {
    const uint64_t width = e.nameOffset;
    if (width < 5 && ordinal >> (7 * width)) return false;
    for (uint64_t i = 0; i < width; i++) store<uint8_t>(d, e.entryOffset + i, (uint8_t)((i < 5 ? ordinal >> (7 * i) & 0x7f : 0) | (i + 1 < width ? 0x80 : 0)));
    return true;
}
void setOrdinal(Bytes &d, const Import &e, uint32_t ordinal) {
    if (e.format == 4) { setPassedOn(d, e, ordinal); return; }
    if (e.format == 3) store<uint64_t>(d, e.entryOffset, (load<uint64_t>(d, e.entryOffset) & ~0xFFFFULL) | (ordinal & 0xFFFF));
    else store<uint32_t>(d, e.entryOffset, (load<uint32_t>(d, e.entryOffset) & ~0xFFu) | (ordinal & 0xFF));
}
void setWeak(Bytes &d, const Import &e, bool weak) {
    if (e.format == 4) return;
    if (e.format == 3) { uint64_t v = load<uint64_t>(d, e.entryOffset); store<uint64_t>(d, e.entryOffset, weak ? v | 1 << 16 : v & ~(1ULL << 16)); }
    else { uint32_t v = load<uint32_t>(d, e.entryOffset); store<uint32_t>(d, e.entryOffset, weak ? v | 1 << 8 : v & ~(1u << 8)); }
}

// Frameworks absent from iOS 16 whose every import is therefore missing.
const std::set<std::string> kUnmapped = {"libswiftObservation", "MarketplaceKit", "Symbols", "libswiftSynchronization",
                                         "libswift_errno", "libswift_stdio", "libswift_signal"};
const std::set<std::string> kSplitOverlays = {"libswift_errno", "libswift_stdio", "libswift_signal"};
// The only modules whose missing functions get a zero-returning stand-in: apps guard the others at the feature level.
const std::set<std::string> kStandInModules = {"SwiftUI", "SwiftUICore", "UIKit", "Foundation", "CoreGraphics", "Combine",
                                               "Swift", "Observation", "StoreKit"};
// Initializers the compat library wraps under a shorter name of its own.
const std::map<std::string, std::string> kRenamed = {
    {"_$s9WidgetKit19StaticConfigurationV4kind8provider7contentACyxGSS_qd__x5EntryQyd__ctcAA16TimelineProviderRd__lufC", "_$encoreStaticConfiguration"},
    {"_$s9WidgetKit19IntentConfigurationV4kind6intent8provider7contentACyxq_GSS_xmqd__q_5EntryQyd__ctc0C0Qyd__RszAA0C16TimelineProviderRd__lufC", "_$encoreIntentConfiguration"},
    {"_$s7SwiftUI5ImageV10systemNameACSS_tcfC", "_$encoreImageSystemName"},
    {"_$s7SwiftUI5ImageV10systemName13variableValueACSS_SdSgtcfC", "_$encoreImageSystemVariable"},
    {"_$s10Foundation19AttributedSubstringV13setAttributesyyAA18AttributeContainerVF", "_$encoreSetAttributes"},
    {"__availability_version_check", "_encore_availability_check"},
};

const std::string kSectionCreate = "_$s7SwiftUI7SectionV6create10isExpanded7content6header6footerACyxq_q0_GAA7BindingVySbGSg_q_xq0_tFZ";
// swift-perception as a framework: it has to choose Observation like the app, which was built for iOS 17 without asking.
const std::set<std::string> kPerception = {"Perception", "PerceptionCore"};
bool containsPerception(const Bytes &d) {                    // swift-perception linked into this program
    return memmem(d.data(), d.size(), "\0_PerceptionRegistrar", 22) && memmem(d.data(), d.size(), "\0PerceptionCore", 16);
}
bool containsIntrospect(const Bytes &d) {                    // SwiftUIIntrospect linked into this program, or its own framework
    return memmem(d.data(), d.size(), "\0SwiftUIIntrospect", 19) && memmem(d.data(), d.size(), "\0PlatformViewVersion", 21);
}

bool plainFunction(const std::string &name) {
    if (starts(name, "_OBJC_")) return false;
    if (starts(name, "_$s")) {
        for (const char *async : {"YaF", "YaK", "YaA"}) if (name.find(async) != std::string::npos) return false;
        for (const char *data : {"Mn", "Mp", "Mc", "MV", "VN", "ON", "CN", "WP", "Wl", "Tl", "Tq", "Tn", "QOMQ", "Mo", "MF", "Ml", "TL", "Tb", "Tu", "vM", "vr"})
            if (ends(name, data)) return false;
    }
    return true;
}

std::string mangledModule(const std::string &name) {
    if (!starts(name, "_$s")) return "";
    size_t i = 3; uint64_t n = 0;
    while (i < name.size() && isdigit((unsigned char)name[i])) { n = std::min<uint64_t>(n * 10 + (uint64_t)(name[i] - '0'), 1 << 20); i++; }
    if (i > 3) return name.substr(i, n);
    return name.size() > 3 && (name[3] == 's' || name[3] == 'S') ? "Swift" : "";
}

// Import ordinals only ever called through a stub, and those used at all (scripts/rewrite_app.py explains the scan).
void stubUse(const Bytes &d, std::set<uint32_t> &only, std::set<uint32_t> &used) {
    struct Section { uint64_t addr = 0, size = 0; uint32_t offset = 0; bool found = false; } got, lazy, stubs, text;
    eachCommand(d, [&](uint32_t cmd, uint32_t, uint64_t at) {
        if (cmd != LC_SEGMENT) return;
        for (uint32_t i = 0, n = load<uint32_t>(d, at + 64); i < n; i++) {
            uint64_t s = at + 72 + (uint64_t)i * 80; char sect[17] = {}, seg[17] = {};
            load<uint8_t>(d, s + 79);
            memcpy(sect, d.data() + s, 16); memcpy(seg, d.data() + s + 16, 16);
            Section found{load<uint64_t>(d, s + 32), load<uint64_t>(d, s + 40), load<uint32_t>(d, s + 48), true};
            if (!strcmp(sect, "__got")) got = found;
            else if (!strcmp(sect, "__la_symbol_ptr")) lazy = found;        // where older linkers put the pointers of functions
            else if (!strcmp(sect, "__stubs")) stubs = found;
            else if (!strcmp(sect, "__text") && !strcmp(seg, "__TEXT")) text = found;
        }
    });
    if (!got.found || !stubs.found || !text.found) return;
    if (lazy.found) {                                        // both tables, as one with a gap
        if (lazy.addr < got.addr) std::swap(lazy, got);
    }
    const int64_t slots = (int64_t)((lazy.found ? lazy.addr + lazy.size - got.addr : got.size) / 8);
    auto inside = [&](uint64_t offset, uint64_t size) { if (offset > d.size() || size > d.size() - offset) fail("section outside the file"); };
    inside(got.offset, got.size); inside(lazy.offset, lazy.size); inside(stubs.offset, stubs.size / 12 * 12); inside(text.offset, text.size / 4 * 4);
    auto word = [&](uint64_t offset) { uint32_t v; memcpy(&v, d.data() + offset, 4); return v; };
    auto slotOf = [&](uint32_t adrp, uint32_t ldr, int64_t pc) {
        int64_t imm = (int64_t)(((adrp >> 5) & 0x7ffff) << 2 | ((adrp >> 29) & 3)) << 12;
        if (imm & (1LL << 32)) imm -= 1LL << 33;
        int64_t byte = (pc & ~0xfffLL) + imm + (int64_t)((ldr >> 10) & 0xfff) * 8 - (int64_t)got.addr;
        return byte >= 0 ? byte / 8 : -((-byte + 7) / 8);
    };
    std::set<int64_t> called, direct;
    for (uint64_t i = 0; i < stubs.size / 12; i++) {         // adrp x16, page; ldr x16, [x16, #off]; br x16
        uint32_t a = word(stubs.offset + i * 12), l = word(stubs.offset + i * 12 + 4);
        if ((a & 0x9f00001f) == 0x90000010 && (l & 0xffc003ff) == 0xf9400210) called.insert(slotOf(a, l, (int64_t)(stubs.addr + i * 12)));
    }
    const uint64_t words = text.size / 4;
    for (uint64_t i = 0; i + 8 < words; i++) {
        uint32_t a = word(text.offset + i * 4);
        if ((a & 0x9f000000) != 0x90000000) continue;
        for (uint64_t k = 1; k < 9; k++) {
            uint32_t n = word(text.offset + (i + k) * 4);
            if ((n & 0xffc00000) != 0xf9400000 || ((n >> 5) & 31) != (a & 31)) continue;
            int64_t slot = slotOf(a, n, (int64_t)(text.addr + i * 4));
            if (slot >= 0 && slot < slots) direct.insert(slot);
        }
    }
    auto note = [&](int64_t slot, bool isCalled) {
        if (slot < 0 || slot >= slots) return;
        const uint64_t byte = (uint64_t)slot * 8;
        if (byte + 8 > got.size && !(lazy.found && got.addr + byte >= lazy.addr)) return;
        uint64_t raw = load<uint64_t>(d, byte + 8 <= got.size ? got.offset + byte : lazy.offset + (got.addr + byte - lazy.addr));
        if (!(raw >> 63)) return;
        uint32_t ordinal = raw & 0xffffff;
        used.insert(ordinal);
        if (isCalled && !direct.count(slot)) only.insert(ordinal);
    };
    for (int64_t s : called) note(s, true);
    for (int64_t s : direct) note(s, false);
}

// The load commands of Swift libraries this iOS lacks, from which nothing has to be there. A system library that is only linked
// stops dyld as surely as a missing symbol, and leaves no symbol to find it by: Teams links the overlays that iOS 18 split off
// libswiftDarwin and takes nothing from them.
std::vector<uint64_t> unneeded(const Bytes &d, const std::vector<Import> &imports, ExportSource &sys) {
    std::set<uint32_t> needed;
    for (auto &e : imports) if (!e.weak) needed.insert((uint32_t)e.ordinal);
    std::vector<uint64_t> out; uint32_t ordinal = 0;
    eachCommand(d, [&](uint32_t cmd, uint32_t, uint64_t at) {
        if (!isLoad(cmd) || needed.count(++ordinal) || cmd != LC_DYLIB) return;
        const std::string path = cstring(d, at + load<uint32_t>(d, at + 8));
        if (starts(path, "/usr/lib/swift/") && !sys.listed(path) && !sys.ships(path)) out.push_back(at);
    });
    return out;
}

} // namespace

std::string encore_library_leaf(const std::string &path) {
    std::string b = path.substr(path.rfind('/') + 1);
    if (ends(b, ".dylib")) { b.resize(b.size() - 6); b = b.substr(0, b.find('.')); }
    return b;
}

bool encore_is_macho(const Bytes &d) { return d.size() >= 32 && load<uint32_t>(d, 0) == MAGIC; }

bool encore_is_executable(const Bytes &d) { return encore_is_macho(d) && load<uint32_t>(d, 12) == MH_EXECUTE; }

bool encore_has_rpath(const Bytes &d, const std::string &rpath) {
    if (!encore_is_macho(d)) return false;
    bool found = false;
    eachCommand(d, [&](uint32_t cmd, uint32_t size, uint64_t at) {
        if (cmd != LC_RPATH) return;
        uint32_t off = load<uint32_t>(d, at + 8);
        if (off >= 12 && off < size && cstring(d, at + off) == rpath) found = true;
    });
    return found;
}

uint64_t encore_header_size(const Bytes &d, const std::map<std::string, std::string> &paths) {
    uint64_t size = 32ULL + load<uint32_t>(d, 20);
    eachCommand(d, [&](uint32_t cmd, uint32_t old, uint64_t at) {
        if (!isLoad(cmd)) return;
        const uint32_t name = load<uint32_t>(d, at + 8);
        if (name < 24 || name >= old) return;
        auto it = paths.find(cstring(d, at + name));
        if (it != paths.end()) size += ((name + it->second.size() + 1 + 7) & ~7ULL) - old;
    });
    return size;
}

uint64_t encore_header_room(const Bytes &d) {
    uint64_t first = d.size();
    eachCommand(d, [&](uint32_t cmd, uint32_t, uint64_t at) {
        if (cmd != LC_SEGMENT) return;
        auto note = [&](uint64_t offset) { if (offset) first = std::min(first, offset); };
        note(load<uint64_t>(d, at + 40));
        for (uint32_t i = 0, n = load<uint32_t>(d, at + 64); i < n; i++) note(load<uint32_t>(d, at + 72 + (uint64_t)i * 80 + 48));
    });
    return first;
}

Bytes encore_redirect_runtime(Bytes d, bool own) {
    static const std::map<std::string, std::string> names = {{"_swift_getGenericMetadata", "_$encoreGenericMetadata"}, {"_swift_getWitnessTable", "_$encoreWitnessTable"}};
    ImportTable table;
    try { table = encore_parse_imports(d); } catch (const std::runtime_error &) { return d; }           // it imports nothing
    uint32_t ordinal = 0;                                                               // 0: the image itself
    for (size_t i = 0; i < table.libraries.size(); i++) if (ends(table.libraries[i], "/EncoreApps16.dylib")) ordinal = (uint32_t)i + 1;
    if (!own && !ordinal) return d;
    for (auto &e : table.entries) {
        auto it = names.find(e.name);
        if (it == names.end() || e.format < 1 || e.format > 3 || e.library != "/usr/lib/swift/libswiftCore.dylib") continue;
        memset(d.data() + e.nameOffset, 0, e.name.size()); memcpy(d.data() + e.nameOffset, it->second.data(), it->second.size());
        setOrdinal(d, e, own ? 0 : ordinal);
    }
    return d;
}

bool encore_is_encrypted(const Bytes &d) {
    bool yes = false;
    eachCommand(d, [&](uint32_t cmd, uint32_t, uint64_t at) { if (cmd == 0x21 || cmd == 0x2C) yes = load<uint32_t>(d, at + 16) != 0; });
    return yes;
}

ImportTable encore_parse_imports(const Bytes &d) {
    if (load<uint32_t>(d, 0) != MAGIC) fail("not a thin arm64 Mach-O");
    ImportTable t; uint64_t fixups = 0;
    eachCommand(d, [&](uint32_t cmd, uint32_t, uint64_t at) {
        if (isLoad(cmd)) t.libraries.push_back(cstring(d, at + load<uint32_t>(d, at + 8)));
        else if (cmd == LC_CHAINED) fixups = load<uint32_t>(d, at + 8);
    });
    if (!fixups && encore_has_classic_fixups(d)) {
        encore_classic_imports(d, [&](const std::string &name, int ordinal, bool weak) {
            Import e{name, "", 0, 0, (uint32_t)ordinal, 0, weak};
            if (ordinal >= 1 && (size_t)ordinal <= t.libraries.size()) e.library = t.libraries[(size_t)ordinal - 1];
            t.entries.push_back(std::move(e));
        });
        return t;
    }
    if (!fixups) fail("no LC_DYLD_CHAINED_FIXUPS");
    uint64_t imports = fixups + load<uint32_t>(d, fixups + 8), symbols = fixups + load<uint32_t>(d, fixups + 12);
    uint32_t count = load<uint32_t>(d, fixups + 16), format = load<uint32_t>(d, fixups + 20);
    if (format < 1 || format > 3) fail("unknown import format");
    t.entries.reserve(count);
    for (uint32_t i = 0; i < count; i++) {
        Import e; e.format = (int)format; uint64_t name;
        if (format == 3) {
            e.entryOffset = imports + (uint64_t)i * 16;
            uint64_t v = load<uint64_t>(d, e.entryOffset);
            e.ordinal = v & 0xFFFF; e.weak = v >> 16 & 1; name = v >> 32;
        } else {
            e.entryOffset = imports + (uint64_t)i * (format == 2 ? 8 : 4);
            uint32_t v = load<uint32_t>(d, e.entryOffset);
            e.ordinal = v & 0xFF; e.weak = v >> 8 & 1; name = v >> 9;
        }
        e.nameOffset = symbols + name; e.name = cstring(d, e.nameOffset);
        if (e.ordinal >= 1 && e.ordinal <= t.libraries.size()) e.library = t.libraries[e.ordinal - 1];
        t.entries.push_back(std::move(e));
    }
    return t;
}

std::vector<Import> encore_parse_reexports(const Bytes &d) {
    std::vector<Import> out; std::vector<std::string> libraries; uint64_t start = 0, size = 0;
    eachCommand(d, [&](uint32_t cmd, uint32_t, uint64_t at) {
        if (isLoad(cmd)) libraries.push_back(cstring(d, at + load<uint32_t>(d, at + 8)));
        else if (cmd == 0x80000033) { start = load<uint32_t>(d, at + 8); size = load<uint32_t>(d, at + 12); }           // LC_DYLD_EXPORTS_TRIE
        else if (cmd == 0x22 || cmd == 0x80000022) { start = load<uint32_t>(d, at + 40); size = load<uint32_t>(d, at + 44); }   // LC_DYLD_INFO
    });
    if (!size) return out;
    const uint64_t end = start + size;
    if (end > d.size()) fail("exports outside the file");
    auto number = [&](uint64_t &at) {
        uint64_t v = 0;
        for (unsigned shift = 0;; shift += 7) {
            if (at >= end || shift > 63) fail("bad table of exports");
            const uint8_t b = d[at++]; v |= (uint64_t)(b & 0x7f) << shift;
            if (!(b & 0x80)) return v;
        }
    };
    auto word = [&](uint64_t &at) { std::string s = cstring(d, at); at += s.size() + 1; if (at > end) fail("bad table of exports"); return s; };
    uint64_t visits = 0; std::vector<std::pair<uint64_t, std::string>> todo = {{0, ""}};
    while (!todo.empty()) {
        auto [node, prefix] = std::move(todo.back()); todo.pop_back();
        if (node >= size || ++visits > size) fail("bad table of exports");
        uint64_t at = start + node; const uint64_t terminal = number(at), children = at + terminal;
        if (children >= end) fail("bad table of exports");
        if (terminal && number(at) & 8) {                    // passed on
            Import e{"", "", 0, at, 0, 4, false};
            e.ordinal = (uint32_t)number(at); e.nameOffset = at - e.entryOffset;            // for this format: the bytes the number takes
            e.name = word(at); if (e.name.empty()) e.name = prefix;
            if (e.ordinal >= 1 && e.ordinal <= libraries.size()) e.library = libraries[e.ordinal - 1];
            out.push_back(std::move(e));
        }
        at = children; const uint8_t count = d[at++];
        for (int i = 0; i < count; i++) { std::string edge = word(at); todo.push_back({number(at), prefix + edge}); }
    }
    return out;
}

void encore_read_library(const Bytes &d, std::unordered_set<std::string> &exports, std::vector<std::string> &reexports) {
    eachCommand(d, [&](uint32_t cmd, uint32_t, uint64_t at) {
        if (cmd == LC_REEXPORT) reexports.push_back(cstring(d, at + load<uint32_t>(d, at + 8)));
        if (cmd != LC_SYMBOLS) return;
        uint64_t table = load<uint32_t>(d, at + 8), strings = load<uint32_t>(d, at + 16);
        for (uint32_t i = 0, n = load<uint32_t>(d, at + 12); i < n; i++) {
            uint64_t s = table + (uint64_t)i * 16; uint8_t type = load<uint8_t>(d, s + 4);
            // External, defined, and neither a debugging entry nor private.
            if ((type & 0xe0) || (type & 0x10) || !(type & 1) || !(type & 0x0e)) continue;
            exports.insert(cstring(d, strings + load<uint32_t>(d, s)));
        }
    });
}

// An app can replace functions of the Swift runtime, with a table for each version of Swift in a section named after it. Claude does:
// it keeps some conformances where only its own functions find them, and has tables from Swift 6.0 on. iOS 17's Swift, 5.9, takes the
// same table: conformsToProtocol, conformsToProtocol2 and conformsToProtocolCommon are entries 10 to 12 and getKeyPath is 13 in both.
// Returns where the section's name is, or 0 when there is nothing to rename.
static uint64_t newerHooks(const Bytes &d, const std::string &wanted) {
    if (wanted.empty() || !encore_is_executable(d)) return 0;    // the runtime only looks in the program itself
    uint64_t found = 0; bool has = false;
    eachCommand(d, [&](uint32_t cmd, uint32_t, uint64_t at) {
        if (cmd != LC_SEGMENT || strncmp((const char *)d.data() + at + 8, "__DATA", 16)) return;
        for (uint32_t i = 0, n = load<uint32_t>(d, at + 64); i < n; i++) {
            const uint64_t section = at + 72 + (uint64_t)i * 80; char name[17] = {}; memcpy(name, d.data() + section, 16);
            if (wanted == name) has = true;
            if (!strcmp(name, "__swift60_hooks")) found = section;
        }
    });
    return has ? 0 : found;
}

Bytes encore_rewrite_macho(Bytes original, const RewriteSettings &S, const Findings &found, ExportSource &sys, bool widget,
                           RewriteReport &report) {
    if (encore_is_encrypted(original)) { encore_parse_imports(original); fail("still encrypted"); }
    if (encore_has_classic_fixups(original)) original = encore_chain_fixups(std::move(original));
    ImportTable info = encore_parse_imports(original);
    const std::vector<std::string> libs = info.libraries;
    try { for (auto &e : encore_parse_reexports(original)) info.entries.push_back(std::move(e)); }
    catch (const std::runtime_error &) {}                    // a table we cannot read stays as it is
    Bytes data = std::move(original);
    if (uint64_t name = newerHooks(data, S.runtimeHooks)) { memset(data.data() + name, 0, 16); memcpy(data.data() + name, S.runtimeHooks.data(), std::min<size_t>(16, S.runtimeHooks.size())); }
    const uint32_t ncmds = load<uint32_t>(data, 16), sizeofcmds = load<uint32_t>(data, 20);

    auto inExports = [&](const std::string &n) { return S.compatExports.count(n) != 0; };
    auto known = [](const std::map<std::string, std::unordered_set<std::string>> &m, const std::string &leaf, const std::string &n) {
        auto it = m.find(leaf); return it != m.end() && it->second.count(n);
    };
    auto reexported = [&](const std::string &n) {
        for (auto &p : S.reexportedLibraries) if (sys.has(p, n)) return true;
        return false;
    };
    std::set<std::string> reexportOverlays;
    for (auto &p : S.reexportedLibraries) { std::string leaf = overlayLeaf(p); if (!leaf.empty()) reexportOverlays.insert(leaf); }

    auto absentFramework = [&](const std::string &path) { return starts(path, "/System/Library/Frameworks/") && !sys.ships(path); };

    uint64_t firstData = 0;
    eachCommand(data, [&](uint32_t cmd, uint32_t, uint64_t at) {
        if (cmd == LC_SEGMENT) {
            char name[17] = {}; memcpy(name, data.data() + at + 8, 16);
            uint32_t flags = load<uint32_t>(data, at + 68);
            if (!strcmp(name, "__DATA_CONST") && flags & READ_ONLY) store<uint32_t>(data, at + 68, flags & ~READ_ONLY);
            auto note = [&](uint64_t offset) { if (offset && (!firstData || offset < firstData)) firstData = offset; };
            note(load<uint64_t>(data, at + 40));
            for (uint32_t i = 0, n = load<uint32_t>(data, at + 64); i < n; i++) note(load<uint32_t>(data, at + 72 + (uint64_t)i * 80 + 48));
        } else if (cmd == LC_DYLIB) {
            std::string path = cstring(data, at + load<uint32_t>(data, at + 8));
            bool weak = starts(path, "/usr/lib/encore-");
            // A system library iOS 16 does not ship would stop dyld; its imports are redirected or weak below.
            if (starts(path, "/System/Library/") || starts(path, "/usr/lib/swift/"))
                weak |= absentFramework(path) || found.unavailable.count(encore_library_leaf(path));
            if (weak) store<uint32_t>(data, at, LC_WEAK);
        }
    });

    // Probe and catalog entries identify system providers by leaf. Never apply
    // them to a bundled framework that happens to share the same name.
    auto eligible = [&](const Import &e) {
        return e.ordinal >= 1 && e.ordinal <= libs.size() && (isSystem(e.library) || e.library == S.compatPath);
    };
    auto inOverlay = [&](const std::string &leaf, const std::string &n) {
        if (known(found.overlay, leaf, n)) return true;
        return sys.has("/usr/lib/swift/libswift" + leaf + ".dylib", n) &&
               !sys.has("/System/Library/Frameworks/" + leaf + ".framework/" + leaf, n);
    };
    auto missingHere = [&](const Import &e, const std::string &leaf, bool overlay) {
        const std::string &path = e.library, &n = e.name;
        if (overlay || absentFramework(path) || kUnmapped.count(leaf) || known(found.missing, leaf, n) ||
            unavailable(path, leaf, found, sys) || S.catalog.count(leaf + "\t" + n)) return true;
        return isSystem(path) && sys.listed(path) && !sys.has(path, n) &&
               !S.splitOverlaySymbols.count(n);
    };
    // A symbol its iOS 16 library lacks but a Swift overlay exports: newer systems moved overlay code into frameworks.
    auto movedProvider = [&](const Import &e) -> std::string {
        const std::string &path = e.library, &n = e.name;
        if (path == S.compatPath || !isSystem(path) || inExports(n)) return "";
        const auto leaf = encore_library_leaf(path);
        if (sys.listed(path) ? sys.has(path, n) : !(known(found.missing, leaf, n) || unavailable(path, leaf, found, sys))) return "";
        // iOS 18 split SwiftUI in two. Xcode links the half through the whole, other tools name it directly.
        if (encore_library_leaf(path) == "SwiftUICore" && sys.has(kSwiftUI, n)) return kSwiftUI;
        if (starts(n, "_$s")) for (auto &o : sys.overlays()) if (sys.has(o, n)) return o;
        return "";
    };
    // Patched by an older version, whose library had what this one leaves to iOS 16: the library that has it.
    auto returnedTo = [&](const Import &e) -> std::string {
        const std::string &n = e.name;
        if (e.library != S.compatPath || inExports(n) || reexported(n)) return "";
        for (auto &l : libs) if (l != S.compatPath && isSystem(l) && sys.has(l, n)) return l;
        for (auto &o : found.overlay) if (o.second.count(n)) return "/usr/lib/swift/libswift" + o.first + ".dylib";
        if (starts(n, "_$s")) for (auto &o : sys.overlays()) if (sys.has(o, n)) return o;
        return "";
    };
    bool needsSwiftUI = false;

    std::set<std::string> directOverlays;
    std::unordered_set<std::string> forced = S.forced;
    // Is there data in FinanceKit? Only a program that knows of bank data, new in iOS 17.4, gets the library's answer.
    if (std::none_of(info.entries.begin(), info.entries.end(), [](const Import &e) { return e.name == "_$s10FinanceKit0A5StoreC8DataTypeO09financialD0yA2EmFWC"; }))
        forced.erase("_$s10FinanceKit0A5StoreC15isDataAvailableySbAC0E4TypeOFZ");
    for (auto &e : info.entries) {
        if (!eligible(e)) continue;
        if (!e.weak && !(forced.count(e.name) && inExports(e.name))) {
            std::string leaf = encore_library_leaf(e.library);
            if (inOverlay(leaf, e.name) && !inExports(e.name) && !reexportOverlays.count(leaf)) directOverlays.insert(leaf);
        }
        std::string moved = movedProvider(e);
        if (moved.empty() && !overlayLeaf(returnedTo(e)).empty()) moved = returnedTo(e);
        if (moved == kSwiftUI) needsSwiftUI = true;
        else if (!moved.empty() && !reexportOverlays.count(overlayLeaf(moved))) directOverlays.insert(overlayLeaf(moved));
    }

    std::vector<std::string> wanted = {S.compatPath}, added;
    for (auto &leaf : directOverlays) wanted.push_back("/usr/lib/swift/libswift" + leaf + ".dylib");
    if (needsSwiftUI) wanted.push_back(kSwiftUI);
    std::map<std::string, uint32_t> ordinalOf;
    for (size_t i = 0; i < libs.size(); i++) ordinalOf.emplace(libs[i], (uint32_t)i + 1);
    for (auto &path : wanted) if (ordinalOf.emplace(path, (uint32_t)(libs.size() + added.size() + 1)).second) added.push_back(path);
    const uint32_t compat = ordinalOf[S.compatPath];
    if (compat > 65535) fail("too many libraries");

    Bytes block;
    for (auto &path : added) {
        uint32_t size = (uint32_t)((24 + path.size() + 1 + 7) & ~7ULL); size_t at = block.size();
        block.resize(at + size);
        store<uint32_t>(block, at, LC_DYLIB); store<uint32_t>(block, at + 4, size); store<uint32_t>(block, at + 8, 24);
        memcpy(block.data() + at + 24, path.data(), path.size());
    }
    if (!block.empty()) {
        uint64_t end = 32 + (uint64_t)sizeofcmds;
        if ((firstData && end + block.size() > firstData) || end + block.size() > data.size()) fail("no header room for LC_LOAD_DYLIB");
        memcpy(data.data() + end, block.data(), block.size());
        store<uint32_t>(data, 16, ncmds + (uint32_t)added.size()); store<uint32_t>(data, 20, sizeofcmds + (uint32_t)block.size());
        report.addedLibrary = true;
    }

    std::string own;                                         // this library's own name
    eachCommand(data, [&](uint32_t cmd, uint32_t, uint64_t at) { if (cmd == LC_ID) own = encore_library_leaf(cstring(data, at + load<uint32_t>(data, at + 8))); });
    // SwiftUI's own code for a Section, compiled into this program, asks for the version too (Availability.c).
    const bool makesSections = std::any_of(info.entries.begin(), info.entries.end(), [](const Import &e) { return e.name == kSectionCreate; });
    for (auto &e : info.entries) {
        if (!eligible(e)) continue;
        auto it = kRenamed.find(e.name);
        if (it == kRenamed.end() || e.format == 4) continue;
        std::string replacement = it->second;
        // An app on iOS 16's SwiftUI told that its minimum is available would reach newer SwiftUI that is not there.
        if (e.name == "__availability_version_check" && !widget) {
            if (kPerception.count(own)) replacement = "_encore_observation_check";
            else if (makesSections || containsPerception(data) || containsIntrospect(data)) replacement = "_encore_perception_check";
            else continue;
        }
        if (!inExports(replacement)) continue;
        memset(data.data() + e.nameOffset, 0, e.name.size());
        memcpy(data.data() + e.nameOffset, replacement.data(), replacement.size());
        e.name = replacement; forced.insert(e.name);
    }

    // Base names of async function pointers (...Tu). A missing one left NULL crashes the caller
    // before any feature guard, so both it and the function it names go to a generic nil stub.
    std::set<std::string> tuBases;
    for (auto &e : info.entries) if (eligible(e) && ends(e.name, "Tu")) tuBases.insert(e.name.substr(0, e.name.size() - 2));

    // For the log. The names are the program's own: no more than the log can take, and no control characters.
    auto note = [&](std::set<std::string> &names, const std::string &name) {
        if (report.collectStandIns && names.size() < 250 && name.size() <= 256 &&
            name.find_first_not_of("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_$") == std::string::npos) names.insert(name);
    };
    auto overlayOrdinal = [&](const std::string &path) { return reexportOverlays.count(overlayLeaf(path)) ? compat : ordinalOf.at(path); };
    for (auto &e : info.entries) {
        if (!eligible(e)) continue;
        const std::string leaf = encore_library_leaf(e.library); const std::string &n = e.name;
        if (kSplitOverlays.count(leaf) && S.splitOverlaySymbols.count(n)) { if (e.weak) setWeak(data, e, false); continue; }
        if (std::string back = returnedTo(e); !back.empty()) { setOrdinal(data, e, overlayLeaf(back).empty() ? ordinalOf.at(back) : overlayOrdinal(back)); continue; }
        if (e.weak) {
            if (e.library != S.compatPath && isSystem(e.library) && inExports(n) && !sys.has(e.library, n)) { setOrdinal(data, e, compat); report.redirected++; }
            else { std::string moved = movedProvider(e); if (!moved.empty()) { setOrdinal(data, e, overlayOrdinal(moved)); report.redirected++; } }
            continue;
        }
        if (e.library == S.compatPath && !inExports(n) && !reexported(n)) {     // from an older compat library
            setWeak(data, e, true);
            continue;
        }
        if (forced.count(n) && inExports(n)) { setOrdinal(data, e, compat); report.redirected++; continue; }
        bool overlay = inOverlay(leaf, n);
        if (!missingHere(e, leaf, overlay)) continue;
        if (inExports(n)) { setOrdinal(data, e, compat); report.redirected++; continue; }
        if (overlay) { setOrdinal(data, e, overlayOrdinal("/usr/lib/swift/libswift" + leaf + ".dylib")); report.redirected++; continue; }
        std::string moved = movedProvider(e);
        if (!moved.empty()) { setOrdinal(data, e, overlayOrdinal(moved)); report.redirected++; continue; }
        if (e.format == 4) continue;                         // nobody has it: its name cannot be changed here
        // Async function pointer / its async function, missing on iOS 16: NULL is fatal (the caller reads the
        // pointer's context size at offset 4 and tail-calls it), so point them at a generic nil-returning stub.
        if (ends(n, "Tu") && inExports("_encore_async_fp_stub") && n.size() >= 21) {
            const std::string rep = "_encore_async_fp_stub";
            memset(data.data() + e.nameOffset, 0, e.name.size());
            memcpy(data.data() + e.nameOffset, rep.data(), rep.size());
            e.name = rep; setOrdinal(data, e, compat); report.redirected++; continue;
        }
        if (tuBases.count(n) && inExports("_encore_async_stub") && n.size() >= 18) {
            const std::string rep = "_encore_async_stub";
            memset(data.data() + e.nameOffset, 0, e.name.size());
            memcpy(data.data() + e.nameOffset, rep.data(), rep.size());
            e.name = rep; setOrdinal(data, e, compat); report.redirected++; continue;
        }
        setWeak(data, e, true); report.weakened++;           // nothing provides it: NULL instead of stopping dyld
        note(report.missingNames, n);
    }

    // Missing functions that are only called get a zero-returning stand-in: bound to the compat library, which does not
    // export them, they stay NULL and shims/mobile/MissingFunctions.c fills the slot.
    try {
        ImportTable now = encore_parse_imports(data);
        std::map<std::string, uint32_t> byLeaf;
        for (size_t i = 0; i < now.libraries.size(); i++)
            if (isSystem(now.libraries[i])) byLeaf.emplace(encore_library_leaf(now.libraries[i]), (uint32_t)i + 1);
        for (auto &e : now.entries) {                        // undo an earlier run's
            if (!e.weak || e.ordinal != compat || !starts(e.name, "_$s") || inExports(e.name) || reexported(e.name)) continue;
            std::string module = mangledModule(e.name);
            auto it = module.empty() ? byLeaf.end() : byLeaf.find(module);
            if (it == byLeaf.end()) it = byLeaf.find("libswift" + module);
            if (it != byLeaf.end() && it->second != compat) setOrdinal(data, e, it->second);
        }
        now = encore_parse_imports(data);
        std::vector<uint32_t> candidates;
        for (uint32_t i = 0; i < now.entries.size(); i++) {
            auto &e = now.entries[i];
            if (!e.weak || e.ordinal == compat || e.ordinal < 1 || e.ordinal > now.libraries.size() || !isSystem(e.library)) continue;
            if (!plainFunction(e.name) || !kStandInModules.count(mangledModule(e.name)) || inExports(e.name)) continue;
            const auto leaf = encore_library_leaf(e.library);
            bool absent = sys.listed(e.library) ? !sys.has(e.library, e.name) :
                          known(found.missing, leaf, e.name) || unavailable(e.library, leaf, found, sys);
            if (absent && !reexported(e.name)) candidates.push_back(i);
        }
        if (!candidates.empty()) {
            std::set<uint32_t> only, used;
            stubUse(data, only, used);
            for (uint32_t i : candidates) if (only.count(i) || (starts(now.entries[i].name, "_$s") && used.count(i))) {
                setOrdinal(data, now.entries[i], compat); report.standIns++;
                note(report.standInNames, now.entries[i].name);
            }
        }
        for (uint64_t at : unneeded(data, encore_parse_imports(data).entries, sys)) store<uint32_t>(data, at, LC_WEAK);
    } catch (const std::runtime_error &) {}                  // leave those imports as they are

    // Apps built for iOS 26 target A12+ (ARMv8.3+) and emit LDAPR{,B,H} (and zero-offset LDAPUR/STLUR),
    // which trigger SIGILL on A11 and earlier CPUs (iPhone 8 / 8 Plus / X). Rewrite in place to ARMv8.0 LDAR/STLR.
    eachCommand(data, [&](uint32_t cmd, uint32_t, uint64_t at) {
        if (cmd != LC_SEGMENT) return;
        for (uint32_t i = 0, n = load<uint32_t>(data, at + 64); i < n; i++) {
            const uint64_t s = at + 72 + (uint64_t)i * 80;
            const uint32_t flags = load<uint32_t>(data, s + 64);
            if ((flags & 0x80000400u) == 0) continue;        // S_ATTR_PURE_INSTRUCTIONS | S_ATTR_SOME_INSTRUCTIONS
            char sect[17] = {}; memcpy(sect, data.data() + s, 16);
            if (!strcmp(sect, "__stubs") || !strcmp(sect, "__stub_helper") ||
                !strcmp(sect, "__auth_stubs") || !strcmp(sect, "__objc_stubs")) continue;
            const uint64_t size = load<uint64_t>(data, s + 40);
            const uint32_t offset = load<uint32_t>(data, s + 48);
            if (!offset || size < 4 || offset > data.size() || size > data.size() - offset) continue;
            for (uint64_t p = offset, end = offset + (size & ~3ULL); p < end; p += 4) {
                uint32_t w; memcpy(&w, data.data() + p, 4);
                uint32_t rep = w;
                if ((w & 0x3FFFFC00u) == 0x38BFC000u) rep = (w & 0xC00003FFu) | 0x08DFFC00u;      // LDAPR{,B,H} -> LDAR{,B,H}
                else if ((w & 0x3FFFFC00u) == 0x19400000u) rep = (w & 0xC00003FFu) | 0x08DFFC00u; // LDAPUR{,B,H} #0 -> LDAR{,B,H}
                else if ((w & 0x3FFFFC00u) == 0x19000000u) rep = (w & 0xC00003FFu) | 0x089FFC00u; // STLUR{,B,H} #0 -> STLR{,B,H}
                if (rep != w) memcpy(data.data() + p, &rep, 4);
            }
        }
    });
    return data;
}

Bytes encore_move_libraries(Bytes original, const std::map<std::string, std::string> &paths, std::set<std::string> &moved) {
    if (load<uint32_t>(original, 0) != MAGIC) fail("not a thin arm64 Mach-O");
    const uint64_t oldEnd = 32 + (uint64_t)load<uint32_t>(original, 20);
    uint64_t firstData = original.size();
    Bytes commands; std::set<std::string> found;
    eachCommand(original, [&](uint32_t cmd, uint32_t size, uint64_t at) {
        if (at + size > oldEnd || oldEnd > original.size()) fail("bad load command");
        const size_t to = commands.size();
        if (cmd == LC_SEGMENT) {
            auto note = [&](uint64_t offset) { if (offset) firstData = std::min(firstData, offset); };
            note(load<uint64_t>(original, at + 40));
            for (uint32_t i = 0, n = load<uint32_t>(original, at + 64); i < n; i++) note(load<uint32_t>(original, at + 72 + (uint64_t)i * 80 + 48));
        }
        if (isLoad(cmd)) {
            const uint32_t name = load<uint32_t>(original, at + 8);     // what is before the name is kept: newer linkers have flags there
            if (name < 24 || name >= size) fail("bad load command");
            auto it = paths.find(cstring(original, at + name));
            if (it != paths.end()) {
                const uint32_t grown = (uint32_t)((name + it->second.size() + 1 + 7) & ~7ULL);
                commands.resize(to + grown);
                memcpy(commands.data() + to, original.data() + at, name);
                store<uint32_t>(commands, to + 4, grown);
                memcpy(commands.data() + to + name, it->second.data(), it->second.size());
                found.insert(it->first);
                return;
            }
        }
        commands.insert(commands.end(), original.begin() + (ptrdiff_t)at, original.begin() + (ptrdiff_t)(at + size));
    });
    if (found.empty()) return original;
    if (32 + commands.size() > firstData) fail("no header room for the libraries' new paths");
    Bytes data = std::move(original);
    memset(data.data() + 32, 0, std::max<uint64_t>(oldEnd - 32, commands.size()));
    memcpy(data.data() + 32, commands.data(), commands.size());
    store<uint32_t>(data, 20, (uint32_t)commands.size());
    moved.insert(found.begin(), found.end());
    return data;
}

// ActivityKit became a public framework in iOS 16.1. Before that the same library is there as a private one, and apps name a path
// that does not exist: every call to it went to address 0 (Muse, Grok).
std::string encore_present_path(const std::string &path, ExportSource &sys) {
    static const std::map<std::string, std::string> earlier = {
        {"/System/Library/Frameworks/ActivityKit.framework/ActivityKit", "/System/Library/PrivateFrameworks/ActivityKit.framework/ActivityKit"},
    };
    auto it = earlier.find(path);
    return it != earlier.end() && !sys.ships(path) && sys.ships(it->second) ? it->second : path;
}

Bytes encore_present_libraries(Bytes original, ExportSource &sys, bool &changed) {
    std::map<std::string, std::string> paths; std::set<std::string> moved;
    eachCommand(original, [&](uint32_t cmd, uint32_t, uint64_t at) {
        if (!isLoad(cmd)) return;
        std::string path = cstring(original, at + load<uint32_t>(original, at + 8)), present = encore_present_path(path, sys);
        if (present != path) paths[path] = present;
    });
    changed = !paths.empty();
    return changed ? encore_move_libraries(std::move(original), paths, moved) : original;
}

bool encore_requires(const Bytes &d, const std::map<std::string, std::string> &paths) {
    bool yes = false;
    eachCommand(d, [&](uint32_t cmd, uint32_t, uint64_t at) {
        if (isLoad(cmd) && cmd != LC_WEAK && cmd != LC_LAZY) yes |= paths.count(cstring(d, at + load<uint32_t>(d, at + 8))) != 0;
    });
    return yes;
}

std::vector<std::string> encore_loads(const Bytes &commands) {
    std::vector<std::string> out;
    eachCommand(commands, [&](uint32_t cmd, uint32_t, uint64_t at) { if (isLoad(cmd)) out.push_back(cstring(commands, at + load<uint32_t>(commands, at + 8))); });
    return out;
}

std::set<std::string> encore_required(const Bytes &original) {
    ImportTable info; std::set<std::string> out;
    try { info = encore_parse_imports(original); } catch (const std::runtime_error &) { return out; }
    try { for (auto &e : encore_parse_reexports(original)) info.entries.push_back(std::move(e)); } catch (const std::runtime_error &) {}
    for (auto &e : info.entries)
        if (!e.weak && e.ordinal >= 1 && e.ordinal <= info.libraries.size() && isSystem(e.library)) out.insert(encore_library_leaf(e.library) + "\t" + e.name);
    return out;
}

bool encore_lacks(const Bytes &original, ExportSource &sys) {
    ImportTable info;
    try { info = encore_parse_imports(original); } catch (const std::runtime_error &) { return false; }
    for (auto &e : info.entries)
        if (!e.weak && e.ordinal >= 1 && e.ordinal <= info.libraries.size() && isSystem(e.library) && sys.listed(e.library) && !sys.has(e.library, e.name)) return true;
    return false;
}

bool encore_needs_rewrite(const Bytes &original, const RewriteSettings &S, const Findings &found, ExportSource &sys) {
    ImportTable info;
    try {
        info = encore_parse_imports(original);
    } catch (const std::runtime_error &) { return false; }
    try { for (auto &e : encore_parse_reexports(original)) info.entries.push_back(std::move(e)); } catch (const std::runtime_error &) {}
    if (!unneeded(original, info.entries, sys).empty() || newerHooks(original, S.runtimeHooks)) return true;
    bool hasArmv83 = false;
    eachCommand(original, [&](uint32_t cmd, uint32_t, uint64_t at) {
        if (hasArmv83 || cmd != LC_SEGMENT) return;
        for (uint32_t i = 0, n = load<uint32_t>(original, at + 64); i < n && !hasArmv83; i++) {
            const uint64_t s = at + 72 + (uint64_t)i * 80;
            if ((load<uint32_t>(original, s + 64) & 0x80000400u) == 0) continue;
            char sect[17] = {}; memcpy(sect, original.data() + s, 16);
            if (!strcmp(sect, "__stubs") || !strcmp(sect, "__stub_helper") ||
                !strcmp(sect, "__auth_stubs") || !strcmp(sect, "__objc_stubs")) continue;
            const uint64_t size = load<uint64_t>(original, s + 40);
            const uint32_t offset = load<uint32_t>(original, s + 48);
            if (!offset || size < 4 || offset > original.size() || size > original.size() - offset) continue;
            for (uint64_t p = offset, end = offset + (size & ~3ULL); p < end; p += 4) {
                uint32_t w; memcpy(&w, original.data() + p, 4);
                const uint32_t m = w & 0x3FFFFC00u;
                if (m == 0x38BFC000u || m == 0x19400000u || m == 0x19000000u) { hasArmv83 = true; break; }
            }
        }
    });
    if (hasArmv83) return true;
    auto known = [](const std::map<std::string, std::unordered_set<std::string>> &m, const std::string &leaf, const std::string &n) {
        auto it = m.find(leaf); return it != m.end() && it->second.count(n) != 0;
    };
    for (auto &e : info.entries) {
        if (e.weak || e.ordinal < 1 || e.ordinal > info.libraries.size() || !isSystem(e.library)) continue;
        const std::string leaf = encore_library_leaf(e.library), &n = e.name;
        if (S.splitOverlaySymbols.count(n)) continue;
        // iOS 17.2 ends a program that calls these the usual way (../ios17/compat/ExceptionPorts17.c, only in the libraries from there on).
        if (n.size() > 16 && !n.compare(n.size() - 16, 16, "_exception_ports") && S.forced.count(n)) return true;
        // A strong system import absent on iOS 16 (or named by the probe/catalog) aborts dyld unless rewritten.
        if (known(found.missing, leaf, n) || unavailable(e.library, leaf, found, sys) || S.catalog.count(leaf + "\t" + n) ||
            (sys.listed(e.library) && !sys.has(e.library, n)))
            return true;
    }
    return false;
}
