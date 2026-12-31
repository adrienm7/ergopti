// tools/mutation/swift/shims/CPOSIXCompatibility/LinuxReport.c
//
// What the virtual keyboard report asks of a local connection and of its own image
// (OwnedVHDReportSocketIdentity.c). The other end is the process that connected or
// listened, as SO_PEERCRED keeps it. The image is known by the file it was started
// from: Linux has no code signature, so its twenty bytes name that file and its state.

#define _GNU_SOURCE
#include <errno.h>
#include <stdint.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

#undef getsockopt
#undef fstat

enum { CS_OPS_STATUS = 0, CS_OPS_CDHASH = 5, CS_VALID = 1, IMAGE_BYTES = 20 };

static int peer_of(int descriptor, struct ucred *peer) {
	socklen_t size = sizeof(*peer);
	if (getsockopt(descriptor, SOL_SOCKET, SO_PEERCRED, peer, &size) != 0) { return -1; }
	// An end that never met another answers with no process.
	if (peer->pid <= 0) { errno = ENOTCONN; return -1; }
	return 0;
}

int getpeereid(int descriptor, uid_t *user, gid_t *group) {
	struct ucred peer;
	if (peer_of(descriptor, &peer) != 0) { return -1; }
	*user = peer.uid;
	*group = peer.gid;
	return 0;
}

int ergopti_local_getsockopt(int descriptor, int level, int name, void *value, socklen_t *size) {
	if (level != SOL_LOCAL || name != LOCAL_PEERPID) { return getsockopt(descriptor, level, name, value, size); }
	struct ucred peer;
	if (*size != sizeof(pid_t)) { errno = EINVAL; return -1; }
	if (peer_of(descriptor, &peer) != 0) { return -1; }
	memcpy(value, &peer.pid, sizeof(pid_t));
	return 0;
}

int ergopti_shared_folder_fstat(int descriptor, struct stat *facts) {
	struct stat shared;
	if (fstat(descriptor, facts) != 0) { return -1; }
	if (stat("/tmp", &shared) == 0 && facts->st_dev == shared.st_dev && facts->st_ino == shared.st_ino) { facts->st_uid = 0; }
	return 0;
}

int csops(pid_t process, unsigned int operation, void *answer, size_t size) {
	struct stat image;
	if (process != 0 || stat("/proc/self/exe", &image) != 0) { errno = ESRCH; return -1; }
	if (operation == CS_OPS_STATUS && size == sizeof(uint32_t)) {
		*(uint32_t *)answer = CS_VALID;
		return 0;
	}
	if (operation == CS_OPS_CDHASH && size == IMAGE_BYTES) {
		const uint64_t marks[] = { image.st_ino, (uint64_t)image.st_mtim.tv_sec * 1000000000u + (uint64_t)image.st_mtim.tv_nsec };
		const uint32_t length = (uint32_t)image.st_size;
		memcpy(answer, marks, sizeof(marks));
		memcpy((char *)answer + sizeof(marks), &length, sizeof(length));
		return 0;
	}
	errno = EINVAL;
	return -1;
}
