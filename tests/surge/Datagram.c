// Loopback only. The production port is never opened or probed here.
#include <arpa/inet.h>
#include <assert.h>
#include <errno.h>
#include <net/if.h>
#include <netinet/in.h>
#include <poll.h>
#include <os/log.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/uio.h>
#include <unistd.h>

static unsigned calls, faults;
static ssize_t checkedMsg(int fd, const struct msghdr *m, int flags) {
    ++calls;
    if (faults) { errno = faults; return -1; }
    return sendmsg(fd, m, flags);
}
// The real socket never leaves loopback. Only substitute the interface
// label seen by the route predicate for the explicit-binding fixtures.
static const char *fixtureName;
static char *fixtureInterface(unsigned index, char *name) {
    if (!fixtureName) return if_indextoname(index, name);
    assert(index == if_nametoindex("lo0"));
    assert(strlen(fixtureName) < IF_NAMESIZE);
    memcpy(name, fixtureName, strlen(fixtureName)+1);
    return name;
}
#define if_indextoname fixtureInterface
#define sendmsg checkedMsg
#define ENCORE_NE2_HOST_TEST 1
#include "../../shims/mobile/surge/UDPTransport.h"
#undef sendmsg
#undef if_indextoname

static int receiver;
static unsigned char packet[NE2_SIZE];
static ssize_t batchPassthrough(int fd, const NE2Message *batch, unsigned count, int flags) {
    assert(fd == -1 && batch && count == 2 && flags == MSG_DONTWAIT);
    errno = ENOBUFS;
    return -1;
}
static void expect(size_t bytes, int tos) {
    unsigned char actual[256];
    struct iovec v = {actual, sizeof(actual)};
    union {struct cmsghdr align; unsigned char data[128];} c;
    struct msghdr m = {.msg_iov=&v,.msg_iovlen=1,.msg_control=c.data,.msg_controllen=sizeof(c.data)};
    struct pollfd rd = {.fd=receiver, .events=POLLIN};
    assert(poll(&rd,1,1500)==1);
    assert(recvmsg(receiver, &m, MSG_DONTWAIT) == (ssize_t)bytes);
    assert(!memcmp(actual, packet, bytes));
    int got = -1;
    for (struct cmsghdr *h=CMSG_FIRSTHDR(&m); h; h=CMSG_NXTHDR(&m,h)) {
        if (h->cmsg_level == IPPROTO_IP && h->cmsg_type == IP_RECVTOS)
            got = *CMSG_DATA(h);
    }
    assert(got == tos);
    assert(poll(&rd,1,20)==0);
}

static void runPath(bool wifi);
int main(void) {
    assert(!ne2CellInterface(NULL) && !ne2CellInterface("en0") && !ne2CellInterface("utun5"));
    assert(!ne2CellInterface("pdp_ip") && !ne2CellInterface("pdp_ip2x"));
    assert(ne2CellInterface("pdp_ip0") && ne2CellInterface("pdp_ip11"));
    assert(ne3DefaultPath == NE2_UNKNOWN && !ne2Mask);
    assert(ne3BoundRoute(NULL) == NE2_UNKNOWN && ne3BoundRoute("") == NE2_UNKNOWN);
    assert(ne3BoundRoute("en0") == NE3_BOUND_WIFI);
    assert(ne3BoundRoute("en01") == NE2_OTHER && ne3BoundRoute("en1") == NE2_OTHER);
    assert(ne3BoundRoute("awdl0") == NE2_OTHER && ne3BoundRoute("utun5") == NE2_OTHER);
    assert(ne3BoundRoute("pdp_ip1") == NE2_BOUND_CELL);
    uintptr_t slot = (uintptr_t)send;
    encoreSurgeNE2ClientSend("_recv", &slot);
    encoreSurgeNE2ClientSend("_sendto", &slot);
    assert(!ne2Mask && slot == (uintptr_t)send);
    encoreSurgeNE2ClientSend("_send", &slot);
    assert(ne2Mask == 1 && slot == (uintptr_t)ne2Send);
    slot = (uintptr_t)sendto;
    encoreSurgeNE2ClientSend("_sendto", &slot);
    assert(ne2Mask == 3 && slot == (uintptr_t)ne2SendTo);
    slot = (uintptr_t)checkedMsg;
    encoreSurgeNE2ClientSend("_sendmsg", &slot);
    assert(ne2Mask == 7 && slot == (uintptr_t)ne2SendMsg);
    slot = (uintptr_t)dlsym(RTLD_DEFAULT, "sendmsg_x");
    encoreSurgeNE2ClientSend("_sendmsg_x", &slot);
    assert(ne2Mask == 15 && slot == (uintptr_t)ne2SendBatch);
    puts("PASS exact API and original pointer checks, optional batch API, cellular names");

    runPath(false);
    runPath(true);
}

