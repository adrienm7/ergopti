// tools/test/support/darwin_portable/darwin.h
/*
 * MODULE: Darwin Headers for the Portable C Tests
 * DESCRIPTION:
 * The declarations of macOS the launcher's C sources read and a Linux host has
 * not: process facts, kernel events, peer credentials. The fields keep Apple's
 * names, the constants Apple's values; the layouts are only what the sources
 * read. No function is defined here: a test answers for the kernel, so what a
 * real macOS answers stays on the list of hardware checks.
 */
#ifndef ERGOPTI_PORTABLE_DARWIN_H
#define ERGOPTI_PORTABLE_DARWIN_H

#include <netinet/in.h>
#include <stdint.h>
#include <sys/socket.h>
#include <sys/types.h>
#include <time.h>

/* sys/event.h */
struct kevent {
	uintptr_t ident;
	int16_t filter;
	uint16_t flags;
	uint32_t fflags;
	intptr_t data;
	void *udata;
};
#define EVFILT_PROC (-5)
#define EV_ADD 0x0001
#define EV_ENABLE 0x0004
#define EV_ONESHOT 0x0010
#define EV_ERROR 0x4000
#define NOTE_EXIT 0x80000000u
#define NOTE_EXITSTATUS 0x04000000u
#define NOTE_PDATAMASK 0x000fffffu
#define EV_SET(target, a, b, c, d, e, f) do { \
	struct kevent *event_ = (target); \
	event_->ident = (a); event_->filter = (b); event_->flags = (c); \
	event_->fflags = (d); event_->data = (e); event_->udata = (f); } while (0)
int kqueue(void);
int kevent(int queue, const struct kevent *changes, int change_count, struct kevent *events,
	int event_count, const struct timespec *timeout);

/* sys/proc.h */
#define SSTOP 4
#define SZOMB 5

/* sys/proc_info.h */
#define PROC_PGRP_ONLY 2
#define PROC_PIDLISTFDS 1
#define PROC_PIDTBSDINFO 3
#define PROC_PIDREGIONPATHINFO 8
#define PROC_PIDFDSOCKETINFO 3
#define PROC_PIDPATHINFO_MAXSIZE 4096
#define PROX_FDTYPE_SOCKET 2
#define SOCKINFO_TCP 2
#define TSI_S_ESTABLISHED 4
#define INI_IPV4 0x1
struct proc_bsdinfo {
	uint32_t pbi_status, pbi_pid, pbi_ppid;
	uid_t pbi_uid, pbi_ruid;
	uint32_t pbi_pgid;
	uint64_t pbi_start_tvsec, pbi_start_tvusec;
};
struct proc_fdinfo { int32_t proc_fd; uint32_t proc_fdtype; };
struct vinfo_stat { uint32_t vst_dev; uint16_t vst_mode; uint64_t vst_ino; uid_t vst_uid; };
struct proc_regioninfo { uint32_t pri_protection; uint64_t pri_address, pri_size; };
struct proc_regionwithpathinfo {
	struct proc_regioninfo prp_prinfo;
	struct { struct { struct vinfo_stat vi_stat; } vip_vi; } prp_vip;
};
struct in_sockinfo {
	int insi_fport, insi_lport;
	uint8_t insi_vflag;
	union { struct { struct in_addr i46a_addr4; } ina_46; } insi_faddr, insi_laddr;
};
struct tcp_sockinfo { struct in_sockinfo tcpsi_ini; int tcpsi_state; };
struct socket_info {
	uint64_t soi_so;
	int soi_type, soi_protocol, soi_family, soi_kind;
	union { struct tcp_sockinfo pri_tcp; } soi_proto;
};
struct socket_fdinfo { struct socket_info psi; };

/* libproc.h */
int proc_listallpids(void *buffer, int size);
int proc_listpids(uint32_t type, uint32_t info, void *buffer, int size);
int proc_pidinfo(int pid, int flavor, uint64_t arg, void *buffer, int size);
int proc_pidfdinfo(int pid, int descriptor, int flavor, void *buffer, int size);
int proc_pidpath(int pid, void *buffer, uint32_t size);

/* mach/vm_prot.h */
#define VM_PROT_EXECUTE 4

/* sys/sysctl.h */
int sysctlbyname(const char *name, void *old, size_t *old_size, void *value, size_t size);

/* sys/un.h: the name is preceded by its length. */
struct sockaddr_un { unsigned char sun_len; unsigned char sun_family; char sun_path[104]; };
#define SOL_LOCAL 0
#define LOCAL_PEERPID 2
int getpeereid(int descriptor, uid_t *user, gid_t *group);

/* spawn.h */
#define POSIX_SPAWN_START_SUSPENDED 0x0080
#define POSIX_SPAWN_CLOEXEC_DEFAULT 0x4000

/* sys/stat.h */
#define st_mtimespec st_mtim
#define st_ctimespec st_ctim

#endif
