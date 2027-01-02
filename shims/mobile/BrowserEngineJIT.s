// BrowserEngineCore's JIT restrict implementations are preserve_all: the
// inline caller may clobber x0-x8, x16 and x17, and the implementation itself
// must leave every register as it was. iOS 16 has no thread write-protect
// toggle, and a jailbroken process with run-unsigned-code can keep JIT pages
// writable, so each call returns at once and leaves page permissions unchanged.
    .text
    .p2align 2
    .globl _be_memory_inline_jit_restrict_rwx_to_rw_with_witness_impl
_be_memory_inline_jit_restrict_rwx_to_rw_with_witness_impl:
    ret

    .p2align 2
    .globl _be_memory_inline_jit_restrict_rwx_to_rx_with_witness_impl
_be_memory_inline_jit_restrict_rwx_to_rx_with_witness_impl:
    ret
