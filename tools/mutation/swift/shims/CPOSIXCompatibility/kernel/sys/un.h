/* tools/mutation/swift/shims/CPOSIXCompatibility/kernel/sys/un.h
 *
 * Who holds the other end of a local connection, asked as on macOS and answered by
 * the Linux kernel (LinuxReport.c). */
#ifndef ERGOPTI_LINUX_SYS_UN_H
#define ERGOPTI_LINUX_SYS_UN_H

#include_next <sys/un.h>

#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/types.h>

// The length a Mac keeps in the address itself: here in the last byte of the path, which no
// address of the launcher reaches, so that bind is given the same one.
#define sun_len sun_path[sizeof(((struct sockaddr_un *)0)->sun_path) - 1]

#define SOL_LOCAL 0
#define LOCAL_PEERPID 2

int getpeereid(int descriptor, uid_t *user, gid_t *group);
int ergopti_local_getsockopt(int descriptor, int level, int name, void *value, socklen_t *size);
#define getsockopt ergopti_local_getsockopt

// The shared temporary folder belongs to the administrator on a Mac; in the cage of a test it
// belongs to the user, the only one there. Every other answer is the kernel's.
int ergopti_shared_folder_fstat(int descriptor, struct stat *facts);
#define fstat ergopti_shared_folder_fstat

#endif
