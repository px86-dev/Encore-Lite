#pragma once
// Private to Encore's iOS 16 Surge 4066 packet tunnel compatibility path.
// No replacement socket, bind, connect, setsockopt, route change or receive
// path. XNU builds the IP/UDP headers and computes the checksum as usual.
#include <arpa/inet.h>
#include <dlfcn.h>
#include <errno.h>
#include <net/if.h>
#include <netinet/in.h>
#include <os/log.h>
#include <stdbool.h>
#include <stdint.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/uio.h>
#include <unistd.h>

enum { NE2_SIZE = 148, NE2_AF41 = 0x88 };
#ifdef ENCORE_NE2_HOST_TEST
static uint16_t ne2Port; // Ephemeral loopback receiver only in host tests.
#else
static const uint16_t ne2Port = 51820;
#endif

// Darwin LP64 sendmsg_x uses the msghdr fields followed by msg_datalen.
// Only handle a single entry, and return the datagram count for that API.
typedef struct { struct msghdr header; size_t datalen; } NE2Message;
_Static_assert(sizeof(struct msghdr) == 48 && sizeof(NE2Message) == 56, "Darwin LP64");
typedef ssize_t (*NE2Batch)(int, const NE2Message *, unsigned, int);
static NE2Batch ne2SystemBatch;
enum NE2Source { NE2_SEND=1, NE2_TO=2, NE2_MSG=4, NE2_BATCH=8 };
enum NE2Mode { NE2_KEEP, NE2_PLAIN, NE2_SINGLE, NE2_NEUTRAL, NE2_UNSUPPORTED };
// Keep the NE2 diagnostic numbers stable. A single atomic snapshot prevents
// a mixture of the old cellular and new Wi-Fi path during a handover.
enum NE2Path { NE2_UNKNOWN, NE2_DEFAULT_CELL, NE2_BOUND_CELL, NE2_OTHER,
               NE3_DEFAULT_WIFI, NE3_BOUND_WIFI };
static _Atomic unsigned ne2Mask, ne2Reports;
static _Atomic unsigned ne3DefaultPath;

static void ne2SetPath(bool satisfied, bool wifi, bool cell) {
    ne3DefaultPath = (!satisfied || wifi == cell) ? NE2_UNKNOWN :
                     (cell ? NE2_DEFAULT_CELL : NE3_DEFAULT_WIFI);
}

static bool ne2CellInterface(const char *name) {
    if (!name || strncmp(name, "pdp_ip", 6) || !name[6]) return false;
    for (name += 6; *name; ++name) if (*name < '0' || *name > '9') return false;
    return true;
}

static enum NE2Path ne3BoundRoute(const char *name) {
    if (!name || !*name) return NE2_UNKNOWN;
    if (ne2CellInterface(name)) return NE2_BOUND_CELL;
    // The iPhone reports en0 for Wi-Fi. Do not generalize to en*, bridges,
    // AWDL, or the packet tunnel itself. Binding takes precedence.
    return !strcmp(name, "en0") ? NE3_BOUND_WIFI : NE2_OTHER;
}

static enum NE2Path ne2Route(int fd) {
    unsigned index = 0;
    socklen_t n = sizeof(index);
    if (getsockopt(fd, IPPROTO_IP, IP_BOUND_IF, &index, &n) || n != sizeof(index)) return NE2_UNKNOWN;
    if (!index) return (enum NE2Path)ne3DefaultPath;
    char name[IF_NAMESIZE];
    return ne3BoundRoute(if_indextoname(index, name));
}

static bool ne2Target(int fd, const struct msghdr *m) {
    if (!m->msg_iov || m->msg_iovlen < 1 || m->msg_iovlen > 8) return false;
    size_t left = NE2_SIZE;
    for (int i=0; i<m->msg_iovlen; ++i) {
        const struct iovec *v = &m->msg_iov[i];
        if (v->iov_len > left || (v->iov_len && !v->iov_base)) return false;
        left -= v->iov_len;
    }
    if (left) return false;
    struct sockaddr_in peer = {0};
    if (m->msg_name) {
        if (m->msg_namelen != sizeof(peer)) return false;
        memcpy(&peer, m->msg_name, sizeof(peer));
    } else {
        socklen_t n = sizeof(peer);
        if (m->msg_namelen || getpeername(fd, (struct sockaddr *)&peer, &n) || n != sizeof(peer)) return false;
    }
    if (peer.sin_family != AF_INET || peer.sin_port != htons(ne2Port)) return false;
    int type = 0;
    socklen_t n = sizeof(type);
    if (getsockopt(fd, SOL_SOCKET, SO_TYPE, &type, &n) || n != sizeof(type) || type != SOCK_DGRAM)
        return false;
    // Check only the public WireGuard initiation type and reserved bytes.
    // Never log the buffer, client identity, endpoint, interface name or fd.
    static const unsigned char tag[] = {1,0,0,0};
    size_t seen = 0;
    for (int i=0; i<m->msg_iovlen && seen<sizeof(tag); ++i) {
        size_t len = m->msg_iov[i].iov_len;
        if (len > sizeof(tag)-seen) len = sizeof(tag)-seen;
        if (len && memcmp(m->msg_iov[i].iov_base, tag+seen, len)) return false;
        seen += len;
    }
    return seen == sizeof(tag);
}