static void runPath(bool wifi) {
    puts(wifi ? "Simulated iPhone Wi-Fi" : "Simulated iPhone cellular");
    calls = faults = 0;
    receiver = socket(AF_INET, SOCK_DGRAM, 0);
    int s = socket(AF_INET, SOCK_DGRAM, 0);
    int one = 1;
    assert(receiver >= 0 && s >= 0);
    assert(setsockopt(receiver, IPPROTO_IP, IP_RECVTOS, &one, sizeof(one)) == 0);
    struct sockaddr_in peer = {.sin_len=sizeof(peer), .sin_family=AF_INET, .sin_addr.s_addr=htonl(INADDR_LOOPBACK)};
    struct sockaddr *a = (struct sockaddr *)&peer;
    socklen_t len = sizeof(peer);
    assert(bind(receiver, a, len) == 0);
    assert(getsockname(receiver, a, &len) == 0);
    ne2Port = ntohs(peer.sin_port);
    assert(ne2Port);
    packet[0] = 1;
    for (size_t i=4; i<sizeof(packet); ++i) packet[i] = (unsigned char)(i*11);
    int mark = NE2_AF41;
    assert(!setsockopt(s, IPPROTO_IP, IP_TOS, &mark, sizeof(mark)));
    ne2SetPath(true, true, true);
    assert(ne2Route(s) == NE2_UNKNOWN);
    assert(ne2SendTo(s, packet, NE2_SIZE, 0, a, len) == NE2_SIZE);
    expect(NE2_SIZE, mark);
    assert(!calls);
    ne2SetPath(true, false, false);
    assert(ne2Route(s) == NE2_UNKNOWN);
    ne2SetPath(false, wifi, !wifi);
    assert(ne2Route(s) == NE2_UNKNOWN);
    ne2SetPath(true, wifi, !wifi);
    assert(ne2Route(s) == (wifi ? NE3_DEFAULT_WIFI : NE2_DEFAULT_CELL));
    assert(ne2SendTo(s, packet, NE2_SIZE-1, 0, a, len) == NE2_SIZE-1);
    expect(NE2_SIZE-1, mark);
    packet[0] = 2;
    assert(ne2SendTo(s, packet, NE2_SIZE, 0, a, len) == NE2_SIZE);
    expect(NE2_SIZE, mark);
    packet[0] = 1;
    ne2Port ^= 1;
    assert(ne2SendTo(s, packet, NE2_SIZE, 0, a, len) == NE2_SIZE);
    expect(NE2_SIZE, mark);
    ne2Port ^= 1;
    assert(!calls);
    errno = ERANGE;
    assert(ne2SendTo(s, packet, NE2_SIZE, MSG_DONTWAIT, a, len) == NE2_SIZE && errno == ERANGE);
    expect(NE2_SIZE, 0);
    assert(calls == 1);
    assert(connect(s, a, len) == 0);
    assert(ne2Send(s, packet, NE2_SIZE, 0) == NE2_SIZE);
    expect(NE2_SIZE, 0);
    assert(calls == 2);
    assert(send(s,packet,NE2_SIZE,0) == NE2_SIZE);
    expect(NE2_SIZE, mark);
    puts("PASS connected and unconnected UDP, TOS neutral only for target, byte identity and no duplicates");

    faults = EPIPE;
    assert(ne2Send(s, packet, NE2_SIZE, 0) == -1 && errno == EPIPE && calls == 3);
    assert(recv(receiver, packet, NE2_SIZE, MSG_DONTWAIT) == -1 && errno == EAGAIN);
    faults = EINVAL;
    assert(ne2Send(s, packet, NE2_SIZE, 0) == NE2_SIZE && calls == 4);
    expect(NE2_SIZE, mark);
    faults = 0;
    int bound = (int)if_nametoindex("lo0");
    assert(bound > 0 && !setsockopt(s, IPPROTO_IP, IP_BOUND_IF, &bound, sizeof(bound)));
    assert(ne2Route(s) == NE2_OTHER);
    assert(ne2Send(s, packet, NE2_SIZE, 0) == NE2_SIZE);
    expect(NE2_SIZE, mark);
    bound = 0;
    assert(!setsockopt(s, IPPROTO_IP, IP_BOUND_IF, &bound, sizeof(bound)));
    assert(!setsockopt(s, IPPROTO_IP, IP_TOS, &bound, sizeof(bound)));
    puts("PASS EPIPE preserved without replay, unsupported-control fallback, loopback binding");

    struct iovec v[] = {{packet,1},{NULL,0},{packet+1,4},{packet+5,NE2_SIZE-5}};
    struct msghdr m = {.msg_iov=v,.msg_iovlen=4};
    assert(ne2Target(s,&m));
    assert(ne2SendMsg(s, &m, 0) == NE2_SIZE);
    expect(NE2_SIZE, 0);
    assert(calls == 4);
    NE2Message batch[2] = {{m,0},{m,0}};
    assert(ne2SendBatch(s,batch,1,0) == 1);
    expect(NE2_SIZE,0);
    NE2Batch savedBatch = ne2SystemBatch;
    ne2SystemBatch = batchPassthrough;
    assert(ne2SendBatch(-1,batch,2,MSG_DONTWAIT) == -1 && errno == ENOBUFS);
    ne2SystemBatch = savedBatch;
    struct sockaddr_in6 otherFamily = {.sin6_len=sizeof(otherFamily), .sin6_family=AF_INET6};
    struct msghdr excluded = m;
    excluded.msg_name = &otherFamily;
    excluded.msg_namelen = sizeof(otherFamily);
    assert(!ne2Target(s,&excluded));
    excluded = m;
    excluded.msg_iovlen = -1;
    assert(!ne2Target(s,&excluded));
    excluded.msg_iovlen = 9;
    assert(!ne2Target(s,&excluded));
    puts("PASS multi-packet passthrough, IPv6 and malformed vectors excluded");
    union {struct cmsghdr align; unsigned char data[CMSG_SPACE(sizeof(int))];} control = {0};
    m.msg_control = control.data;
    m.msg_controllen = sizeof(control.data);
    struct cmsghdr *h = CMSG_FIRSTHDR(&m);
    h->cmsg_level = IPPROTO_IP;
    h->cmsg_type = IP_TOS;
    h->cmsg_len = CMSG_LEN(sizeof(int));
    memcpy(CMSG_DATA(h), &mark, sizeof(mark));
    assert(ne2SendMsg(s,&m,0) == NE2_SIZE);
    expect(NE2_SIZE,0);
    int ecn = mark | 2;
    memcpy(CMSG_DATA(h), &ecn, sizeof(ecn));
    assert(ne2SendMsg(s,&m,0) == NE2_SIZE);
    expect(NE2_SIZE,2);
    int other = 0x20;
    memcpy(CMSG_DATA(h), &other, sizeof(other));
    assert(ne2SendMsg(s,&m,0) == NE2_SIZE);
    expect(NE2_SIZE,other);
    h->cmsg_type = IP_PKTINFO;
    assert(!ne2TOS(&m,&mark));
    h->cmsg_len = 0;
    assert(!ne2TOS(&m,&mark));
    v[0].iov_len = SIZE_MAX;
    assert(!ne2Target(s,&m));
    v[0].iov_len = 1;
    puts("PASS split vectors, sendmsg_x count, ECN bits, other DSCP, excluded controls and overflow");
    // A bound mobile interface takes priority over a different default.
    mark = NE2_AF41;
    assert(!setsockopt(s, IPPROTO_IP, IP_TOS, &mark, sizeof(mark)));
    bound = (int)if_nametoindex("lo0");
    assert(!setsockopt(s, IPPROTO_IP, IP_BOUND_IF, &bound, sizeof(bound)));
    fixtureName = wifi ? "pdp_ip0" : "en0";
    assert(ne2Route(s) == (wifi ? NE2_BOUND_CELL : NE3_BOUND_WIFI));
    assert(ne2Send(s, packet, NE2_SIZE, 0) == NE2_SIZE);
    expect(NE2_SIZE, 0);
    fixtureName = "awdl0";
    assert(ne2Send(s, packet, NE2_SIZE, 0) == NE2_SIZE);
    expect(NE2_SIZE, mark);
    fixtureName = NULL;
    bound = 0;
    assert(!setsockopt(s, IPPROTO_IP, IP_BOUND_IF, &bound, sizeof(bound)));
    for (int i=0; i<48; ++i) {
        ne2SetPath(true, i%2, !(i%2));
        assert(ne2Route(s) == (i%2 ? NE3_DEFAULT_WIFI : NE2_DEFAULT_CELL));
        ne2SetPath(false, i%2, !(i%2));
        assert(ne2Route(s) == NE2_UNKNOWN);
    }
    assert(ne2Send(s, packet, NE2_SIZE, 0) == NE2_SIZE);
    expect(NE2_SIZE, mark);
    puts("PASS binding precedence, excluded interface, default-path changes and lost connectivity");
    ne2Reports = 0;
    for (unsigned i=0;i<42;++i) ne2Note(NE2_TO,NE2_DEFAULT_CELL,NE2_SINGLE,0,NE2_SIZE,0);
    assert(ne2Reports==24);
    close(s);
    close(receiver);
    puts("PASS 24-event cap, all local loopback checks");
}
