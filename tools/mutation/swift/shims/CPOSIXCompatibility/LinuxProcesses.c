// tools/mutation/swift/shims/CPOSIXCompatibility/LinuxProcesses.c
//
// What the kernel knows of a process, for the launcher's own C (kernel/libproc.h).
// Nothing is guessed: a process that is gone answers ESRCH, as on macOS.

#define _GNU_SOURCE
#include <libproc.h>
#include <mach/vm_prot.h>
#include <sys/proc.h>
#include <sys/sysctl.h>

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

enum { TEXT_BYTES = 4096, STATUS_BYTES = 8192 };

static ssize_t read_whole(const char *path, char *text, size_t capacity) {
	int descriptor = open(path, O_RDONLY | O_CLOEXEC);
	if (descriptor < 0) { return -1; }
	size_t used = 0;
	ssize_t count;
	while (used < capacity - 1 && (count = read(descriptor, text + used, capacity - 1 - used)) != 0) {
		if (count < 0 && errno == EINTR) { continue; }
		if (count < 0) { break; }
		used += (size_t)count;
	}
	int error = errno;
	close(descriptor);
	errno = error;
	if (used == 0) { return -1; }
	text[used] = '\0';
	return (ssize_t)used;
}

// The boot, in seconds: a birth is counted from it, in clock ticks.
static uint64_t boot_seconds(void) {
	static uint64_t boot = 0;
	if (boot != 0) { return boot; }
	FILE *file = fopen("/proc/stat", "re");
	char line[256];
	unsigned long long value = 0;
	while (file != NULL && fgets(line, sizeof(line), file) != NULL) {
		if (sscanf(line, "btime %llu", &value) == 1) { break; }
	}
	if (file != NULL) { fclose(file); }
	boot = value;
	return boot;
}

static int identity_of(int identifier, struct proc_bsdinfo *info) {
	char path[64], text[TEXT_BYTES], status[STATUS_BYTES];
	snprintf(path, sizeof(path), "/proc/%d/stat", identifier);
	if (read_whole(path, text, sizeof(text)) < 0) { errno = ESRCH; return 0; }
	// The name stands between parentheses and may hold any character.
	char *fields = strrchr(text, ')');
	char state = 0;
	int parent = 0, group = 0;
	unsigned long long birth = 0;
	if (fields == NULL || sscanf(fields + 1, " %c %d %d %*d %*d %*d %*u %*u %*u %*u %*u %*u %*u %*d %*d %*d %*d %*d %*d %llu",
		&state, &parent, &group, &birth) != 4) { errno = ESRCH; return 0; }
	snprintf(path, sizeof(path), "/proc/%d/status", identifier);
	if (read_whole(path, status, sizeof(status)) < 0) { errno = ESRCH; return 0; }
	const char *owners = strstr(status, "\nUid:");
	unsigned int real = 0, effective = 0;
	if (owners == NULL || sscanf(owners, "\nUid: %u %u", &real, &effective) != 2) { errno = ESRCH; return 0; }
	const uint64_t ticks = (uint64_t)sysconf(_SC_CLK_TCK);
	*info = (struct proc_bsdinfo) {
		.pbi_status = state == 'Z' || state == 'X' ? SZOMB : state == 'T' || state == 't' ? SSTOP : state == 'R' ? SRUN : SSLEEP,
		.pbi_pid = (uint32_t)identifier,
		.pbi_ppid = (uint32_t)parent,
		.pbi_uid = effective,
		.pbi_ruid = real,
		.pbi_pgid = (uint32_t)group,
		.pbi_start_tvsec = boot_seconds() + birth / ticks,
		.pbi_start_tvusec = birth % ticks * (1000000 / ticks)
	};
	return (int)sizeof(*info);
}

