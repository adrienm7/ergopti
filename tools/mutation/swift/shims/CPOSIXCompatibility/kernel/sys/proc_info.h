/* tools/mutation/swift/shims/CPOSIXCompatibility/kernel/sys/proc_info.h
 *
 * What macOS tells of a process's mapped files and sockets, reduced to the fields
 * the launcher reads and filled from /proc (LinuxProcesses.c). */
#ifndef ERGOPTI_LINUX_SYS_PROC_INFO_H
#define ERGOPTI_LINUX_SYS_PROC_INFO_H

#include <netinet/in.h>
#include <stdint.h>
#include <sys/types.h>

#define PROC_PIDLISTFDS 1
#define PROC_PIDREGIONPATHINFO 8
#define PROC_PIDFDSOCKETINFO 3
#define PROC_PIDPATHINFO_MAXSIZE 4096

#define PROX_FDTYPE_VNODE 1
#define PROX_FDTYPE_SOCKET 2
struct proc_fdinfo {
	int32_t proc_fd;
	uint32_t proc_fdtype;
};

struct vinfo_stat {
	uint32_t vst_dev;
	uint16_t vst_mode;
	uint64_t vst_ino;
	uid_t vst_uid;
};
struct proc_regionwithpathinfo {
	struct {
		uint32_t pri_protection;
		uint64_t pri_address, pri_size;
	} prp_prinfo;
	struct {
		struct { struct vinfo_stat vi_stat; } vip_vi;
	} prp_vip;
};

#define SOCKINFO_TCP 2
#define TSI_S_ESTABLISHED 4
#define INI_IPV4 1
struct in_sockinfo {
	int insi_fport, insi_lport;
	uint8_t insi_vflag;
	struct { struct { struct in_addr i46a_addr4; } ina_46; } insi_faddr, insi_laddr;
};
struct tcp_sockinfo {
	struct in_sockinfo tcpsi_ini;
	int tcpsi_state;
};
struct socket_info {
	uint64_t soi_so;
	int soi_type, soi_protocol, soi_family, soi_kind;
	struct { struct tcp_sockinfo pri_tcp; } soi_proto;
};
struct socket_fdinfo { struct socket_info psi; };

#endif
