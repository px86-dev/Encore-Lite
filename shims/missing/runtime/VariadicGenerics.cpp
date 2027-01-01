// swift_allocateMetadataPack / swift_allocateWitnessTablePack on the iOS 16 runtime.
//
// The two allocators alone are not enough for an app that declares pack-generic types (UberClient's Helix has
// 16): iOS 16 would also key and walk their metadata wrongly. This is the existing back-deployment unit,
// which provides both allocators and instantiates such types itself (hooking swift_getGenericMetadata through
// ElleKit). Do not link it together with build/modern/swiftrt/proto/packs.o.
#include "../../../scripts/modern/swiftrt/proto/packs.cpp"

// Used by the included unit through Metadata.h; internal to libswiftCore. As in proto/cvw.cpp, whose copy wins
// if both are ever linked.
__attribute__((weak, visibility("hidden")))
int32_t swift::getResilientImmediateMembersOffset(const ClassDescriptor *description) {
  auto &storedBounds = *description->ResilientMetadataBounds.get();
  ptrdiff_t result;
  if (storedBounds.tryGetImmediateMembersOffset(result))
    return result / sizeof(void *);
  // Not computed yet: realize the class (its metadata accessor fills the bounds), then read them.
  if (!description->isGeneric())
    (void)description->getAccessFunction()(MetadataState::Abstract);
  if (storedBounds.tryGetImmediateMembersOffset(result))
    return result / sizeof(void *);
  __builtin_trap();
}

__attribute__((weak))
ClassMetadataBounds swift::getResilientMetadataBounds(const ClassDescriptor *description) {
  ClassMetadataBounds bounds;
  auto &storedBounds = *description->ResilientMetadataBounds.get();
  if (storedBounds.tryGet(bounds))
    return bounds;
  if (!description->isGeneric())
    (void)description->getAccessFunction()(MetadataState::Abstract);
  if (storedBounds.tryGet(bounds))
    return bounds;
  __builtin_trap();
}

// Where ElleKit is not loaded into apps (RootHide, unless it is turned on for each) nothing leads the runtime's own functions here. The calls
// that make a type with packs come from the app and from this library: forced.txt sends both to these two, under the names they have.
__asm__(".globl _swift_getGenericMetadata\n.set _swift_getGenericMetadata, _$encoreGenericMetadata\n"
        ".globl _swift_getWitnessTable\n.set _swift_getWitnessTable, _$encoreWitnessTable\n");
