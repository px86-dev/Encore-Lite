#pragma once
#include <cstdint>
#include <functional>
#include <map>
#include <memory>
#include <set>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>
#include "bytes.h"

// What iOS 16's libraries export. Paths are install names.
struct ExportSource {
    virtual ~ExportSource() = default;
    // Whether this library's exports are known at all.
    virtual bool listed(const std::string &path) = 0;
    // Whether a load of this library provides the symbol, itself or through a library it re-exports.
    virtual bool has(const std::string &path, const std::string &symbol) = 0;
    // Install names of the Swift overlays (/usr/lib/swift/libswift*.dylib), sorted.
    virtual const std::vector<std::string> &overlays() = 0;
    // Whether the library is part of iOS 16 (only asked for frameworks).
    virtual bool ships(const std::string &path) = 0;
};
// From the running system's shared cache (on the phone) or a folder of .tbd files (tests on a Mac).
std::unique_ptr<ExportSource> encore_cache_exports();
std::unique_ptr<ExportSource> encore_tbd_exports(const std::string &folder);

struct Import {
    std::string name, library;       // library: install name, empty for special ordinals
    uint64_t nameOffset, entryOffset;
    uint32_t ordinal;
    int format;
    bool weak;
};
struct ImportTable { std::vector<std::string> libraries; std::vector<Import> entries; };

struct Findings {                    // what the probe learned about symbols of libraries, by leaf name
    std::map<std::string, std::unordered_set<std::string>> missing, overlay;
    std::set<std::string> unavailable;
};

struct RewriteSettings {
    std::string compatPath;                                  // install name to load
    std::unordered_set<std::string> compatExports, forced, splitOverlaySymbols;
    std::vector<std::string> reexportedLibraries;            // by the compat library
    std::unordered_set<std::string> catalog;                 // "leaf\tsymbol"
    std::string runtimeHooks;                                // the section this system's Swift reads replacements from; empty: leave it
    // Of the app at hand: what its own libraries pass on from the system, symbol by symbol (encore_parse_reexports): library, name, where from.
    mutable std::map<std::string, std::map<std::string, std::string>> passedOn;
    // Of the app at hand too: it counts on iOS 26 for Span. Apps for older systems load that from a library of their own (encore_loads_span), which
    // the App Store leaves out for a phone that reports iOS 26 or later.
    mutable bool lacksSpan = false;
    bool preferHostProviders = false;                        // route moved symbols to this OS's overlays before Encore
};

struct RewriteReport {
    int redirected = 0, weakened = 0, standIns = 0;
    bool addedLibrary = false, collectStandIns = false;
    std::set<std::string> standInNames, missingNames;       // with collectStandIns: which got a stand-in that returns zero, and what nothing provides
};