// Accept only an absent control or a single well-formed IP_TOS value.
// In particular, never discard IP_PKTINFO, a source address or other QoS.
static bool ne2TOS(const struct msghdr *m, int *tos) {
    if (!m->msg_controllen) return true;
    struct cmsghdr h;
    if (!m->msg_control || m->msg_controllen < sizeof(h) ||
        m->msg_controllen > CMSG_SPACE(sizeof(int))) return false;
    memcpy(&h, m->msg_control, sizeof(h));
    if (h.cmsg_level != IPPROTO_IP || h.cmsg_type != IP_TOS ||
        h.cmsg_len > m->msg_controllen || h.cmsg_len < CMSG_LEN(0)) return false;
    size_t len = h.cmsg_len - CMSG_LEN(0);
    if ((len != 1 && len != sizeof(int)) ||
        (m->msg_controllen != h.cmsg_len && m->msg_controllen != CMSG_SPACE(len))) return false;
    *tos = 0;
    memcpy(tos, (const unsigned char *)m->msg_control+CMSG_LEN(0), len);
    return *tos >= 0 && *tos <= 255;
}

static ssize_t ne2Original(int fd, const struct msghdr *m, int flags, enum NE2Source src) {
    switch (src) {
        case NE2_SEND: return send(fd, m->msg_iov->iov_base, m->msg_iov->iov_len, flags);
        case NE2_TO: return sendto(fd, m->msg_iov->iov_base, m->msg_iov->iov_len, flags,
                                   m->msg_name, m->msg_namelen);
        case NE2_MSG: return sendmsg(fd, m, flags);
        case NE2_BATCH: return ne2SystemBatch(fd, (const NE2Message *)m, 1, flags);
    }
    __builtin_unreachable();
}

static void ne2Note(enum NE2Source src, enum NE2Path route, enum NE2Mode mode,
                    int marked, ssize_t result, int error) {
    if (ne2Reports >= 24 || ne2Reports++ >= 24) return;
    os_log(OS_LOG_DEFAULT, "EncoreSurgeNE3 src=%{public}u path=%{public}u mode=%{public}u af41=%{public}d result=%{public}ld err=%{public}d",
           (unsigned)src, (unsigned)route, (unsigned)mode, marked, (long)result, error);
}

