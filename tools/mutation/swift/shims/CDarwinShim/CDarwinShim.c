// tools/mutation/swift/shims/CDarwinShim/CDarwinShim.c

#define _GNU_SOURCE
#include "CDarwinShim.h"

#include <errno.h>
#include <fcntl.h>
#include <linux/openat2.h>
#include <signal.h>
#include <stdarg.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/syscall.h>
#include <sys/xattr.h>
#include <unistd.h>

// macOS flags of renamex_np, which Linux spells differently.
#define DARWIN_RENAME_SWAP 0x2u
#define DARWIN_RENAME_EXCL 0x4u

// macOS values without a Linux name (sys/fcntl.h, sys/socket.h, spawn.h).
#define DARWIN_F_SETNOSIGPIPE 73
#define DARWIN_SO_NOSIGPIPE 0x1022

// Defining these symbols in the executable interposes them for every library it
// loads, the Swift overlay of Glibc included. A call without a macOS value goes
// to the kernel or to the next definition unchanged.

int open(const char *path, int flags, ...) {
	mode_t mode = 0;
	if ((flags & O_CREAT) != 0 || (flags & O_TMPFILE) == O_TMPFILE) {
		va_list arguments;
		va_start(arguments, flags);
		mode = va_arg(arguments, mode_t);
		va_end(arguments);
	}
	if ((flags & ERGOPTI_O_NOFOLLOW_ANY) == 0) {
		return (int)syscall(SYS_openat, AT_FDCWD, path, flags, mode);
	}
	// O_NOFOLLOW_ANY refuses a symbolic link in any component with ELOOP, which is
	// the contract of RESOLVE_NO_SYMLINKS.
	struct open_how how = {
		.flags = (uint64_t)(uint32_t)(flags & ~ERGOPTI_O_NOFOLLOW_ANY),
		.mode = mode,
		.resolve = RESOLVE_NO_SYMLINKS,
	};
	return (int)syscall(SYS_openat2, AT_FDCWD, path, &how, sizeof(how));
}

// The two macOS switches turn a write to a closed peer into EPIPE for one
// descriptor. Linux has the same outcome only for the whole process.
static int refuse_sigpipe(int descriptor) {
	if (fcntl(descriptor, F_GETFD) < 0) { return -1; }
	return signal(SIGPIPE, SIG_IGN) == SIG_ERR ? -1 : 0;
}

int setsockopt(int descriptor, int level, int name, const void *value, socklen_t length) {
	if (level == SOL_SOCKET && name == DARWIN_SO_NOSIGPIPE) { return refuse_sigpipe(descriptor); }
	return (int)syscall(SYS_setsockopt, descriptor, level, name, value, length);
}

int fcntl(int descriptor, int command, ...) {
	va_list arguments;
	va_start(arguments, command);
	void *argument = va_arg(arguments, void *);
	va_end(arguments);
	if (command == DARWIN_F_SETNOSIGPIPE) { return refuse_sigpipe(descriptor); }
	return (int)syscall(SYS_fcntl, descriptor, command, argument);
}

int ergopti_shim_renameatx(int from_fd, const char *from, int to_fd, const char *to, unsigned int flags) {
	unsigned int native = 0;
	if ((flags & ~(DARWIN_RENAME_SWAP | DARWIN_RENAME_EXCL)) != 0) {
		errno = EINVAL;
		return -1;
	}
	if ((flags & DARWIN_RENAME_SWAP) != 0) { native |= RENAME_EXCHANGE; }
	if ((flags & DARWIN_RENAME_EXCL) != 0) { native |= RENAME_NOREPLACE; }
	return renameat2(from_fd, from, to_fd, to, native);
}

static uint32_t rotate_left(uint32_t value, unsigned int count) { return (value << count) | (value >> (32 - count)); }
static uint32_t rotate_right(uint32_t value, unsigned int count) { return (value >> count) | (value << (32 - count)); }

static const uint32_t SHA256_ROUND[64] = {
	0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
	0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
	0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
	0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
	0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
	0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
	0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
	0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
};

static uint32_t word_at(const uint8_t *block, unsigned int index) {
	const uint8_t *bytes = block + index * 4;
	return (uint32_t)bytes[0] << 24 | (uint32_t)bytes[1] << 16 | (uint32_t)bytes[2] << 8 | bytes[3];
}

