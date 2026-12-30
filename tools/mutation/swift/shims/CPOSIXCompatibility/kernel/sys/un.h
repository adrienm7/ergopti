/* tools/mutation/swift/shims/CPOSIXCompatibility/kernel/sys/un.h
 *
 * Who holds the other end of a local connection, asked as on macOS and answered by
 * the Linux kernel (LinuxReport.c). */
#ifndef ERGOPTI_LINUX_SYS_UN_H
#define ERGOPTI_LINUX_SYS_UN_H

#include_next <sys/un.h>

#include <sys/socket.h>
#include <sys/types.h>

#define SOL_LOCAL 0
#define LOCAL_PEERPID 2

int getpeereid(int descriptor, uid_t *user, gid_t *group);
int ergopti_local_getsockopt(int descriptor, int level, int name, void *value, socklen_t *size);
#define getsockopt ergopti_local_getsockopt

#endif
