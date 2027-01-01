// Finding protocol conformances through an index.
//
// iOS 16's runtime answers "does this type conform to that protocol?" for a pair it has not met by walking every conformance
// record of every image outside the shared cache. Big apps have over 200,000 records and ask thousands of such questions
// while they launch (SwiftUI does for each value it stores), which can take most of the launch. Here the records are hashed
// once, so that the common answer, no, needs no walk, and neither does the common yes.
//
// Whatever the index cannot settle goes to the runtime: imported C types (each image has a descriptor of its own),
// conformances of Objective-C classes, conditional ones with unusual conditions, and pairs that more than one record speaks of.
//
// SwiftUI asks for each field of each new view whether it is a DynamicProperty. ChatGPT has fields of type `any P` in most of its views and
// hundreds of types like Tagged<UserID, String>, which are Hashable if String is. As long as those went to the runtime, each cost a walk on
// the main thread (1 to 2 ms on an iPhone X) the first time a screen or menu came up.
#include "../../../../shims/common/ElleKit.h"
#include <atomic>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <mach-o/getsect.h>
#include <mach-o/loader.h>
#include <objc/runtime.h>
#include <os/lock.h>

namespace {

struct Conformance { int32_t protocol, type, table; uint32_t flags; };

template <typename T> const T *direct(const int32_t *field) { return *field ? (const T *)((const char *)field + *field) : nullptr; }
template <typename T> const T *indirectable(const int32_t *field) {
  if (!*field) return nullptr;
  auto target = (const char *)field + (*field & ~1);
  return *field & 1 ? *(const T *const *)target : (const T *)target;
}
uint32_t typeKind(const Conformance *c) { return (c->flags >> 3) & 7; }       // 0 a descriptor, 1 a pointer to one, 2 and 3 Objective-C classes
bool isConditional(const Conformance *c) { return (c->flags >> 8) & 0xff; }
bool isUnique(const uint32_t *descriptor) { return *descriptor & 0x40; }

uint64_t mix(const void *a, const void *b) {
  uint64_t h = (((uint64_t)(uintptr_t)a >> 2) * 0x9E3779B97F4A7C15ull) ^ (((uint64_t)(uintptr_t)b >> 2) * 0xC2B2AE3D27D4EB4Full);
  h ^= h >> 32;
  h *= 0xD6E8FEB86659FD93ull;
  return h ^ h >> 29;
}

struct Records { const int32_t *start; uint32_t count; };

const uint32_t *descriptorOf(const Conformance *record) {
  if (typeKind(record) == 0) return direct<uint32_t>(&record->type);
  auto place = typeKind(record) == 1 ? direct<const uint32_t *>(&record->type) : nullptr;
  return place ? *place : nullptr;
}

/// The class of a record of an Objective-C class: by name, or through a pointer, which is null for a class this system lacks.
const void *classOf(const Conformance *record) {
  if (typeKind(record) == 2) { auto name = direct<char>(&record->type); return name ? (const void *)objc_lookUpClass(name) : nullptr; }
  auto place = direct<const void *>(&record->type);
  return place ? *place : nullptr;
}

/// The records of some images, eight bytes for each. Never changes once it is in the list.
struct Segment {
  static constexpr uint32_t several = 1u << 31;
  struct Entry { uint32_t tag, record; };       // record: 1 + its number, with `several` if there is another for the same pair; 0 is free
  struct Special { const void *protocol; uint8_t what; };                      // 1: Objective-C classes, 2: imported C types
  struct ClassRecord { uint32_t record, next; };                               // the number of a record of an Objective-C class; next: 1 + a place, 0 ends
  Entry *entries = nullptr;
  Special *specials = nullptr;
  uint32_t *firstClass = nullptr;                                              // for each of `specials`, 1 + a place in classRecords
  ClassRecord *classRecords = nullptr;
  Records *images = nullptr;
  uint32_t mask = 0, specialMask = 0, imageCount = 0;
  Segment *next = nullptr;