std::string encore_library_leaf(const std::string &path);
// Whether a program, or its load commands alone, cannot start without the app's own copy of Swift's Span library, and that library's file name.
extern const char *const kSpanLibrary;
bool encore_loads_span(const Bytes &commands);
bool encore_is_macho(const Bytes &data);
bool encore_is_executable(const Bytes &data);
bool encore_has_rpath(const Bytes &data, const std::string &rpath);
// For an app that has to run without function hooks: its calls of two functions of the Swift runtime go to EncoreApps16, which otherwise hooks them
// (packs.cpp). `own`: the image is EncoreApps16. An image that does not load that library stays as it is.
Bytes encore_redirect_runtime(Bytes original, bool own);
// How long the header is once the libraries in `paths` are loaded from there, and how long it can be.
uint64_t encore_header_size(const Bytes &data, const std::map<std::string, std::string> &paths);
uint64_t encore_header_room(const Bytes &data);
Bytes encore_shorten_header(Bytes data, uint64_t excess);        // leaves out load commands that nothing needs
bool encore_is_encrypted(const Bytes &data);
// An asynchronous function that was missing is a stand-in under another name, so a library that has it later does not reach a program that is patched
// already. Whether `exports` has one of those now: the table of symbols still says what was meant.
bool encore_can_replace_stand_ins(const Bytes &d, const std::unordered_set<std::string> &exports);
// Generic types and conformances get what Swift makes of them from a cache. Programs built for iOS 16 or later may leave the room for it to
// the runtime; iOS 15's takes it from the program, at address 0 then (Claude). Gives each of them room, in memory after the last segment
// that can be written; the file stays as long as it is. Returns how many.
size_t encore_give_caches(Bytes &d);
// Fields without a name get an empty one. Returns how many.
size_t encore_name_fields(Bytes &d);
// Throws std::runtime_error when there are no fixups. Entries of a program with classic fixups can only be read (format 0).
ImportTable encore_parse_imports(const Bytes &data);
// Symbols a library passes on from another one, each by itself, through its table of exports (format 4: only the library can be changed).
// Whoever imports them names the library that passes them on, so what iOS 16 lacks has to be put right here.
std::vector<Import> encore_parse_reexports(const Bytes &data);
// fixups.cpp: programs that describe their imports with LC_DYLD_INFO opcodes, and the same program with chained fixups.
bool encore_has_classic_fixups(const Bytes &data);
void encore_classic_imports(const Bytes &data, const std::function<void(const std::string &name, int ordinal, bool weak)> &body);
Bytes encore_chain_fixups(Bytes original);
// Chained fixups of a thin arm64 image in format 6, written as format 2 for iOS 13.1. Classic and format 2 images stay as they are.
Bytes encore_format2_fixups(Bytes image);
// Throws std::runtime_error when the image cannot be rewritten; it is then used as it is.
// These three take the image over: give it with std::move, a large app has programs of 200 MB.
Bytes encore_rewrite_macho(Bytes original, const RewriteSettings &settings, const Findings &found, ExportSource &exports,
                           bool widget, RewriteReport &report);
// What a program or library loads, from its load commands. More of the file is not needed.
std::vector<std::string> encore_loads(const Bytes &commands);
// What a program cannot start without, as "library<tab>name": its strong imports from iOS. Also of an encrypted one.
std::set<std::string> encore_required(const Bytes &original);
// Whether this system, as it is, lacks something the image cannot start without. Also of an encrypted one.
bool encore_lacks(const Bytes &original, ExportSource &exports);
// ldid puts the signature where the names of symbols end. A protected library without symbols has tables behind that place, and lost its exports to the
// signature (VRChat, issue 119): its empty table of names is put behind the last one then.
void encore_keep_link_data(Bytes &d);
// Whether the image has a strong import iOS 16 lacks, so it genuinely has to be rewritten. Reads only the import tables, which
// are never in the encrypted range, so it answers for an image that is still encrypted. One without imports answers false.
bool encore_needs_rewrite(const Bytes &original, const RewriteSettings &settings, const Findings &found, ExportSource &exports);
// Point the image's loads of the libraries in `paths` (install name -> path to load instead) there. The order of the libraries, and
// so every import, stays the same. Adds what it moved to `moved`. Throws std::runtime_error when the header has no room.
Bytes encore_move_libraries(Bytes original, const std::map<std::string, std::string> &paths, std::set<std::string> &moved);
// Where this system has a library it does not have at the path apps name, or that path itself.
std::string encore_present_path(const std::string &path, ExportSource &exports);
// The image with those paths in its load commands. `changed`: it names such a library.
Bytes encore_present_libraries(Bytes original, ExportSource &exports, bool &changed);
// Whether the image cannot start without one of these libraries.
bool encore_requires(const Bytes &original, const std::map<std::string, std::string> &paths);
// Exported names and re-exported libraries of a Mach-O file (the compat library).
void encore_read_library(const Bytes &data, std::unordered_set<std::string> &exports, std::vector<std::string> &reexports);