// The first part of the process's memory that ends after the address, and the file it maps.
static int region_after(int identifier, uint64_t address, struct proc_regionwithpathinfo *region) {
	char path[64], *line = NULL;
	size_t capacity = 0;
	snprintf(path, sizeof(path), "/proc/%d/maps", identifier);
	FILE *file = fopen(path, "re");
	if (file == NULL) { return 0; }
	int found = 0;
	while (found == 0 && getline(&line, &capacity, file) > 0) {
		unsigned long long start = 0, end = 0, inode = 0;
		char rights[5] = { 0 };
		int name = 0;
		if (sscanf(line, "%llx-%llx %4s %*x %*x:%*x %llu %n", &start, &end, rights, &inode, &name) != 4) { continue; }
		if (end <= address) { continue; }
		found = (int)sizeof(*region);
		region->prp_prinfo.pri_address = start;
		region->prp_prinfo.pri_size = end - start;
		region->prp_prinfo.pri_protection = (rights[0] == 'r' ? VM_PROT_READ : 0u) | (rights[1] == 'w' ? VM_PROT_WRITE : 0u)
			| (rights[2] == 'x' ? VM_PROT_EXECUTE : 0u);
		line[strcspn(line, "\n")] = '\0';
		struct stat named;
		// A file replaced since it was mapped has another number: it is not the mapped one.
		if (line[name] == '/' && stat(line + name, &named) == 0 && named.st_ino == inode) {
			region->prp_vip.vip_vi.vi_stat = (struct vinfo_stat) { .vst_dev = (uint32_t)named.st_dev,
				.vst_mode = (uint16_t)named.st_mode, .vst_ino = named.st_ino, .vst_uid = named.st_uid };
		}
	}
	free(line);
	fclose(file);
	if (found == 0) { errno = ENOENT; }
	return found;
}

static ssize_t descriptor_name(int identifier, const char *descriptor, char *name, size_t capacity) {
	char path[96];
	snprintf(path, sizeof(path), "/proc/%d/fd/%s", identifier, descriptor);
	ssize_t length = readlink(path, name, capacity - 1);
	if (length >= 0) { name[length] = '\0'; }
	return length;
}

static int list_descriptors(int identifier, struct proc_fdinfo *found, size_t capacity) {
	char path[64];
	snprintf(path, sizeof(path), "/proc/%d/fd", identifier);
	DIR *folder = opendir(path);
	if (folder == NULL) { return 0; }
	size_t count = 0;
	struct dirent *entry;
	while ((entry = readdir(folder)) != NULL) {
		if (entry->d_name[0] == '.') { continue; }
		if (found != NULL && count < capacity) {
			char name[256];
			ssize_t length = descriptor_name(identifier, entry->d_name, name, sizeof(name));
			found[count] = (struct proc_fdinfo) { .proc_fd = atoi(entry->d_name),
				.proc_fdtype = length > 0 && strncmp(name, "socket:[", 8) == 0 ? PROX_FDTYPE_SOCKET : PROX_FDTYPE_VNODE };
		}
		count++;
	}
	closedir(folder);
	errno = 0;
	return (int)((found == NULL || count < capacity ? count : capacity) * sizeof(*found));
}

int proc_pidinfo(int identifier, int flavor, uint64_t argument, void *buffer, int size) {
	if (identifier <= 0) { errno = EINVAL; return 0; }
	if (flavor == PROC_PIDTBSDINFO && argument <= 1 && size == (int)sizeof(struct proc_bsdinfo)) {
		struct proc_bsdinfo *info = buffer;
		const int known = identity_of(identifier, info);
		// Without the argument, macOS says nothing of a process that has ended.
		if (known != 0 && argument == 0 && info->pbi_status == SZOMB) { errno = ESRCH; return 0; }
		return known;
	}
	if (flavor == PROC_PIDREGIONPATHINFO && size == (int)sizeof(struct proc_regionwithpathinfo)) {
		return region_after(identifier, argument, buffer);
	}
	if (flavor == PROC_PIDLISTFDS) { return list_descriptors(identifier, buffer, (size_t)size / sizeof(struct proc_fdinfo)); }
	errno = EINVAL;
	return 0;
}