  const Conformance *record(uint32_t number) const {
    for (uint32_t i = 0; i < imageCount; number -= images[i].count, i++)
      if (number < images[i].count) return indirectable<Conformance>(images[i].start + number);
    return nullptr;
  }
  bool matches(const Conformance *record, const void *protocol, const void *type) const {
    return record && indirectable<void>(&record->protocol) == protocol && descriptorOf(record) == type;
  }
  /// 0: none, 1: `found` is the only one, 2: several.
  int find(const void *protocol, const void *type, const Conformance *&found) const {
    uint64_t hash = mix(protocol, type);
    for (uint32_t i = (uint32_t)hash & mask; entries[i].record; i = (i + 1) & mask) {
      if (entries[i].tag != (uint32_t)(hash >> 32)) continue;
      auto candidate = record((entries[i].record & ~several) - 1);
      if (!matches(candidate, protocol, type)) continue;
      found = candidate;
      return entries[i].record & several ? 2 : 1;
    }
    return 0;
  }
  /// Whether a record says that one of these Objective-C classes conforms.
  template <typename Test> bool anyClass(const void *protocol, Test test) const {
    for (uint32_t i = (uint32_t)mix(protocol, nullptr) & specialMask; specials[i].protocol; i = (i + 1) & specialMask) {
      if (specials[i].protocol != protocol) continue;
      for (uint32_t k = firstClass[i]; k; k = classRecords[k - 1].next)
        if (test(classOf(record(classRecords[k - 1].record)))) return true;
      return false;
    }
    return false;
  }
};

std::atomic<Segment *> segments{nullptr};
std::atomic<uint32_t> waiting{0};
Records pending[1024];
os_unfair_lock lock = OS_UNFAIR_LOCK_INIT;

uint32_t capacity(size_t count) { uint32_t size = 16; while (size < count * 5 / 4 + 8) size *= 2; return size; }

Segment *build(const Records *images, uint32_t count) {
  size_t total = 0, odd = 0;
  for (uint32_t i = 0; i < count; i++) total += images[i].count;
  auto segment = new Segment;
  segment->images = (Records *)malloc(count * sizeof *images);
  memcpy(segment->images, images, count * sizeof *images);
  segment->imageCount = count;
  uint32_t size = capacity(total);
  segment->entries = (Segment::Entry *)calloc(size, sizeof(Segment::Entry));
  segment->mask = size - 1;
  auto each = [&](auto body) {
    uint32_t number = 0;
    for (uint32_t i = 0; i < count; i++)
      for (uint32_t k = 0; k < images[i].count; k++, number++) {
        auto record = indirectable<Conformance>(images[i].start + k);
        auto protocol = record ? indirectable<void>(&record->protocol) : nullptr;
        if (protocol) body(record, protocol, number);      // null: a protocol this system lacks
      }
  };
  each([&](const Conformance *record, const void *protocol, uint32_t number) {
    auto type = descriptorOf(record);
    if (!type) { odd += typeKind(record) > 1; return; }
    if (!isUnique(type)) { odd++; return; }
    uint64_t hash = mix(protocol, type);
    uint32_t i = (uint32_t)hash & segment->mask;
    for (; segment->entries[i].record; i = (i + 1) & segment->mask)
      if (segment->entries[i].tag == (uint32_t)(hash >> 32) && segment->matches(segment->record((segment->entries[i].record & ~Segment::several) - 1), protocol, type)) {
        segment->entries[i].record |= Segment::several;
        return;
      }
    segment->entries[i] = {(uint32_t)(hash >> 32), number + 1};
  });
  size = capacity(odd);
  segment->firstClass = (uint32_t *)calloc(size, sizeof(uint32_t));
  segment->classRecords = (Segment::ClassRecord *)malloc((odd + 1) * sizeof(Segment::ClassRecord));
  uint32_t classCount = 0;
  segment->specials = (Segment::Special *)calloc(size, sizeof(Segment::Special));
  segment->specialMask = size - 1;
  each([&](const Conformance *record, const void *protocol, uint32_t number) {
    auto type = descriptorOf(record);
    uint8_t what = !type ? (typeKind(record) > 1 ? 1 : 0) : isUnique(type) ? 0 : 2;
    if (!what) return;
    uint32_t i = (uint32_t)mix(protocol, nullptr) & segment->specialMask;
    while (segment->specials[i].protocol && segment->specials[i].protocol != protocol) i = (i + 1) & segment->specialMask;
    segment->specials[i].protocol = protocol;
    segment->specials[i].what |= what;
    if (what == 1) {
      segment->classRecords[classCount] = {number, segment->firstClass[i]};
      segment->firstClass[i] = ++classCount;
    }
  });
  return segment;
}

bool full = false;
void add(const int32_t *start, size_t count) {
  if (!start || !count) return;
  os_unfair_lock_lock(&lock);
  uint32_t n = waiting.load(std::memory_order_relaxed);
  if (n < sizeof pending / sizeof *pending) {
    pending[n] = {start, (uint32_t)count};
    waiting.store(n + 1, std::memory_order_release);
  } else full = true;
  os_unfair_lock_unlock(&lock);
}
void imageAdded(const struct mach_header *header, intptr_t) {
  if (header->flags & 0x80000000) return;       // MH_DYLIB_IN_CACHE: dyld has these in tables of its own
  unsigned long size = 0;
  auto start = (const int32_t *)getsectiondata((const struct mach_header_64 *)header, "__TEXT", "__swift5_proto", &size);
  add(start, size / 4);
}
// A program can also hand the runtime records from anywhere. Claude does so for most of its own.
void (*originalRegister)(const int32_t *, const int32_t *);
void registerConformances(const int32_t *begin, const int32_t *end) {
  if (end > begin) add(begin, (size_t)(end - begin));
  originalRegister(begin, end);
}

const Segment *index() {
  if (waiting.load(std::memory_order_acquire)) {
    os_unfair_lock_lock(&lock);
    if (uint32_t n = waiting.load(std::memory_order_relaxed)) {
      auto made = build(pending, n);
      made->next = segments.load(std::memory_order_relaxed);
      segments.store(made, std::memory_order_release);
      waiting.store(0, std::memory_order_release);
    }
    os_unfair_lock_unlock(&lock);
  }
  return segments.load(std::memory_order_acquire);
}

const void *(*getWitnessTable)(const void *conformance, const void *type, const void *const *arguments);
const void *errorProtocol;                                       // `any Error` is an Error itself; no other existential conforms to anything
const void *(*conformsTo)(const void *type, const void *protocol);
using TypeByName = __attribute__((swiftcall)) const void *(*)(const char *name, size_t length, const void *context, const void *const *arguments);
TypeByName typeByName;

size_t nameLength(const char *name) {
  size_t i = 0;
  for (; name[i]; i++) {
    if (name[i] >= 0x01 && name[i] <= 0x17) i += 4;              // a relative reference
    else if (name[i] >= 0x18 && name[i] <= 0x1f) i += 8;
  }
  return i;
}

/// A conditional conformance of a struct or enum. -1: not settled here, 0: a condition is not met, 1: `table` is it.
/// The conditions are those of ProtocolConformanceDescriptor::getWitnessTable; only `T: P` and `T: AnyObject` are looked at.
int conditional(const Conformance *record, const void *type, const uint32_t *descriptor, const void *&table) {
  if (!(descriptor[0] & 0x80)) return -1;                        // not generic?
  auto generic = (const uint16_t *)(descriptor + 9);             // after the seven words of a struct or enum, the instantiation cache and pattern
  if (generic[3] & 1) return -1;                                 // type packs
  auto arguments = (const void *const *)type + 2;
  auto next = (const int32_t *)(record + 1);
  if (record->flags >> 6 & 1) next++;                            // the module of a retroactive conformance
  const uint32_t count = record->flags >> 8 & 0xff;
  if (record->flags >> 24 & 0xff) return -1;                     // conditions on packs
  const void *tables[16];
  uint32_t found = 0;
  for (uint32_t i = 0; i < count; i++, next += 3) {
    const uint32_t flags = (uint32_t)next[0], kind = flags & 0x1f;
    if (flags & ~0x9fu || (kind != 0 && kind != 0x1f)) return -1;
    auto name = direct<char>(&next[1]);
    const void *subject = name ? typeByName(name, nameLength(name), descriptor, arguments) : nullptr;
    if (!subject || (uintptr_t)subject & 1) return -1;
    if (kind == 0x1f) {
      const uintptr_t is = *(const uintptr_t *)subject;
      if (next[2] || !(is > 0x7ff || is == 0 || is == 0x305)) return -1;
      continue;
    }
    if (next[2] & 2) return -1;                                  // an Objective-C protocol
    auto place = (const char *)&next[2] + (next[2] & ~3);
    const void *protocol = next[2] & 1 ? *(const void *const *)place : place;
    if (!protocol) return -1;
    const void *witness = conformsTo(subject, protocol);
    if (!witness) return 0;
    if (!(flags & 0x80)) continue;                               // needs no table
    if (found == sizeof tables / sizeof *tables) return -1;
    tables[found++] = witness;
  }
  table = getWitnessTable(record, type, tables);
  return table ? 1 : -1;
}

struct DyldResult { uintptr_t kind; const void *value; };       // 0 a descriptor, 1 a witness table, 2 not found, 3 surely not
DyldResult (*findWithDyld)(const void *protocol, const void *objcClass, const void *descriptor);

} // namespace

