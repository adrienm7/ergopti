// src/opened_files.c

// Notes every file a program opens below some folders, without ever stopping it.
//
// Loaded in each program (LD_PRELOAD) by opened_files.cjs, which also gives the names
// below. It adds one line an event to the journal:
//   B <pid> <parent> <program>  a program starts
//   R <pid> <path>              it opened a file below one of the folders
//   M <pid> <name>              the run starts a part: it opened MARK followed by a name
//   ? <pid> <reason> <program>  it starts a program this library cannot follow

#define _GNU_SOURCE
#include <dirent.h>
#include <dlfcn.h>
#include <elf.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <spawn.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

extern char **environ;
static const char *const NEEDED[] = {"LD_PRELOAD=", JOURNAL_VARIABLE "=", ROOTS_VARIABLE "="};
static char journal[PATH_MAX], roots[8][PATH_MAX];
static int root_count, log_fd = -1;
static int (*true_open)(const char *, int, ...);

#define REAL(name) ((__typeof__(&name))dlsym(RTLD_NEXT, #name))

static void note(char kind, const char *first, const char *second) {
	char line[2 * PATH_MAX + 64];
	if (journal[0] == 0) return;
	int length = snprintf(line, sizeof line, "%c %d %s%s%s\n", kind, (int)getpid(), first,
		second ? " " : "", second ? second : "");
	// The descriptor is opened each time a program closed it (shells close what they do not know).
	int saved = errno;
	if (log_fd < 0 || write(log_fd, line, length) != length) {
		int fd = true_open(journal, O_WRONLY | O_APPEND | O_CREAT | O_CLOEXEC, 0600);
		if (fd >= 0) {
			if (write(fd, line, length) != length) abort();
			close(fd);
		}
	}
	errno = saved;
}

static int is_below(const char *path) {
	for (int i = 0; i < root_count; i++) {
		size_t length = strlen(roots[i]);
		if (strncmp(path, roots[i], length) == 0 && (path[length] == '/' || path[length] == 0)) return 1;
	}
	return 0;
}

static void opened(int fd) {
	char link[48], path[PATH_MAX];
	if (fd < 0 || root_count == 0) return;
	int saved = errno;
	snprintf(link, sizeof link, "/proc/self/fd/%d", fd);
	ssize_t length = readlink(link, path, sizeof path - 1);
	if (length > 0) {
		path[length] = 0;
		if (is_below(path)) note('R', path, NULL);
	}
	errno = saved;
}

static void asked(const char *path) {
	if (path && strncmp(path, MARK, sizeof MARK - 1) == 0) note('M', path + sizeof MARK - 1, NULL);
}

__attribute__((constructor)) static void start(void) {
	true_open = REAL(open);
	const char *file = getenv(JOURNAL_VARIABLE), *list = getenv(ROOTS_VARIABLE);
	if (!file || !list) return;
	snprintf(journal, sizeof journal, "%s", file);
	while (*list && root_count < 8) {
		size_t length = strcspn(list, ":");
		if (length > 0 && length < PATH_MAX) {
			memcpy(roots[root_count], list, length);
			roots[root_count++][length] = 0;
		}
		list += length + (list[length] == ':');
	}
	char program[PATH_MAX], parent[24];
	ssize_t length = readlink("/proc/self/exe", program, sizeof program - 1);
	program[length < 0 ? 0 : length] = 0;
	snprintf(parent, sizeof parent, "%d", (int)getppid());
	note('B', parent, program);
	if (is_below(program)) note('R', program, NULL);
}

#define MODE(flags) \
	mode_t mode = 0; \
	if ((flags) & (O_CREAT | __O_TMPFILE)) { \
		va_list rest; \
		va_start(rest, flags); \
		mode = va_arg(rest, mode_t); \
		va_end(rest); \
	}

#define OPEN(name) \
	int name(const char *path, int flags, ...) { \
		static __typeof__(&name) real; \
		if (!real) real = REAL(name); \
		MODE(flags) \
		asked(path); \
		int fd = real(path, flags, mode); \
		opened(fd); \
		return fd; \
	}
#define OPENAT(name) \
	int name(int at, const char *path, int flags, ...) { \
		static __typeof__(&name) real; \
		if (!real) real = REAL(name); \
		MODE(flags) \
		int fd = real(at, path, flags, mode); \
		opened(fd); \
		return fd; \
	}
OPEN(open)
OPEN(open64)
OPENAT(openat)
OPENAT(openat64)