static ssize_t ne2Submit(int fd, const struct msghdr *m, int flags, enum NE2Source src) {
    int saved = errno;
    if (!ne2Target(fd, m)) {
        errno = saved;
        return ne2Original(fd, m, flags, src);
    }
    enum NE2Path route = ne2Route(fd);
    enum NE2Mode mode = NE2_KEEP;
    int tos = 0, marked = -1;
    socklen_t n = sizeof(tos);
    bool use = (route == NE2_DEFAULT_CELL || route == NE2_BOUND_CELL ||
                route == NE3_DEFAULT_WIFI || route == NE3_BOUND_WIFI) &&
        !(flags & ~MSG_DONTWAIT) && !m->msg_flags &&
        !getsockopt(fd, IPPROTO_IP, IP_TOS, &tos, &n) && n == sizeof(tos);
    int effective = tos;
    use = use && ne2TOS(m, &effective);
    if (use) {
        marked = (effective & 0xfc) == NE2_AF41;
        use = marked || effective == 0;
    }
    ssize_t result;
    if (use) {
        // Make exactly one ordinary Darwin datagram out of the same bytes.
        // A per-message override avoids racing on the shared socket's TOS.
        _Alignas(16) unsigned char packet[NE2_SIZE];
        size_t pos = 0;
        for (int i=0; i<m->msg_iovlen; ++i) {
            size_t len = m->msg_iov[i].iov_len;
            if (len) memcpy(packet+pos, m->msg_iov[i].iov_base, len);
            pos += len;
        }
        struct iovec vec = {packet, sizeof(packet)};
        struct msghdr single = {.msg_name=m->msg_name, .msg_namelen=m->msg_namelen,
                                .msg_iov=&vec, .msg_iovlen=1};
        union { struct cmsghdr alignment; unsigned char bytes[CMSG_SPACE(sizeof(int))]; } control = {0};
        int neutral = effective & 3; // Preserve both ECN bits.
        if (tos != neutral) {
            single.msg_control = control.bytes;
            single.msg_controllen = sizeof(control.bytes);
            struct cmsghdr *c = CMSG_FIRSTHDR(&single);
            c->cmsg_len = CMSG_LEN(sizeof(neutral));
            c->cmsg_level = IPPROTO_IP;
            c->cmsg_type = IP_TOS;
            memcpy(CMSG_DATA(c), &neutral, sizeof(neutral));
        }
        errno = saved;
        if (single.msg_control || src == NE2_TO || src == NE2_SEND) {
            mode = single.msg_control ? NE2_NEUTRAL : NE2_SINGLE;
            result = sendmsg(fd, &single, flags);
        } else {
            mode = NE2_PLAIN;
            result = m->msg_name ? sendto(fd, packet, sizeof(packet), flags, m->msg_name, m->msg_namelen)
                                 : send(fd, packet, sizeof(packet), flags);
        }
        // Never retry an accepted send, EPIPE, or an ambiguous failure.
        if (result < 0 && single.msg_control && (errno == EINVAL || errno == ENOPROTOOPT)) {
            mode = NE2_UNSUPPORTED;
            errno = saved;
            result = ne2Original(fd, m, flags, src);
        } else if (result == NE2_SIZE && src == NE2_BATCH) {
            result = 1;
        }
    } else {
        errno = saved;
        result = ne2Original(fd, m, flags, src);
    }
    int error = result < 0 ? errno : 0;
    ne2Note(src, route, mode, marked, result, error);
    errno = result < 0 ? error : saved;
    return result;
}

static ssize_t ne2Send(int fd, const void *p, size_t n, int flags) {
    if (n != NE2_SIZE || !p) return send(fd, p, n, flags);
    struct iovec v = {(void *)p, n};
    struct msghdr m = {.msg_iov=&v, .msg_iovlen=1};
    return ne2Submit(fd, &m, flags, NE2_SEND);
}
static ssize_t ne2SendTo(int fd, const void *p, size_t n, int flags, const struct sockaddr *a, socklen_t len) {
    if (n != NE2_SIZE || !p) return sendto(fd, p, n, flags, a, len);
    struct iovec v = {(void *)p, n};
    struct msghdr m = {.msg_name=(void *)a, .msg_namelen=len, .msg_iov=&v, .msg_iovlen=1};
    return ne2Submit(fd, &m, flags, NE2_TO);
}
static ssize_t ne2SendMsg(int fd, const struct msghdr *m, int flags) {
    return m ? ne2Submit(fd, m, flags, NE2_MSG) : sendmsg(fd, m, flags);
}
static ssize_t ne2SendBatch(int fd, const NE2Message *batch, unsigned count, int flags) {
    if (!batch || count != 1) return ne2SystemBatch(fd, batch, count, flags);
    return ne2Submit(fd, &batch->header, flags, NE2_BATCH);
}

// Called only for the exact NE executable's direct libSystem references.
// Skip already customized pointers. No changes to page permissions.
__attribute__((visibility("hidden")))
void encoreSurgeNE2ClientSend(const char *name, uintptr_t *slot) {
    uintptr_t original, adapter;
    unsigned bit;
    if (!strcmp(name, "_send")) {
        original = (uintptr_t)send; adapter = (uintptr_t)ne2Send; bit = NE2_SEND;
    } else if (!strcmp(name, "_sendto")) {
        original = (uintptr_t)sendto; adapter = (uintptr_t)ne2SendTo; bit = NE2_TO;
    } else if (!strcmp(name, "_sendmsg")) {
        original = (uintptr_t)sendmsg; adapter = (uintptr_t)ne2SendMsg; bit = NE2_MSG;
    } else if (!strcmp(name, "_sendmsg_x")) {
        if (!ne2SystemBatch) ne2SystemBatch = (NE2Batch)dlsym(RTLD_DEFAULT, "sendmsg_x");
        if (!ne2SystemBatch) return;
        original = (uintptr_t)ne2SystemBatch; adapter = (uintptr_t)ne2SendBatch; bit = NE2_BATCH;
    } else return;
    if (__atomic_compare_exchange_n(slot, &original, adapter, false, __ATOMIC_RELEASE, __ATOMIC_RELAXED))
        ne2Mask |= bit;
}
