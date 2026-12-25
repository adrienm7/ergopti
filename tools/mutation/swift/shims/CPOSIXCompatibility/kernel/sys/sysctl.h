/* tools/mutation/swift/shims/CPOSIXCompatibility/kernel/sys/sysctl.h
 *
 * The one name the launcher's C reads: kern.maxproc, how many processes the system
 * can hold. */
#ifndef ERGOPTI_LINUX_SYS_SYSCTL_H
#define ERGOPTI_LINUX_SYS_SYSCTL_H

#include <stddef.h>

int sysctlbyname(const char *name, void *value, size_t *size, void *replacement, size_t replacement_size);

#endif