/// Whether the index settles it; the witness table, or null for no, then goes to `answer`.
extern "C" __attribute__((visibility("hidden"))) bool encore_fast_conformance(const void *type, const void *protocol, const void **answer) {
  if (!findWithDyld || !type || !protocol || full) return false;
  auto words = (const uintptr_t *)type;
  uintptr_t kind = words[0];
  struct Step { const void *objcClass; const uint32_t *descriptor; } steps[24];
  int count = 0;
  bool isClass = false;
  if (kind == 0x200 || kind == 0x201 || kind == 0x202) {         // struct, enum, Optional
    auto descriptor = (const uint32_t *)words[1];
    if (!isUnique(descriptor)) return false;
    steps[count++] = {nullptr, descriptor};
  } else if (kind > 0x7ff || kind == 0 || kind == 0x305) {       // a class, or the wrapper of an Objective-C one
    isClass = true;
    auto cls = kind == 0x305 ? (const uintptr_t *)words[1] : words;
    while (cls) {
      if (count == sizeof steps / sizeof *steps) return false;
      const uint32_t *descriptor = cls[4] & 2 ? (const uint32_t *)cls[8] : nullptr;      // a Swift class; null too for one made at run time
      if (descriptor && !isUnique(descriptor)) return false;
      if (descriptor && !cls[1] && ((const int32_t *)descriptor)[5]) return false;     // its superclass is not known yet
      steps[count++] = {cls, descriptor};
      cls = (const uintptr_t *)cls[1];
    }
  } else if (kind == 0x301 || kind == 0x302 || kind == 0x304 || kind == 0x306) {
    *answer = nullptr;                                           // tuples, functions, metatypes: no record speaks of them
    return true;
  } else if ((kind == 0x303 || kind == 0x307) && errorProtocol &&
             (protocol != errorProtocol || (kind == 0x303 && (((const uint32_t *)type)[2] >> 24 & 0x3f) != 1))) {
    *answer = nullptr;                                           // `any P`; the flags of `any Error` name it as a special one
    return true;
  } else {
    return false;                                                // imported and built-in types
  }

  auto first = index();
  auto ofThisClass = [&](const void *cls) {
    for (int i = 0; cls && i < count; i++) if (steps[i].objcClass == cls) return true;
    return false;
  };
  if (isClass) for (auto s = first; s; s = s->next) if (s->anyClass(protocol, ofThisClass)) return false;
  for (int i = 0; i < count; i++) {
    auto found = findWithDyld(protocol, steps[i].objcClass, steps[i].descriptor);
    switch ((uint32_t)found.kind) {
    case 1: *answer = found.value; return true;
    case 2: break;
    case 3: *answer = nullptr; return true;
    default: return false;
    }
  }
  for (int i = 0; i < count; i++) {
    if (!steps[i].descriptor) continue;
    const Conformance *hit = nullptr;
    for (auto s = first; s; s = s->next) {
      const Conformance *found = nullptr;
      int many = s->find(protocol, steps[i].descriptor, found);
      if (many > 1 || (many && hit)) return false;
      if (many) hit = found;
    }
    if (!hit) continue;
    // A superclass's conformance goes with the superclass's metadata; leave that to the runtime.
    if (i) return false;
    if (isConditional(hit)) {
      const void *table = nullptr;
      int settled = isClass ? -1 : conditional(hit, type, steps[i].descriptor, table);
      *answer = table;
      return settled >= 0;
    }
    *answer = getWitnessTable(hit, type, nullptr);
    return true;
  }
  *answer = nullptr;
  return true;
}

__attribute__((constructor)) static void encore_index_conformances() {
  auto core = dlopen("/usr/lib/swift/libswiftCore.dylib", RTLD_LAZY | RTLD_NOLOAD);
  getWitnessTable = core ? (decltype(getWitnessTable))dlsym(core, "swift_getWitnessTable") : nullptr;
  errorProtocol = core ? dlsym(core, "$ss5ErrorMp") : nullptr;
  conformsTo = core ? (decltype(conformsTo))dlsym(core, "swift_conformsToProtocol") : nullptr;
  typeByName = core ? (TypeByName)dlsym(core, "swift_getTypeByMangledNameInContext") : nullptr;
  if (!conformsTo || !typeByName) return;
  auto find = (decltype(findWithDyld))dlsym(RTLD_DEFAULT, "_dyld_find_protocol_conformance");
  auto hook = encoreHookFunction();
  auto target = core ? dlsym(core, "swift_registerProtocolConformances") : nullptr;
  if (!getWitnessTable || !find || !hook || !target) return;
  hook(target, (void *)registerConformances, (void **)&originalRegister);
  if (!originalRegister) return;
  _dyld_register_func_for_add_image(imageAdded);
  findWithDyld = find;
}
