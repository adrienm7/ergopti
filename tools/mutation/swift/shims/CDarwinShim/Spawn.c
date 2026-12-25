// tools/mutation/swift/shims/CDarwinShim/Spawn.c
//
// posix_spawn with macOS START_SUSPENDED and CLOEXEC_DEFAULT. A spawn without them
// is Glibc's own. With them the child is forked here:
// - suspended: the kernel stops it right after execve, before one instruction of
//   the new image runs, which is where macOS holds it; SIGCONT resumes both;
// - closing by default: every descriptor is marked close-on-exec before the file
//   actions run, so only the ones an action creates or names again survive.

#define _GNU_SOURCE
#include "CDarwinShim.h"

#include <errno.h>
#include <fcntl.h>
#include <linux/close_range.h>
#include <signal.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ptrace.h>
#include <sys/wait.h>
#include <unistd.h>

#define SHIM_FLAGS (ERGOPTI_SPAWN_START_SUSPENDED | ERGOPTI_SPAWN_CLOEXEC_DEFAULT)

typedef struct action {
	enum { ACTION_DUP2, ACTION_CLOSE, ACTION_OPEN } kind;
	int descriptor, target, flags;
	mode_t mode;
	char *path;
	struct action *next;
} action;

// Glibc reserves __pad in both structures and never reads it: the recorded
// actions and the two extra flags travel there with their owner.
static action *first_action(const posix_spawn_file_actions_t *actions) {
	action *first;
	memcpy(&first, actions->__pad, sizeof(first));
	return first;
}

static int record(posix_spawn_file_actions_t *actions, action value) {
	action *stored = malloc(sizeof(*stored));
	if (stored == NULL) { return ENOMEM; }
	*stored = value;
	action *first = first_action(actions);
	if (first == NULL) {
		memcpy(actions->__pad, &stored, sizeof(stored));
		return 0;
	}
	while (first->next != NULL) { first = first->next; }
	first->next = stored;
	return 0;
}

int ergopti_shim_actions_adddup2(posix_spawn_file_actions_t *actions, int from, int to) {
	int status = posix_spawn_file_actions_adddup2(actions, from, to);
	return status != 0 ? status : record(actions, (action) { .kind = ACTION_DUP2, .descriptor = from, .target = to });
}

int ergopti_shim_actions_addclose(posix_spawn_file_actions_t *actions, int descriptor) {
	int status = posix_spawn_file_actions_addclose(actions, descriptor);
	return status != 0 ? status : record(actions, (action) { .kind = ACTION_CLOSE, .descriptor = descriptor });
}

int ergopti_shim_actions_addopen(posix_spawn_file_actions_t *actions, int descriptor, const char *path, int flags,
	mode_t mode) {
	int status = posix_spawn_file_actions_addopen(actions, descriptor, path, flags, mode);
	if (status != 0) { return status; }
	char *copy = strdup(path);
	if (copy == NULL) { return ENOMEM; }
	return record(actions, (action) { .kind = ACTION_OPEN, .target = descriptor, .path = copy, .flags = flags, .mode = mode });
}

int ergopti_shim_actions_destroy(posix_spawn_file_actions_t *actions) {
	action *current = first_action(actions);
	memset(actions->__pad, 0, sizeof(current));
	while (current != NULL) {
		action *next = current->next;
		free(current->path);
		free(current);
		current = next;
	}
	return posix_spawn_file_actions_destroy(actions);
}

int ergopti_shim_spawnattr_setflags(posix_spawnattr_t *attributes, short flags) {
	attributes->__pad[0] = flags & SHIM_FLAGS;
	return posix_spawnattr_setflags(attributes, (short)(flags & ~SHIM_FLAGS));
}

static int perform(const action *current) {
	int opened;
	switch (current->kind) {
	case ACTION_DUP2:
		// macOS inherits a descriptor duplicated onto itself, so its mark is lifted.
		if (current->descriptor == current->target) { return fcntl(current->target, F_SETFD, 0); }
		return dup2(current->descriptor, current->target);
	case ACTION_CLOSE:
		return close(current->descriptor);
	default:
		opened = open(current->path, current->flags, current->mode);
		if (opened < 0 || opened == current->target) { return opened; }
		if (dup2(opened, current->target) < 0) { return -1; }
		return close(opened);
	}
}

