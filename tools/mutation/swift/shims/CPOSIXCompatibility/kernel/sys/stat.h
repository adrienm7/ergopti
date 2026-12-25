/* tools/mutation/swift/shims/CPOSIXCompatibility/kernel/sys/stat.h
 *
 * Glibc's structure, with the names macOS gives its times. */
#ifndef ERGOPTI_LINUX_SYS_STAT_H
#define ERGOPTI_LINUX_SYS_STAT_H

#include_next <sys/stat.h>

#define st_mtimespec st_mtim
#define st_ctimespec st_ctim

#endif
