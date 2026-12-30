/* tools/mutation/swift/shims/CDarwinShim/include/CDarwinShim.h
 *
 * C half of the Darwin module: calls whose Linux counterpart has the same
 * contract (renameat2, openat2, flock) plus the ACL entry points, whose answer
 * for a file without an extended ACL is the one macOS gives. */
#ifndef ERGOPTI_CDARWIN_SHIM_H
#define ERGOPTI_CDARWIN_SHIM_H

#include <spawn.h>
#include <stddef.h>
#include <stdint.h>
#include <sys/types.h>

/* macOS value of the flag; Linux leaves this bit unused, so the interposed open() reads it. */
#define ERGOPTI_O_NOFOLLOW_ANY 0x20000000

int ergopti_shim_renameatx(int from_fd, const char *from, int to_fd, const char *to, unsigned int flags);

/* Reads an attribute of a file: how many bytes it holds, or -1. Glibc's module leaves the call out. */
ssize_t ergopti_shim_attribute(const char *path, const char *name, void *value, size_t capacity);

/* posix_spawn with the two macOS flags Glibc lacks. The Darwin module gives them bits Glibc leaves free:
 * macOS START_SUSPENDED is 0x80, which Glibc already uses for SETSID. */
#define ERGOPTI_SPAWN_START_SUSPENDED 0x2000
#define ERGOPTI_SPAWN_CLOEXEC_DEFAULT 0x4000
int ergopti_shim_spawnattr_setflags(posix_spawnattr_t *attributes, short flags);
int ergopti_shim_actions_adddup2(posix_spawn_file_actions_t *actions, int from, int to);
int ergopti_shim_actions_addclose(posix_spawn_file_actions_t *actions, int descriptor);
int ergopti_shim_actions_addopen(posix_spawn_file_actions_t *actions, int descriptor, const char *path, int flags,
	mode_t mode);
int ergopti_shim_actions_destroy(posix_spawn_file_actions_t *actions);
int ergopti_shim_spawn(pid_t *child, const char *path, posix_spawn_file_actions_t *actions, posix_spawnattr_t *attributes,
	char *const arguments[], char *const environment[]);

/* Streaming SHA-256 and SHA-1 (FIPS 180-4), checked against its vectors by the shim self test. */
typedef struct {
	uint32_t state[8];
	uint64_t length;
	uint8_t block[64];
	uint32_t used;
	uint32_t words;
} ergopti_shim_sha;
void ergopti_shim_sha256_init(ergopti_shim_sha *context);
void ergopti_shim_sha1_init(ergopti_shim_sha *context);
void ergopti_shim_sha_update(ergopti_shim_sha *context, const void *bytes, size_t count);
/* Writes 32 bytes for SHA-256, 20 for SHA-1. */
void ergopti_shim_sha_final(ergopti_shim_sha *context, uint8_t *digest);

#endif