#define FORTIFIED(name) \
	int name(const char *path, int flags) { \
		static int (*real)(const char *, int); \
		if (!real) real = dlsym(RTLD_NEXT, #name); \
		int fd = real(path, flags); \
		opened(fd); \
		return fd; \
	}
#define FORTIFIEDAT(name) \
	int name(int at, const char *path, int flags) { \
		static int (*real)(int, const char *, int); \
		if (!real) real = dlsym(RTLD_NEXT, #name); \
		int fd = real(at, path, flags); \
		opened(fd); \
		return fd; \
	}
FORTIFIED(__open_2)
FORTIFIED(__open64_2)
FORTIFIEDAT(__openat_2)
FORTIFIEDAT(__openat64_2)

#define FOPEN(name) \
	FILE *name(const char *path, const char *how) { \
		static __typeof__(&name) real; \
		if (!real) real = REAL(name); \
		asked(path); \
		FILE *stream = real(path, how); \
		if (stream) opened(fileno(stream)); \
		return stream; \
	}
#define FREOPEN(name) \
	FILE *name(const char *path, const char *how, FILE *old) { \
		static __typeof__(&name) real; \
		if (!real) real = REAL(name); \
		FILE *stream = real(path, how, old); \
		if (stream) opened(fileno(stream)); \
		return stream; \
	}
FOPEN(fopen)
FOPEN(fopen64)
FREOPEN(freopen)
FREOPEN(freopen64)

void *dlopen(const char *path, int flags) {
	static void *(*real)(const char *, int);
	if (!real) real = dlsym(RTLD_NEXT, "dlopen");
	char whole[PATH_MAX];
	if (path && strchr(path, '/') && realpath(path, whole) && is_below(whole)) note('R', whole, NULL);
	return real(path, flags);
}

// Says when a program about to start will not load this library.
static void starts(const char *program, char *const env[]) {
	if (journal[0] == 0 || !program) return;
	int saved = errno, kept = 0;
	for (char *const *one = env; one && *one; one++)
		for (int i = 0; i < 3; i++)
			if (strncmp(*one, NEEDED[i], strlen(NEEDED[i])) == 0) kept++;
	if (kept < 3) note('?', "environment", program);
	struct stat about;
	Elf64_Ehdr head;
	int fd = true_open(program, O_RDONLY | O_CLOEXEC);
	if (fd >= 0) {
		if (fstat(fd, &about) == 0 && about.st_mode & (S_ISUID | S_ISGID)) note('?', "privileged", program);
		if (read(fd, &head, sizeof head) == sizeof head && memcmp(head.e_ident, ELFMAG, SELFMAG) == 0) {
			int is_linked = 0;
			Elf64_Phdr part;
			for (int i = 0; i < head.e_phnum && !is_linked; i++)
				is_linked = pread(fd, &part, sizeof part, head.e_phoff + i * sizeof part) == sizeof part
					&& part.p_type == PT_INTERP;
			if (!is_linked) note('?', "static", program);
		}
		close(fd);
	}
	errno = saved;
}

// A name without a folder is searched as exec does; what is not found starts nothing.
static void starts_named(const char *name, char *const env[]) {
	if (!name || strchr(name, '/')) {
		starts(name, env);
		return;
	}
	const char *list = getenv("PATH");
	for (list = list ? list : "/bin:/usr/bin"; *list;) {
		char whole[PATH_MAX];
		size_t length = strcspn(list, ":");
		snprintf(whole, sizeof whole, "%.*s/%s", (int)length, list, name);
		if (access(whole, X_OK) == 0) {
			starts(whole, env);
			return;
		}
		list += length + (list[length] == ':');
	}
}

int execve(const char *path, char *const args[], char *const env[]) {
	starts(path, env);
	return REAL(execve)(path, args, env);
}
int execv(const char *path, char *const args[]) {
	starts(path, environ);
	return REAL(execv)(path, args);
}
int execvp(const char *name, char *const args[]) {
	starts_named(name, environ);
	return REAL(execvp)(name, args);
}
int execvpe(const char *name, char *const args[], char *const env[]) {
	starts_named(name, env);
	return REAL(execvpe)(name, args, env);
}
int posix_spawn(pid_t *pid, const char *path, const posix_spawn_file_actions_t *actions,
	const posix_spawnattr_t *how, char *const args[], char *const env[]) {
	starts(path, env);
	return REAL(posix_spawn)(pid, path, actions, how, args, env);
}
int posix_spawnp(pid_t *pid, const char *name, const posix_spawn_file_actions_t *actions,
	const posix_spawnattr_t *how, char *const args[], char *const env[]) {
	starts_named(name, env);
	return REAL(posix_spawnp)(pid, name, actions, how, args, env);
}