static void sha256_block(uint32_t *state, const uint8_t *block) {
	uint32_t w[64], v[8];
	for (unsigned int i = 0; i < 16; i++) { w[i] = word_at(block, i); }
	for (unsigned int i = 16; i < 64; i++) {
		uint32_t s0 = rotate_right(w[i - 15], 7) ^ rotate_right(w[i - 15], 18) ^ (w[i - 15] >> 3);
		uint32_t s1 = rotate_right(w[i - 2], 17) ^ rotate_right(w[i - 2], 19) ^ (w[i - 2] >> 10);
		w[i] = w[i - 16] + s0 + w[i - 7] + s1;
	}
	memcpy(v, state, sizeof(v));
	for (unsigned int i = 0; i < 64; i++) {
		uint32_t s1 = rotate_right(v[4], 6) ^ rotate_right(v[4], 11) ^ rotate_right(v[4], 25);
		uint32_t choose = (v[4] & v[5]) ^ (~v[4] & v[6]);
		uint32_t first = v[7] + s1 + choose + SHA256_ROUND[i] + w[i];
		uint32_t s0 = rotate_right(v[0], 2) ^ rotate_right(v[0], 13) ^ rotate_right(v[0], 22);
		uint32_t second = s0 + ((v[0] & v[1]) ^ (v[0] & v[2]) ^ (v[1] & v[2]));
		memmove(v + 1, v, 7 * sizeof(v[0]));
		v[4] += first;
		v[0] = first + second;
	}
	for (unsigned int i = 0; i < 8; i++) { state[i] += v[i]; }
}

static void sha1_block(uint32_t *state, const uint8_t *block) {
	uint32_t w[80], a = state[0], b = state[1], c = state[2], d = state[3], e = state[4];
	for (unsigned int i = 0; i < 16; i++) { w[i] = word_at(block, i); }
	for (unsigned int i = 16; i < 80; i++) { w[i] = rotate_left(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1); }
	for (unsigned int i = 0; i < 80; i++) {
		uint32_t mix = i < 20 ? ((b & c) | (~b & d)) + 0x5a827999
			: i < 40 ? (b ^ c ^ d) + 0x6ed9eba1
			: i < 60 ? ((b & c) | (b & d) | (c & d)) + 0x8f1bbcdc
			: (b ^ c ^ d) + 0xca62c1d6;
		uint32_t next = rotate_left(a, 5) + mix + e + w[i];
		e = d; d = c; c = rotate_left(b, 30); b = a; a = next;
	}
	state[0] += a; state[1] += b; state[2] += c; state[3] += d; state[4] += e;
}

void ergopti_shim_sha256_init(ergopti_shim_sha *context) {
	static const uint32_t initial[8] = { 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
		0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19 };
	memset(context, 0, sizeof(*context));
	memcpy(context->state, initial, sizeof(initial));
	context->words = 8;
}

void ergopti_shim_sha1_init(ergopti_shim_sha *context) {
	static const uint32_t initial[5] = { 0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476, 0xc3d2e1f0 };
	memset(context, 0, sizeof(*context));
	memcpy(context->state, initial, sizeof(initial));
	context->words = 5;
}

static void sha_block(ergopti_shim_sha *context) {
	if (context->words == 8) { sha256_block(context->state, context->block); }
	else { sha1_block(context->state, context->block); }
	context->used = 0;
}

void ergopti_shim_sha_update(ergopti_shim_sha *context, const void *bytes, size_t count) {
	const uint8_t *input = bytes;
	context->length += count;
	while (count > 0) {
		size_t room = sizeof(context->block) - context->used;
		size_t taken = count < room ? count : room;
		memcpy(context->block + context->used, input, taken);
		context->used += (uint32_t)taken;
		input += taken;
		count -= taken;
		if (context->used == sizeof(context->block)) { sha_block(context); }
	}
}

void ergopti_shim_sha_final(ergopti_shim_sha *context, uint8_t *digest) {
	uint64_t bits = context->length * 8;
	context->block[context->used++] = 0x80;
	if (context->used > 56) {
		memset(context->block + context->used, 0, sizeof(context->block) - context->used);
		sha_block(context);
	}
	memset(context->block + context->used, 0, 56 - context->used);
	for (unsigned int i = 0; i < 8; i++) { context->block[56 + i] = (uint8_t)(bits >> (56 - 8 * i)); }
	sha_block(context);
	for (unsigned int i = 0; i < context->words * 4; i++) {
		digest[i] = (uint8_t)(context->state[i / 4] >> (24 - 8 * (i % 4)));
	}
}

ssize_t ergopti_shim_attribute(const char *path, const char *name, void *value, size_t capacity) {
	return getxattr(path, name, value, capacity);
}
