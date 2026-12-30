/* tools/mutation/swift/shims/CPOSIXCompatibility/kernel/libproc.h
 *
 * The libproc calls the launcher's C asks about processes, answered by
 * the Linux kernel through /proc. A process seen here has the state, the parent,
 * the group and the birth the kernel gives it; a zombie is seen too, as macOS shows
 * it when the argument is 1. */
#ifndef ERGOPTI_LINUX_LIBPROC_H
#define ERGOPTI_LINUX_LIBPROC_H

#include <stdint.h>
#include <sys/proc_info.h>
#include <sys/types.h>

#define PROC_PIDTBSDINFO 3
#define PROC_PGRP_ONLY 2

/* The fields of macOS's structure the launcher reads, under its names. */
struct proc_bsdinfo {
	uint32_t pbi_status;
	uint32_t pbi_pid;
	uint32_t pbi_ppid;
	uid_t pbi_uid;
	uid_t pbi_ruid;
	uint32_t pbi_pgid;
	uint64_t pbi_start_tvsec;
	uint64_t pbi_start_tvusec;
};

int proc_pidinfo(int identifier, int flavor, uint64_t argument, void *buffer, int size);
int proc_pidfdinfo(int identifier, int descriptor, int flavor, void *buffer, int size);
int proc_pidpath(int identifier, void *buffer, uint32_t size);
int proc_listpids(uint32_t type, uint32_t group, void *buffer, int size);
int proc_listallpids(void *buffer, int size);

#endif
