#pragma once
#include <algorithm>
#include <arpa/inet.h>
#include <cerrno>
#include <cstdint>
#include <cstring>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>
#include <vector>
#ifdef __APPLE__
#include <CommonCrypto/CommonDigest.h>
#else
#include <openssl/sha.h>
#endif

namespace encore {

inline bool readAt(int descriptor, uint64_t offset, void *buffer, size_t length) {
    auto *bytes = static_cast<uint8_t *>(buffer);
    while (length) {
        ssize_t count = pread(descriptor, bytes, length, (off_t)offset);
        if (count < 0 && errno == EINTR) continue;
        if (count <= 0) return false;
        bytes += count; offset += count; length -= count;
    }
    return true;
}

inline bool signedPagesMatch(int descriptor, uint64_t base, uint64_t size, uint64_t limit) {
    uint32_t fields[11];
    if (size < sizeof fields || !readAt(descriptor, base, fields, sizeof fields)) return false;
    for (auto &field : fields) field = ntohl(field);
    const uint32_t version = fields[2], flags = fields[3], hashes = fields[4], special = fields[6], pages = fields[7];
    const uint32_t width = fields[9] >> 24, algorithm = (fields[9] >> 16) & 255, shift = fields[9] & 255;
    if (fields[0] != 0xfade0c02 || fields[1] != size || !(flags & 2) || fields[8] != limit || !limit) return false;
    if (version < 0x20001 || version > 0x20600 || shift < 12 || shift > 16) return false;
    const uint64_t minimum = version >= 0x20600 ? 108 : version >= 0x20500 ? 96 : version >= 0x20400 ? 88 :
                             version >= 0x20300 ? 64 : version >= 0x20200 ? 52 : version >= 0x20100 ? 48 : 44;
    if (size < minimum || hashes < minimum + uint64_t(special) * width || hashes + uint64_t(pages) * width > size) return false;
    uint32_t extra[5] = {};
    if (version >= 0x20100 && (!readAt(descriptor, base + 44, extra, version >= 0x20300 ? 20 : 4) ||
                               extra[0] || extra[3] || extra[4])) return false;
    const uint32_t lengths[] = {0, 20, 32, 20, 48};
    if (!algorithm || algorithm > 4 || width != lengths[algorithm]) return false;
    const uint64_t pageSize = 1ULL << shift;
    if (pages != (limit + pageSize - 1) / pageSize) return false;
    std::vector<uint8_t> page(pageSize);
    for (uint64_t index = 0; index < pages; index++) {
        uint8_t expected[48], actual[48];
        const uint64_t offset = index * pageSize;
        const uint32_t count = (uint32_t)std::min(pageSize, limit - offset);
        if (!readAt(descriptor, offset, page.data(), count) || !readAt(descriptor, base + hashes + index * width, expected, width)) return false;
#ifdef __APPLE__
        if (algorithm == 1) CC_SHA1(page.data(), count, actual);
        else if (algorithm == 4) CC_SHA384(page.data(), count, actual);
        else CC_SHA256(page.data(), count, actual);
#else
        if (algorithm == 1) SHA1(page.data(), count, actual);
        else if (algorithm == 4) SHA384(page.data(), count, actual);
        else SHA256(page.data(), count, actual);
#endif
        if (memcmp(expected, actual, width)) return false;
    }
    return true;
}

inline bool signedPagesMatch(int descriptor) {
    struct stat status;
    uint32_t header[8];
    if (fstat(descriptor, &status) || !S_ISREG(status.st_mode) || status.st_size < 32 ||
        !readAt(descriptor, 0, header, sizeof header) || header[0] != 0xfeedfacf) return false;
    const uint64_t end = 32ULL + header[5];
    if (end > uint64_t(status.st_size) || header[5] > (16 << 20) || header[4] > header[5] / 8) return false;
    uint64_t at = 32, signature = 0, capacity = 0;
    for (uint32_t index = 0; index < header[4]; index++) {
        uint32_t command[2];
        if (at + 8 > end || !readAt(descriptor, at, command, sizeof command) || command[1] < 8 || at + command[1] > end) return false;
        if (command[0] == 0x1d) {
            uint32_t data[2];
            if (signature || command[1] != 16 || !readAt(descriptor, at + 8, data, sizeof data)) return false;
            signature = data[0]; capacity = data[1];
            if (signature < end || capacity < 12 || signature + capacity != uint64_t(status.st_size)) return false;
        }
        at += command[1];
    }
    uint32_t super[3];
    if (at != end || !signature || !readAt(descriptor, signature, super, sizeof super) || ntohl(super[0]) != 0xfade0cc0) return false;
    const uint64_t length = ntohl(super[1]), count = ntohl(super[2]);
    if (count > 64 || length > capacity || length < 12 + 8 * count) return false;
    uint32_t seen = 0;
    for (uint64_t index = 0; index < count; index++) {
        uint32_t slot[2], blob[2];
        if (!readAt(descriptor, signature + 12 + 8 * index, slot, sizeof slot)) return false;
        const uint32_t type = ntohl(slot[0]);
        const uint64_t start = ntohl(slot[1]);
        if (start < 12 + 8 * count || start + 8 > length || !readAt(descriptor, signature + start, blob, sizeof blob)) return false;
        const uint64_t size = ntohl(blob[1]);
        if (size < 8 || start + size > length) return false;
        if (type && (type < 0x1000 || type >= 0x1005)) continue;
        const uint32_t bit = type ? 2u << (type - 0x1000) : 1u;
        if ((seen & bit) || !signedPagesMatch(descriptor, signature + start, size, signature)) return false;
        seen |= bit;
    }
    return seen & 1;
}

inline bool signedPagesMatch(const char *path) {
    int descriptor = open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC);
    if (descriptor < 0) return false;
    bool valid = signedPagesMatch(descriptor);
    close(descriptor);
    return valid;
}

}
