#include "SocketGuard.h"
#include <sys/socket.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>

// A local control channel. Each message carries one tag and at most one
// duplicated descriptor. The receiver is only allowed to shut it down.
union control { struct cmsghdr align; unsigned char bytes[CMSG_SPACE(sizeof(int))]; };

int sg_send_fd(int channel, uint8_t slot, int payload) {
    union control storage = {0};
    struct iovec io = { .iov_base = &slot, .iov_len = sizeof(slot) };
    struct msghdr msg = { .msg_iov = &io, .msg_iovlen = 1,
        .msg_control = storage.bytes, .msg_controllen = sizeof(storage.bytes) };
    struct cmsghdr *c = CMSG_FIRSTHDR(&msg);
    if (!c) return 0;
    c->cmsg_level = SOL_SOCKET;
    c->cmsg_type = SCM_RIGHTS;
    c->cmsg_len = CMSG_LEN(sizeof(int));
    memcpy(CMSG_DATA(c), &payload, sizeof(payload));
    return sendmsg(channel, &msg, MSG_DONTWAIT) == 1;
}

int sg_read_message(int channel, uint8_t *kind, int *payload) {
    union control storage = {0};
    struct iovec io = { .iov_base = kind, .iov_len = sizeof(*kind) };
    struct msghdr msg = { .msg_iov = &io, .msg_iovlen = 1,
        .msg_control = storage.bytes, .msg_controllen = sizeof(storage.bytes) };
    *payload = -1;
    if (recvmsg(channel, &msg, 0) != 1 || (msg.msg_flags & MSG_CTRUNC)) return 0;
    struct cmsghdr *c = CMSG_FIRSTHDR(&msg);
    if (!c) return 1;
    if (c->cmsg_level != SOL_SOCKET || c->cmsg_type != SCM_RIGHTS ||
        c->cmsg_len != CMSG_LEN(sizeof(int))) return 0;
    memcpy(payload, CMSG_DATA(c), sizeof(*payload));
    if (fcntl(*payload, F_SETFD, FD_CLOEXEC) != 0) {
        close(*payload);
        return 0;
    }
    return 1;
}