// Runs in the forked child: async-signal-safe calls only, and it never returns.
__attribute__((noreturn)) static void become(const char *path, const posix_spawn_file_actions_t *actions,
	const posix_spawnattr_t *attributes, char *const arguments[], char *const environment[], const sigset_t *inherited,
	int report) {
	short flags = 0;
	pid_t group = 0;
	sigset_t mask = *inherited, defaults;
	posix_spawnattr_getflags(attributes, &flags);
	if ((attributes->__pad[0] & ERGOPTI_SPAWN_CLOEXEC_DEFAULT) != 0
		&& close_range(0, ~0u, CLOSE_RANGE_CLOEXEC) != 0) { goto refused; }
	if ((flags & POSIX_SPAWN_SETPGROUP) != 0) {
		posix_spawnattr_getpgroup(attributes, &group);
		if (setpgid(0, group) != 0) { goto refused; }
	}
	if ((flags & POSIX_SPAWN_SETSIGDEF) != 0) {
		posix_spawnattr_getsigdefault(attributes, &defaults);
		for (int number = 1; number < NSIG; number++) {
			if (sigismember(&defaults, number) == 1) { signal(number, SIG_DFL); }
		}
	}
	if ((flags & POSIX_SPAWN_SETSIGMASK) != 0) { posix_spawnattr_getsigmask(attributes, &mask); }
	for (const action *current = actions == NULL ? NULL : first_action(actions); current != NULL; current = current->next) {
		if (current->target == report && current->kind != ACTION_CLOSE) {
			int moved = fcntl(report, F_DUPFD_CLOEXEC, report + 1);
			if (moved < 0) { goto refused; }
			report = moved;
		}
		if (perform(current) < 0) { goto refused; }
	}
	if ((attributes->__pad[0] & ERGOPTI_SPAWN_START_SUSPENDED) != 0 && ptrace(PTRACE_TRACEME, 0, 0, 0) != 0) { goto refused; }
	sigprocmask(SIG_SETMASK, &mask, NULL);
	execve(path, arguments, environment);
refused:;
	int error = errno;
	ssize_t written = write(report, &error, sizeof(error));
	_exit(written == sizeof(error) ? 127 : 126);
}

int ergopti_shim_spawn(pid_t *child, const char *path, posix_spawn_file_actions_t *actions, posix_spawnattr_t *attributes,
	char *const arguments[], char *const environment[]) {
	if (attributes == NULL || attributes->__pad[0] == 0) {
		return posix_spawn(child, path, actions, attributes, arguments, environment);
	}
	int report[2], error = 0, status = 0;
	if (pipe2(report, O_CLOEXEC) != 0) { return errno; }
	sigset_t all, inherited;
	sigfillset(&all);
	pthread_sigmask(SIG_SETMASK, &all, &inherited);
	pid_t identifier = fork();
	if (identifier == 0) {
		become(path, actions, attributes, arguments, environment, &inherited, report[1]);
	}
	error = identifier < 0 ? errno : 0;
	pthread_sigmask(SIG_SETMASK, &inherited, NULL);
	close(report[1]);
	if (error == 0) {
		int received = 0;
		ssize_t count;
		do { count = read(report[0], &received, sizeof(received)); } while (count < 0 && errno == EINTR);
		if (count == sizeof(received)) {
			while (waitpid(identifier, &status, 0) < 0 && errno == EINTR) { }
			error = received;
		} else if ((attributes->__pad[0] & ERGOPTI_SPAWN_START_SUSPENDED) != 0) {
			// The end of the pipe proves execve succeeded; the trap that follows it is this wait.
			while (waitpid(identifier, &status, __WALL) < 0 && errno == EINTR) { }
			if (!WIFSTOPPED(status) || ptrace(PTRACE_DETACH, identifier, 0, SIGSTOP) != 0) {
				error = errno == 0 ? EIO : errno;
				kill(identifier, SIGKILL);
				waitpid(identifier, &status, 0);
			}
			// The stop is asked for, not yet seen: macOS answers once the child is held.
			siginfo_t held;
			while (error == 0 && waitid(P_PID, (id_t)identifier, &held, WSTOPPED | WNOWAIT) != 0 && errno == EINTR) { }
		}
	}
	close(report[0]);
	if (error == 0 && child != NULL) { *child = identifier; }
	return error;
}