// A socket by the number that is its own, and an IPv4 TCP connection in the state and
// with the two ends the kernel gives it.
int proc_pidfdinfo(int identifier, int descriptor, int flavor, void *buffer, int size) {
	struct socket_fdinfo *info = buffer;
	char number[16], name[256], path[64], *line = NULL;
	unsigned long long wanted = 0;
	if (flavor != PROC_PIDFDSOCKETINFO || size != (int)sizeof(*info)) { errno = EINVAL; return 0; }
	snprintf(number, sizeof(number), "%d", descriptor);
	if (descriptor_name(identifier, number, name, sizeof(name)) < 0) { return 0; }
	if (sscanf(name, "socket:[%llu]", &wanted) != 1) { errno = ENOTSOCK; return 0; }
	memset(info, 0, sizeof(*info));
	info->psi.soi_so = wanted;
	int domain = 0, type = 0;
	socklen_t domain_size = sizeof(domain), type_size = sizeof(type);
	if (identifier == getpid() && getsockopt(descriptor, SOL_SOCKET, SO_DOMAIN, &domain, &domain_size) == 0
		&& getsockopt(descriptor, SOL_SOCKET, SO_TYPE, &type, &type_size) == 0 && domain == AF_UNIX) {
		info->psi.soi_family = domain;
		info->psi.soi_type = type;
		return (int)sizeof(*info);
	}
	snprintf(path, sizeof(path), "/proc/%d/net/tcp", identifier);
	FILE *file = fopen(path, "re");
	if (file == NULL) { return 0; }
	size_t capacity = 0;
	while (getline(&line, &capacity, file) > 0) {
		unsigned int local = 0, local_port = 0, peer = 0, peer_port = 0, state = 0;
		unsigned long long inode = 0;
		if (sscanf(line, " %*d: %x:%x %x:%x %x %*x:%*x %*x:%*x %*x %*u %*u %llu", &local, &local_port, &peer, &peer_port,
			&state, &inode) != 6 || inode != wanted) { continue; }
		struct tcp_sockinfo *tcp = &info->psi.soi_proto.pri_tcp;
		info->psi.soi_kind = SOCKINFO_TCP;
		info->psi.soi_type = SOCK_STREAM;
		info->psi.soi_protocol = IPPROTO_TCP;
		info->psi.soi_family = AF_INET;
		tcp->tcpsi_state = state == 1 ? TSI_S_ESTABLISHED : 0;
		tcp->tcpsi_ini.insi_vflag = INI_IPV4;
		tcp->tcpsi_ini.insi_lport = htons((uint16_t)local_port);
		tcp->tcpsi_ini.insi_fport = htons((uint16_t)peer_port);
		tcp->tcpsi_ini.insi_laddr.ina_46.i46a_addr4.s_addr = local;
		tcp->tcpsi_ini.insi_faddr.ina_46.i46a_addr4.s_addr = peer;
		break;
	}
	free(line);
	fclose(file);
	return (int)sizeof(*info);
}

int proc_pidpath(int identifier, void *buffer, uint32_t size) {
	char path[64];
	snprintf(path, sizeof(path), "/proc/%d/exe", identifier);
	ssize_t length = readlink(path, buffer, size - 1);
	if (length < 0) { return 0; }
	((char *)buffer)[length] = '\0';
	return (int)length;
}

// Every process, or those of one group; without a buffer, how many there are.
static int list_processes(bool whole, uint32_t group, void *buffer, int size) {
	DIR *processes = opendir("/proc");
	if (processes == NULL) { return -1; }
	pid_t *identifiers = buffer;
	size_t capacity = buffer == NULL ? SIZE_MAX : (size_t)size / sizeof(pid_t), count = 0;
	struct dirent *entry;
	while (count < capacity && (entry = readdir(processes)) != NULL) {
		char *end = NULL;
		long identifier = strtol(entry->d_name, &end, 10);
		if (identifier <= 0 || *end != '\0') { continue; }
		struct proc_bsdinfo info;
		if (!whole && (identity_of((int)identifier, &info) != (int)sizeof(info) || info.pbi_pgid != group)) { continue; }
		if (buffer != NULL) { identifiers[count] = (pid_t)identifier; }
		count++;
	}
	closedir(processes);
	errno = 0;
	return (int)count;
}

int proc_listpids(uint32_t type, uint32_t group, void *buffer, int size) {
	if (type != PROC_PGRP_ONLY) { errno = EINVAL; return -1; }
	int count = list_processes(false, group, buffer, size);
	return count < 0 ? count : count * (int)sizeof(pid_t);
}

int proc_listallpids(void *buffer, int size) { return list_processes(true, 0, buffer, size); }

int sysctlbyname(const char *name, void *value, size_t *size, void *replacement, size_t replacement_size) {
	char text[64];
	if (strcmp(name, "kern.maxproc") != 0 || *size != sizeof(int) || replacement != NULL || replacement_size != 0) {
		errno = ENOENT;
		return -1;
	}
	if (read_whole("/proc/sys/kernel/pid_max", text, sizeof(text)) < 0) { return -1; }
	*(int *)value = atoi(text);
	return 0;
}
