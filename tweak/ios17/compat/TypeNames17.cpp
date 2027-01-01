// iOS 17 cannot read a generic type with a requirement of Swift 6 such as ~Copyable (Claude's microphone button: UnsafeSendableBox<OpusPacketEncoder>).
// The reader made for iOS 16 (scripts/modern/swiftrt/proto/lookup.cpp) gets the names the system fails on, and only those. By oryanfang, issue 299.
#include "Private.h"
#include "swift/ABI/Metadata.h"
#include "swift/Runtime/Metadata.h"

using namespace swift;

extern "C" int encore_decode_type_name(size_t request, const char *name, size_t length, const void *const *arguments, const void *substitution,
                                       int systemFailed, void *result);

extern "C" __attribute__((visibility("default"))) int encore_resolve_type_name(size_t request, const char *name, size_t length, const void *const *arguments, const void *substitution,
                                        int systemFailed, void *result) {
  return systemFailed ? encore_decode_type_name(request, name, length, arguments, substitution, systemFailed, result) : 0;
}

// The runtime keeps this to itself; as in shims/missing/runtime/VariadicGenerics.cpp.
int32_t swift::getResilientImmediateMembersOffset(const ClassDescriptor *description) {
  auto &storedBounds = *description->ResilientMetadataBounds.get();
  ptrdiff_t result;
  if (storedBounds.tryGetImmediateMembersOffset(result)) return result / sizeof(void *);
  if (!description->isGeneric()) (void)description->getAccessFunction()(MetadataState::Abstract);
  if (storedBounds.tryGetImmediateMembersOffset(result)) return result / sizeof(void *);
  __builtin_trap();
}
