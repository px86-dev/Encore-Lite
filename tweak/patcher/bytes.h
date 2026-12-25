// The content of a file. TikTok's largest program has 1 GB, and rewriting it takes a few copies: more memory than iOS lets a process have.
// So a large block is a mapped file without a name. Memory that belongs to a file does not count, and iOS writes it out when it is short.
#pragma once
#include <cstdint>
#include <cstdlib>
#include <new>
#include <string>
#include <vector>
#include <sys/mman.h>
#include <unistd.h>

inline constexpr size_t kLargeBlock = 32 << 20;

inline void *encore_map_block(size_t size) {
    std::string path = "/private/var/tmp/encore-patch-block.XXXXXX";
    int fd = mkstemp(path.data());
    if (fd < 0) return nullptr;
    unlink(path.c_str());
    void *block = ftruncate(fd, (off_t)size) ? MAP_FAILED : mmap(nullptr, size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    close(fd);
    return block == MAP_FAILED ? nullptr : block;
}

template <class T> struct BlockAllocator {
    using value_type = T;
    BlockAllocator() = default;
    template <class U> BlockAllocator(const BlockAllocator<U> &) {}
    T *allocate(size_t count) {
        const size_t size = count * sizeof(T);
        // The kind of block follows from its size, so there is no falling back to ordinary memory.
        void *block = size >= kLargeBlock ? encore_map_block(size) : ::operator new(size);
        if (!block) throw std::bad_alloc();
        return (T *)block;
    }
    void deallocate(T *block, size_t count) {
        const size_t size = count * sizeof(T);
        if (size >= kLargeBlock) munmap(block, size); else ::operator delete(block);
    }
    template <class U> bool operator==(const BlockAllocator<U> &) const { return true; }
    template <class U> bool operator!=(const BlockAllocator<U> &) const { return false; }
};

using Bytes = std::vector<uint8_t, BlockAllocator<uint8_t>>;
