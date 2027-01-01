// Names of types with a pack of conformances (`HX`), which Swift 5.9 of iOS 17 cannot read: it finds no type, although it can make it.
//
// The runtime does not use the conformances in a name, it only has to get past them. So the list a pack is made of becomes the list of
// conditions of a conformance it knows: `<list> HX` is written as `SS SH Hp <list> HC`, String: Hashable. Those three are not remembered
// as substitutions, so later references in the name still mean the same.
//
// Where a list begins is found by reading the name with Swift 6.4's demangler (build_compat.py links a private copy).
#include "swift/ABI/Metadata.h"
#include "swift/Demangling/Demangler.h"
#include <vector>

using namespace swift;
using namespace swift::Demangle;

namespace {

struct Reader : Demangler {
  struct Start { size_t at; bool inside; };       // inside: one operator made this and something before it
  std::vector<Start> starts;
  std::vector<size_t> sending;

  // Fills in where each list begins and where its `HX` is.
  bool find(StringRef name, unsigned max, size_t *begin, size_t *end, unsigned &count) {
    DemangleInitRAII state(*this, name, [this](SymbolicReferenceKind kind, Directness direct, int32_t offset, const void *base) {
      auto type = Node::Kind::TypeSymbolicReference;
      if (kind == SymbolicReferenceKind::ObjectiveCProtocol) type = Node::Kind::ProtocolSymbolicReference;
      else if (kind != SymbolicReferenceKind::Context) return NodePointer(nullptr);
      else {
        auto address = (const char *)base + offset;
        auto context = direct == Directness::Direct ? (const ContextDescriptor *)address : *(const ContextDescriptor *const *)address;
        if (context && context->getKind() == ContextDescriptorKind::Protocol) type = Node::Kind::ProtocolSymbolicReference;
        if (context && context->getKind() == ContextDescriptorKind::OpaqueType) type = Node::Kind::OpaqueTypeDescriptorSymbolicReference;
      }
      NodePointer node = createNode(type, (Node::IndexType)(uintptr_t)base);
      return type == Node::Kind::TypeSymbolicReference ? createWithChild(Node::Kind::Type, node) : node;
    });
    while (Pos < Text.size() && peekChar()) {
      const size_t at = Pos, before = NodeStack.size();
      NodePointer node = demangleOperator();
      if (!node) return false;
      // Swift 6 sending parameters and results carry a compile-time
      // transfer annotation. Swift 5.9 can represent the underlying
      // function type. Only remove complete, parsed operators, never a
      // substring inside an identifier or a symbolic reference.
      if (Pos == at + 2 && Text[at] == 'Y' &&
          ((Text[at+1] == 'T' && node->getKind() == Node::Kind::SendingResultFunctionType) ||
           (Text[at+1] == 'u' && node->getKind() == Node::Kind::Type &&
            node->getNumChildren() == 1 && node->getChild(0)->getKind() == Node::Kind::Sending))) {
        if (sending.size() == max) return false;
        sending.push_back(at);
      }
      pushNode(node);
      const size_t after = NodeStack.size();
      starts.resize(after);
      for (size_t i = before; i < after; i++) starts[i] = {at, i > before};
      if (node->getKind() != Node::Kind::PackProtocolConformance) continue;
      if (count == max || starts[after - 1].inside) return false;
      begin[count] = starts[after - 1].at; end[count++] = Pos - 2;
    }
    return NodeStack.size() == 1;
  }
};

} // namespace

extern "C" __attribute__((visibility("default")))      // to compat.c: the library does not export it
unsigned encore_pack_conformances(const char *name, size_t length, unsigned max, size_t *begin, size_t *end,
                                   size_t *sending, unsigned *annotations) {
  Reader reader; unsigned count = 0;
  *annotations = 0;
  if (!reader.find(StringRef(name, length), max, begin, end, count)) return 0;
  for (size_t pos : reader.sending) sending[(*annotations)++] = pos;
  return count;
}
