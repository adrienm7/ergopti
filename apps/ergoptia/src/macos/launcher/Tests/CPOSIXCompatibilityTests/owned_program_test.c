// apps/ergoptia/src/macos/launcher/Tests/CPOSIXCompatibilityTests/owned_program_test.c
/*
 * MODULE: Owned Program Tests
 * DESCRIPTION:
 * The launcher starts a program suspended in a group of its own, lets it run,
 * cancels it, and forgets it only once the exact child is reaped and its whole
 * group is dead. A mistake here signals a stranger or loses a running child, so
 * this test stands for the kernel: a small process table, scripted answers, and
 * the list of everything the module asked for.
 *
 * FEATURES & RATIONALE:
 * 1. Nothing is started, signaled or awaited: the linker puts a door before each
 *    call (--wrap) and none of these doors leads to the real one.
 * 2. Each step meets every call failing in turn and every false fact in turn; the
 *    tables say what the module promises of each.
 * 3. A call that succeeds leaves junk in errno, as the standard allows, and each
 *    preparation runs on a stack full of zeros, then of ones: neither may count.
 * 4. Memory, spawn attributes and file actions are counted: a refusal keeps none.
 */
#include "c_cases.h"
#include "OwnedProgramCompatibility.h"

#include <fcntl.h>
#include <libproc.h>
#include <limits.h>
#include <signal.h>
#include <stdarg.h>
#include <stdbool.h>
#include <sys/proc_info.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

typedef ergopti_owned_program Owner;
typedef ergopti_owned_program_receipt Receipt;
typedef ergopti_owned_program_observation Observation;

/* The dirty stack below reaches the module's frames only when they are on the real stack. */
const char *__asan_default_options(void)
{
	return "detect_stack_use_after_return=0";
}

/* ================================== */
/* ======= 1/ The false kernel ======= */
/* ================================== */

enum {
	PARENT = 400, SELF = 500, CHILD = 700, SESSION = 500, USER = 501,
	/* Left in errno by the calls that succeed. */
	JUNK = EXDEV,
	/* The reason of the failures a test asks for: no code of the module gives it. */
	FAILURE = 77,
	MONITOR = 40, INPUT = 5, OUTPUT = 6, ERRORS = 7, SOURCE_FILE = 8, TERMINAL = 9,
	/* A live process is neither stopped (4) nor a zombie (5). */
	RUNNING = 2, STOPPED = 4, ZOMBIE = 5,
	DESCRIPTORS = 16, PROCESSES = 32, EVERY = 0
};

typedef enum Call {
	NONE, GETPID, GETPPID, GETPGID, SETPGID, GETSID, SETSID, KILL, KILLPG, WAITPID, CLOCK, CLOSE, STAT,
	FSTAT, FCNTL, ISATTY, CALLOC, STRDUP, SPAWN, ATTR_INIT, SETFLAGS, SETPGROUP, SETSIGDEFAULT, SETSIGMASK,
	ACTIONS_INIT, ADDOPEN, ADDDUP2, SYSCTL, PIDINFO, LISTPIDS, MONITOR_OPEN, INHERIT, CALLS
} Call;

/* What a call answers instead of the truth: it fails with an error, or one fact is false. */
typedef struct Fault {
	Call call;
	int at;
	char fact;
	long value;
} Fault;
#define FAILS(call, at, error) ((Fault){call, at, 0, error})
#define LIES(call, at, fact) ((Fault){call, at, fact, 0})

typedef struct Process {
	pid_t pid, parent, group, session;
	uint32_t status;
	uid_t user, real_user;
	uint64_t seconds, microseconds;
} Process;

typedef struct Descriptor {
	mode_t mode;
	dev_t device;
	ino_t inode;
	int flags;
	bool terminal;
} Descriptor;

typedef struct Snapshot {
	int count;
	pid_t pids[26];
} Snapshot;

static const char PROGRAM_PATH[] = "/opt/tool";
static char *const ARGUMENTS[] = {"tool", NULL};
static char *const ENVIRONMENT[] = {"KEY=value", NULL};
static int g_lease;

static struct {
	bool armed;
	Fault faults[2];
	int calls[CALLS];
	char asked[1024];
	Process table[PROCESSES];
	int processes;
	Process newborn;
	Descriptor descriptors[DESCRIPTORS];
	struct stat file;
	int max_processes;
	struct timespec now;
	Snapshot group[2];
	int wait_status;
	int monitor;
	/* What a stream's callback changes while it holds the actions. */
	void (*exchange)(void);
	void *blocks[16];
	void *attributes;
	void *actions;
	short flags;
	pid_t group_asked;
	bool default_signals, empty_mask;
} g;

static void say(const char *format, ...)
{
	size_t used = strlen(g.asked);
	va_list rest;
	va_start(rest, format);
	int length = vsnprintf(g.asked + used, sizeof(g.asked) - used, format, rest);
	va_end(rest);
	CHECK(length >= 0 && used + (size_t)length < sizeof(g.asked));
}

/* Compares what the module did since the last look, and forgets it. */
static void asked_at(int line, const char *expected)
{
	if (strcmp(g.asked, expected) != 0) {
		fprintf(stderr, "FAIL line %d (%s)\n asked:    « %s »\n expected: « %s »\n", line, case_row, g.asked,
			expected);
		exit(1);
	}
	g.asked[0] = '\0';
}
#define ASKED(expected) asked_at(__LINE__, expected)

/* Counts a call of the module; answers the fault standing at this one, or NULL. */
static const Fault *door(Call call)
{
	CHECK(g.armed);
	/* A loop that never ends fails here rather than at a time limit. */
	CHECK(++g.calls[call] < 200);
	for (size_t index = 0; index < 2; ++index)
		if (g.faults[index].call == call &&
			(g.faults[index].at == EVERY || g.faults[index].at == g.calls[call])) return &g.faults[index];
	return NULL;
}

/* Starts a new count, with the faults of the next step. */
static void arm(Fault first, Fault second)
{
	g.faults[0] = first;
	g.faults[1] = second;
	memset(g.calls, 0, sizeof(g.calls));
	errno = JUNK;
}
static const Fault SOUND = {NONE, 0, 0, 0};

static Process *process(pid_t pid)
{
	for (int index = 0; index < g.processes; ++index)
		if (g.table[index].pid == pid) return &g.table[index];
	return NULL;
}

static Process *add(Process added)
{
	CHECK(g.processes < PROCESSES && process(added.pid) == NULL);
	g.table[g.processes] = added;
	return &g.table[g.processes++];
}

static void disarm(void)
{
	g.armed = false;
}

/* A new kernel: this process, its parent, three pipes, a file and a terminal. */
static void begin(void)
{
	static bool registered = false;
	/* What the runtime calls at the end of the process is none of the test's. */
	if (!registered) CHECK(atexit(disarm) == 0);
	registered = true;
	memset(&g, 0, sizeof(g));
	arm(SOUND, SOUND);
	add((Process){PARENT, 1, PARENT, 300, RUNNING, USER, USER, 900, 1});
	add((Process){SELF, PARENT, SELF, SESSION, RUNNING, USER, USER, 950, 2});
	g.newborn = (Process){CHILD, SELF, CHILD, SESSION, STOPPED, USER, USER, 1000, 250};
	for (int index = 0; index < DESCRIPTORS; ++index)
		g.descriptors[index] = (Descriptor){S_IFIFO | 0600, 3, 100 + index, O_WRONLY, false};
	g.descriptors[INPUT].flags = O_RDONLY | O_NONBLOCK;
	g.descriptors[OUTPUT].flags = O_WRONLY | O_NONBLOCK;
	g.descriptors[SOURCE_FILE].mode = S_IFREG | 0600;
	g.descriptors[TERMINAL] = (Descriptor){S_IFCHR | 0600, 4, 9, O_RDWR, true};
	g.file.st_mode = S_IFREG | 0755;
	g.file.st_dev = 1;
	g.file.st_ino = 42;
	g.file.st_size = 1234;
	g.file.st_mtim = (struct timespec){5000, 600};
	g.max_processes = 4;
	g.now = (struct timespec){10, 980000000};
	g.monitor = MONITOR;
	g.armed = true;
}

/* ============================ */
/* ======= 2/ The doors ======= */
/* ============================ */

/* A door whose failure is -1 and an errno. */
#define REFUSE(call, answer) do { const Fault *fault_ = door(call); \
	if (fault_ != NULL && fault_->fact == 0) { errno = (int)fault_->value; return (answer); } } while (0)

pid_t __real_getpid(void);
pid_t __wrap_getpid(void)
{
	if (!g.armed) return __real_getpid();
	const Fault *fault = door(GETPID);
	errno = JUNK;
	return fault != NULL ? (pid_t)fault->value : SELF;
}

pid_t __wrap_getppid(void)
{
	const Fault *fault = door(GETPPID);
	errno = JUNK;
	return fault != NULL ? (pid_t)fault->value : process(SELF)->parent;
}

pid_t __wrap_getpgid(pid_t pid)
{
	const Fault *fault = door(GETPGID);
	Process *found = process(pid == 0 ? SELF : pid);
	errno = JUNK;
	if (fault != NULL) return (pid_t)fault->value;
	return found == NULL ? -1 : found->group;
}

pid_t __wrap_getsid(pid_t pid)
{
	const Fault *fault = door(GETSID);
	Process *found = process(pid == 0 ? SELF : pid);
	errno = JUNK;
	if (fault != NULL) return (pid_t)fault->value;
	return found == NULL ? -1 : found->session;
}

int __wrap_setpgid(pid_t pid, pid_t group)
{
	say("setpgid %d %d; ", pid, group);
	REFUSE(SETPGID, -1);
	process(SELF)->group = group;
	errno = JUNK;
	return 0;
}

/* A leader of a group cannot leave it for a new session. */
pid_t __wrap_setsid(void)
{
	say("setsid; ");
	const Fault *fault = door(SETSID);
	Process *self = process(SELF);
	if (fault != NULL && fault->fact != 0) return self->group = self->session = (pid_t)fault->value;
	if (fault != NULL) {
		errno = (int)fault->value;
		return -1;
	}
	if (self->group == self->pid) {
		errno = EPERM;
		return -1;
	}
	self->group = self->session = self->pid;
	errno = JUNK;
	return self->pid;
}

uid_t __wrap_getuid(void) { return USER; }
uid_t __wrap_geteuid(void) { return USER; }

static const char *signal_name(int number)
{
	switch (number) {
	case SIGKILL: return "KILL";
	case SIGTERM: return "TERM";
	case SIGCONT: return "CONT";
	default: return "?";
	}
}

int __wrap_kill(pid_t pid, int number)
{
	say("kill %d %s; ", pid, signal_name(number));
	REFUSE(KILL, -1);
	errno = JUNK;
	return 0;
}

int __wrap_killpg(pid_t group, int number)
{
	say("killpg %d %s; ", group, signal_name(number));
	REFUSE(KILLPG, -1);
	errno = JUNK;
	return 0;
}

pid_t __wrap_waitpid(pid_t pid, int *status, int options)
{
	say("wait %d; ", pid);
	CHECK(options == WNOHANG);
	const Fault *fault = door(WAITPID);
	errno = JUNK;
	if (fault != NULL && fault->fact == 0) {
		errno = (int)fault->value;
		return -1;
	}
	if (fault != NULL) return (pid_t)fault->value;
	*status = g.wait_status;
	return pid;
}

int __real_clock_gettime(clockid_t clock, struct timespec *now);
int __wrap_clock_gettime(clockid_t clock, struct timespec *now)
{
	if (!g.armed) return __real_clock_gettime(clock, now);
	CHECK(clock == CLOCK_MONOTONIC);
	REFUSE(CLOCK, -1);
	*now = g.now;
	errno = JUNK;
	return 0;
}

int __real_close(int descriptor);
int __wrap_close(int descriptor)
{
	if (!g.armed) return __real_close(descriptor);
	say("close %d; ", descriptor);
	REFUSE(CLOSE, -1);
	errno = JUNK;
	return 0;
}

int __real_stat(const char *path, struct stat *info);
int __wrap_stat(const char *path, struct stat *info)
{
	if (!g.armed) return __real_stat(path, info);
	CHECK(strcmp(path, PROGRAM_PATH) == 0);
	REFUSE(STAT, -1);
	*info = g.file;
	errno = JUNK;
	return 0;
}

int __real_fstat(int descriptor, struct stat *info);
int __wrap_fstat(int descriptor, struct stat *info)
{
	if (!g.armed) return __real_fstat(descriptor, info);
	REFUSE(FSTAT, -1);
	CHECK(descriptor >= 0 && descriptor < DESCRIPTORS);
	const Descriptor *found = &g.descriptors[descriptor];
	memset(info, 0, sizeof(*info));
	info->st_mode = found->mode;
	info->st_dev = found->device;
	info->st_ino = found->inode;
	errno = JUNK;
	return 0;
}

/* The kernel leaves errno alone here when it succeeds: the module reads it after three calls. */
int __real_fcntl(int descriptor, int command, ...);
int __wrap_fcntl(int descriptor, int command, ...)
{
	va_list rest;
	va_start(rest, command);
	void *argument = va_arg(rest, void *);
	va_end(rest);
	if (!g.armed) return __real_fcntl(descriptor, command, argument);
	CHECK(command == F_GETFL && descriptor >= 0 && descriptor < DESCRIPTORS);
	REFUSE(FCNTL, -1);
	return g.descriptors[descriptor].flags;
}

int __real_isatty(int descriptor);
int __wrap_isatty(int descriptor)
{
	if (!g.armed) return __real_isatty(descriptor);
	REFUSE(ISATTY, 0);
	return descriptor >= 0 && descriptor < DESCRIPTORS && g.descriptors[descriptor].terminal;
}

static int blocks_held(void)
{
	int count = 0;
	for (size_t index = 0; index < 16; ++index) count += g.blocks[index] != NULL;
	return count;
}

static void *hold(void *block)
{
	CHECK(block != NULL);
	size_t index = 0;
	while (index < 16 && g.blocks[index] != NULL) ++index;
	CHECK(index < 16);
	g.blocks[index] = block;
	return block;
}

/* No memory for a table of half a billion processes. */
void *__real_calloc(size_t count, size_t size);
void *__wrap_calloc(size_t count, size_t size)
{
	if (!g.armed) return __real_calloc(count, size);
	const Fault *fault = door(CALLOC);
	if (fault != NULL || count > 1000000) {
		errno = ENOMEM;
		return NULL;
	}
	return hold(__real_calloc(count, size));
}

char *__real_strdup(const char *text);
char *__wrap_strdup(const char *text)
{
	if (!g.armed) return __real_strdup(text);
	REFUSE(STRDUP, NULL);
	return hold(__real_strdup(text));
}

void __real_free(void *block);
void __wrap_free(void *block)
{
	if (g.armed && block != NULL)
		for (size_t index = 0; index < 16; ++index)
			if (g.blocks[index] == block) g.blocks[index] = NULL;
	__real_free(block);
}

/* These answer their error instead of leaving it in errno. */
#define ANSWER(call) do { const Fault *fault_ = door(call); \
	errno = JUNK; \
	if (fault_ != NULL) return (int)fault_->value; } while (0)

int __wrap_posix_spawnattr_init(posix_spawnattr_t *attributes)
{
	ANSWER(ATTR_INIT);
	CHECK(g.attributes == NULL);
	g.attributes = attributes;
	return 0;
}

int __wrap_posix_spawnattr_destroy(posix_spawnattr_t *attributes)
{
	CHECK(attributes != NULL && g.attributes == attributes);
	g.attributes = NULL;
	return 0;
}

int __wrap_posix_spawnattr_setflags(posix_spawnattr_t *attributes, short flags)
{
	ANSWER(SETFLAGS);
	CHECK(g.attributes == attributes);
	g.flags = flags;
	return 0;
}

int __wrap_posix_spawnattr_setpgroup(posix_spawnattr_t *attributes, pid_t group)
{
	ANSWER(SETPGROUP);
	CHECK(g.attributes == attributes);
	/* Told apart from a group never set. */
	g.group_asked = group + 1000;
	return 0;
}

int __wrap_posix_spawnattr_setsigdefault(posix_spawnattr_t *attributes, const sigset_t *signals)
{
	ANSWER(SETSIGDEFAULT);
	CHECK(g.attributes == attributes);
	g.default_signals = true;
	/* Every signal macOS has, but the two nobody may change. */
	for (int number = 1; number <= 31; ++number)
		if (sigismember(signals, number) != (number != SIGKILL && number != SIGSTOP)) g.default_signals = false;
	return 0;
}

int __wrap_posix_spawnattr_setsigmask(posix_spawnattr_t *attributes, const sigset_t *mask)
{
	ANSWER(SETSIGMASK);
	CHECK(g.attributes == attributes);
	g.empty_mask = true;
	for (int number = 1; number <= 31; ++number)
		if (sigismember(mask, number) != 0) g.empty_mask = false;
	return 0;
}

int __wrap_posix_spawn_file_actions_init(posix_spawn_file_actions_t *actions)
{
	ANSWER(ACTIONS_INIT);
	CHECK(g.actions == NULL);
	g.actions = actions;
	return 0;
}

int __wrap_posix_spawn_file_actions_destroy(posix_spawn_file_actions_t *actions)
{
	CHECK(actions != NULL && g.actions == actions);
	g.actions = NULL;
	return 0;
}

int __wrap_posix_spawn_file_actions_addopen(posix_spawn_file_actions_t *actions, int descriptor,
	const char *path, int flags, mode_t mode)
{
	ANSWER(ADDOPEN);
	CHECK(g.actions == actions);
	say("open %d %s %s %o; ", descriptor, path,
		flags == O_RDWR ? "both" : flags == O_RDONLY ? "read" : "?", (unsigned)mode);
	return 0;
}

int __wrap_posix_spawn_file_actions_adddup2(posix_spawn_file_actions_t *actions, int from, int to)
{
	ANSWER(ADDDUP2);
	CHECK(g.actions == actions);
	say("dup2 %d %d; ", from, to);
	return 0;
}

int __wrap_posix_spawn(pid_t *pid, const char *path, const posix_spawn_file_actions_t *actions,
	const posix_spawnattr_t *attributes, char *const arguments[], char *const environment[])
{
	ANSWER(SPAWN);
	say("spawn; ");
	CHECK(strcmp(path, PROGRAM_PATH) == 0 && arguments == ARGUMENTS && environment == ENVIRONMENT);
	CHECK(actions == g.actions && attributes == g.attributes);
	/* A group of its own (2), suspended (0x80), no inherited descriptor (0x4000), its signals
	 * back to their defaults (4) and none blocked (8). */
	CHECK(g.flags == 0x408e && g.group_asked == 1000 && g.default_signals && g.empty_mask);
	*pid = g.newborn.pid;
	add(g.newborn);
	return 0;
}

int sysctlbyname(const char *name, void *old, size_t *old_size, void *value, size_t size)
{
	CHECK(strcmp(name, "kern.maxproc") == 0 && *old_size == sizeof(int));
	/* A new value would change the machine. */
	CHECK(value == NULL && size == 0);
	const Fault *fault = door(SYSCTL);
	errno = JUNK;
	if (fault != NULL && fault->fact == 0) {
		errno = (int)fault->value;
		return -1;
	}
	/* « silent »: it succeeds and writes nothing. */
	if (fault == NULL || fault->fact != 'q') *(int *)old = g.max_processes;
	if (fault != NULL && fault->fact == 'b') *old_size = 8;
	return 0;
}

int proc_pidinfo(int pid, int flavor, uint64_t zombies, void *buffer, int size)
{
	CHECK(flavor == PROC_PIDTBSDINFO && size == sizeof(struct proc_bsdinfo));
	/* A dead leader not reaped yet is hidden from who does not ask for zombies. */
	CHECK(zombies == 1);
	const Fault *fault = door(PIDINFO);
	const Process *found = process(pid);
	char fact = fault != NULL ? fault->fact : ' ';
	if (fact == 0 || found == NULL) {
		errno = fact == 0 ? (int)fault->value : ESRCH;
		return 0;
	}
	/* A partial answer with no reason, and a full one that says nothing. */
	if (fact == 'b') return size - 1;
	if (fact == 'q') return size;
	struct proc_bsdinfo *info = buffer;
	*info = (struct proc_bsdinfo){
		.pbi_status = found->status, .pbi_pid = (uint32_t)found->pid, .pbi_ppid = (uint32_t)found->parent,
		.pbi_uid = found->user, .pbi_ruid = found->real_user, .pbi_pgid = (uint32_t)found->group,
		.pbi_start_tvsec = found->seconds, .pbi_start_tvusec = found->microseconds
	};
	switch (fact) {
	case ' ': break;
	case 'i': ++info->pbi_pid; break;
	case 'p': ++info->pbi_ppid; break;
	case 'g': ++info->pbi_pgid; break;
	case 'u': ++info->pbi_uid; break;
	case 'r': ++info->pbi_ruid; break;
	case 's': ++info->pbi_start_tvsec; break;
	case 'm': ++info->pbi_start_tvusec; break;
	case 'z': info->pbi_status = (uint32_t)fault->value; break;
	default: abort();
	}
	errno = JUNK;
	return size;
}

int proc_listpids(uint32_t type, uint32_t group, void *buffer, int size)
{
	const Fault *fault = door(LISTPIDS);
	CHECK(type == PROC_PGRP_ONLY && group == (uint32_t)g.newborn.pid);
	const Snapshot *members = &g.group[g.calls[LISTPIDS] == 2];
	int bytes = members->count * 4;
	/* « negative », « odd », or none at all with its reason. */
	if (fault != NULL && fault->fact != 'o') {
		errno = (int)fault->value;
		return fault->fact == 'n' ? -1 : 0;
	}
	CHECK(bytes <= size);
	memcpy(buffer, members->pids, (size_t)bytes);
	/* Without a member, errno alone tells an empty group from a failure. */
	if (bytes > 0) errno = JUNK;
	return fault != NULL ? bytes + 1 : bytes;
}

int ergopti_process_exit_monitor_open(pid_t pid, int *error)
{
	say("monitor %d; ", pid);
	*error = 0;
	const Fault *fault = door(MONITOR_OPEN);
	if (fault != NULL) {
		*error = (int)fault->value;
		return -1;
	}
	return g.monitor;
}

static int inherit(void *lease, posix_spawn_file_actions_t *actions)
{
	ANSWER(INHERIT);
	CHECK(lease == &g_lease && actions == g.actions);
	say("inherit; ");
	if (g.exchange != NULL) g.exchange();
	return 0;
}

/* ===================================== */
/* ======= 3/ The five beginnings ======= */
/* ===================================== */

typedef enum Kind { PLAIN, WITH_TTY, WITH_SOURCE, QUERY, STREAM, KINDS } Kind;

/* Everything a caller gives to one of the five preparations. */
typedef struct Request {
	Kind kind;
	const char *path;
	char *const *arguments;
	char *const *environment;
	int first, second, third;
	ergopti_owned_stream_inheritance install;
	void *lease;
	Owner **owner;
} Request;

static Request request(Kind kind, Owner **owner)
{
	static const int descriptors[KINDS][3] = {
		{-1, -1, -1}, {TERMINAL, -1, -1}, {TERMINAL, SOURCE_FILE, -1}, {OUTPUT, ERRORS, -1},
		{INPUT, OUTPUT, ERRORS}
	};
	const int *given = descriptors[kind];
	return (Request){kind, PROGRAM_PATH, ARGUMENTS, ENVIRONMENT, given[0], given[1], given[2], inherit,
		&g_lease, owner};
}

static int __attribute__((noinline)) submit(const Request *asked)
{
	const char *path = asked->path;
	char *const *arguments = asked->arguments;
	char *const *environment = asked->environment;
	switch (asked->kind) {
	case PLAIN: return ergopti_owned_program_prepare(path, arguments, environment, asked->owner);
	case WITH_TTY:
		return ergopti_owned_program_prepare_with_tty(path, arguments, environment, asked->first, asked->owner);
	case WITH_SOURCE:
		return ergopti_owned_program_prepare_with_tty_source(path, arguments, environment, asked->first,
			asked->second, asked->owner);
	case QUERY:
		return ergopti_owned_query_prepare(path, arguments, environment, asked->first, asked->second,
			asked->owner);
	case STREAM:
		return ergopti_owned_stream_prepare(path, arguments, environment, asked->first, asked->second,
			asked->third, asked->install, asked->lease, asked->owner);
	default: abort();
	}
}

/* Fills the stack the next call will stand on. */
static void __attribute__((noinline)) soil(int byte)
{
	char stack[16384];
	memset(stack, byte, sizeof(stack));
	__asm__ volatile("" : : "r"(stack) : "memory");
}

/* What each beginning gives the child, in full. */
static const char *const STARTED[KINDS] = {
	"open 0 /dev/null both 0; open 1 /dev/null both 0; open 2 /dev/null both 0; spawn; monitor 700; ",
	"dup2 9 0; dup2 9 1; dup2 9 2; spawn; monitor 700; ",
	"dup2 9 0; dup2 9 1; dup2 9 2; dup2 8 3; spawn; monitor 700; ",
	"open 0 /dev/null read 0; dup2 6 1; dup2 7 2; spawn; monitor 700; ",
	"dup2 5 0; dup2 6 1; dup2 7 2; inherit; spawn; monitor 700; "
};

/* A refusal before the child exists leaves nothing at all. */
static void nothing_kept(Owner *owner)
{
	CHECK(owner == NULL && blocks_held() == 0);
	CHECK(g.attributes == NULL && g.actions == NULL);
	CHECK(strstr(g.asked, "spawn") == NULL && strstr(g.asked, "kill") == NULL);
	CHECK(strstr(g.asked, "close") == NULL && strstr(g.asked, "monitor") == NULL);
	g.asked[0] = '\0';
}

/* An owner whose child is suspended, or running, from one of the beginnings. */
static Owner *owned_from(Kind kind, bool active)
{
	begin();
	Owner *owner = NULL;
	Request asked = request(kind, &owner);
	CHECK(submit(&asked) == 0 && owner != NULL);
	if (active) {
		CHECK(ergopti_owned_program_activate(owner).active);
		process(CHILD)->status = RUNNING;
	}
	g.asked[0] = '\0';
	arm(SOUND, SOUND);
	return owner;
}

static Owner *owned(bool active)
{
	return owned_from(PLAIN, active);
}

static void group_is(Snapshot members)
{
	g.group[0] = g.group[1] = members;
}

/* The child ends, alone in its group. */
static void ends(int status)
{
	Process *child = process(g.newborn.pid);
	child->status = ZOMBIE;
	child->group = child->pid;
	group_is((Snapshot){1, {child->pid}});
	g.wait_status = status;
}

/* Brings any owner to its end: the debt is always payable. */
static void finish(Owner *owner)
{
	arm(SOUND, SOUND);
	g.asked[0] = '\0';
	*process(g.newborn.pid) = g.newborn;
	ends(0);
	Receipt receipt = ergopti_owned_program_poll(owner);
	CHECK(receipt.retired && receipt.error_code == 0 && receipt.status_valid && receipt.exit_status == 0);
	CHECK(ergopti_owned_program_destroy(&owner));
	CHECK(owner == NULL && blocks_held() == 0);
}

/* The last thing a finished owner did is to close its monitor, once. */
static void closes(const char *expected)
{
	const char *found = strstr(g.asked, "close");
	CHECK(strcmp(found == NULL ? "" : found, expected) == 0);
}

static void every_beginning(void)
{
	static const int dirt[] = {0x00, 0xff};
	for (Kind kind = 0; kind < KINDS; ++kind)
		for (size_t index = 0; index < 2; ++index) {
			ROW("kind %d, stack of %02x", kind, dirt[index]);
			begin();
			Owner *owner = NULL;
			/* The caller may reuse the text of its path at once. */
			char path[sizeof(PROGRAM_PATH)];
			strcpy(path, PROGRAM_PATH);
			Request asked = request(kind, &owner);
			asked.path = path;
			soil(dirt[index]);
			CHECK(submit(&asked) == 0);
			ASKED(STARTED[kind]);
			CHECK(owner != NULL && g.attributes == NULL && g.actions == NULL);
			memset(path, 'x', sizeof(path) - 1);
			Receipt receipt = ergopti_owned_program_activate(owner);
			CHECK(receipt.error_code == 0 && receipt.active && !receipt.cancelled);
			CHECK(!receipt.leader_exited && !receipt.retired && !receipt.status_valid);
			ASKED("kill 700 CONT; ");
			finish(owner);
			closes("close 40; ");
		}
}

/* ============================== */
/* ======= 4/ The refusals ======= */
/* ============================== */

static void refused_request(Request asked, int error)
{
	arm(SOUND, SOUND);
	CHECK(submit(&asked) == error);
	CHECK(g.calls[CALLOC] == 0);
	if (asked.owner != NULL && *asked.owner == NULL) nothing_kept(NULL);
	else CHECK(g.asked[0] == '\0' && blocks_held() == 0);
}

/* A request missing any part asks nothing of the kernel. */
static void every_missing_part(void)
{
	static char *const none[] = {NULL};
	for (Kind kind = 0; kind < KINDS; ++kind) {
		begin();
		Owner *owner = NULL;
		Owner *taken = (Owner *)&g_lease;
		Request whole = request(kind, &owner), asked;
		ROW("kind %d, no owner", kind);
		asked = whole; asked.owner = NULL; refused_request(asked, EINVAL);
		ROW("kind %d, an owner already", kind);
		asked = whole; asked.owner = &taken; refused_request(asked, EINVAL);
		CHECK(taken == (Owner *)&g_lease);
		ROW("kind %d, path", kind);
		asked = whole; asked.path = NULL; refused_request(asked, EINVAL);
		asked = whole; asked.path = ""; refused_request(asked, EINVAL);
		asked = whole; asked.path = "opt/tool"; refused_request(asked, EINVAL);
		asked = whole; asked.path = "./tool"; refused_request(asked, EINVAL);
		ROW("kind %d, arguments", kind);
		asked = whole; asked.arguments = NULL; refused_request(asked, EINVAL);
		asked = whole; asked.arguments = none; refused_request(asked, EINVAL);
		ROW("kind %d, environment", kind);
		asked = whole; asked.environment = NULL; refused_request(asked, EINVAL);
		/* Who does not lead its session could die with the group it signals. */
		ROW("kind %d, not a session leader", kind);
		process(SELF)->session = 300;
		refused_request(whole, EPERM);
	}
}

/* Which descriptors a beginning takes: the standard ones are never borrowed. */
typedef struct Borrowing {
	Kind kind;
	int first, second, third;
	int error;
} Borrowing;
static const Borrowing BORROWINGS[] = {
	{WITH_TTY, -1, 0, 0, EINVAL}, {WITH_TTY, 0, 0, 0, EINVAL}, {WITH_TTY, 2, 0, 0, EINVAL},
	{WITH_TTY, 3, 0, 0, 0}, {WITH_TTY, OUTPUT, 0, 0, EINVAL},
	/* Descriptor 3 is the child's own place for the source. */
	{WITH_SOURCE, 3, SOURCE_FILE, 0, EINVAL}, {WITH_SOURCE, 4, SOURCE_FILE, 0, 0},
	{WITH_SOURCE, TERMINAL, 3, 0, EINVAL}, {WITH_SOURCE, TERMINAL, 4, 0, 0},
	{WITH_SOURCE, OUTPUT, SOURCE_FILE, 0, EINVAL}, {WITH_SOURCE, TERMINAL, OUTPUT, 0, EINVAL},
	{QUERY, 2, ERRORS, 0, EINVAL}, {QUERY, 3, ERRORS, 0, 0}, {QUERY, OUTPUT, 2, 0, EINVAL},
	{QUERY, OUTPUT, 3, 0, 0}, {QUERY, SOURCE_FILE, ERRORS, 0, EINVAL}, {QUERY, OUTPUT, SOURCE_FILE, 0, EINVAL},
	{STREAM, 2, OUTPUT, ERRORS, EINVAL}, {STREAM, 3, OUTPUT, ERRORS, 0}, {STREAM, INPUT, 2, ERRORS, EINVAL},
	{STREAM, INPUT, 3, ERRORS, 0}, {STREAM, INPUT, OUTPUT, 2, EINVAL}, {STREAM, INPUT, OUTPUT, 3, 0},
	{STREAM, SOURCE_FILE, OUTPUT, ERRORS, EINVAL}, {STREAM, INPUT, SOURCE_FILE, ERRORS, EINVAL},
	{STREAM, INPUT, OUTPUT, SOURCE_FILE, EINVAL}
};

static void every_borrowed_descriptor(void)
{
	for (size_t index = 0; index < sizeof(BORROWINGS) / sizeof(BORROWINGS[0]); ++index) {
		const Borrowing *row = &BORROWINGS[index];
		ROW("borrowing %zu", index);
		begin();
		Owner *owner = NULL;
		Request asked = request(row->kind, &owner);
		asked.first = row->first;
		asked.second = row->second;
		asked.third = row->third;
		/* Each low descriptor is what its place wants, so that only its number can refuse it. */
		int given[] = {row->first, row->second, row->third};
		for (int place = 0; place < 3; ++place) {
			if (given[place] < 0 || given[place] > 4) continue;
			bool source = row->kind == WITH_SOURCE && place == 1;
			g.descriptors[given[place]].terminal = row->kind == WITH_TTY || (row->kind == WITH_SOURCE && !source);
			if (source) g.descriptors[given[place]].mode = S_IFREG | 0600;
			if (row->kind == STREAM && place == 0) g.descriptors[given[place]].flags = O_RDONLY;
		}
		if (row->error != 0) refused_request(asked, row->error);
		else {
			CHECK(submit(&asked) == 0);
			finish(owner);
		}
	}
}

/* One change to the three pipes of a stream, before or after they were looked at. */
typedef struct Pipes {
	int descriptor;
	char fact;
	long value;
	int before;
	int after;
} Pipes;
static const Pipes PIPES[] = {
	/* Its input is read only, its outputs written only. */
	{INPUT, 'f', O_WRONLY, EINVAL, ESTALE}, {INPUT, 'f', O_RDWR, EINVAL, ESTALE},
	{OUTPUT, 'f', O_RDONLY, EINVAL, ESTALE}, {OUTPUT, 'f', O_RDWR, EINVAL, ESTALE},
	{ERRORS, 'f', O_RDONLY, EINVAL, ESTALE}, {ERRORS, 'f', O_RDWR, EINVAL, ESTALE},
	/* The other flags are free, but may not change under the module. */
	{INPUT, 'f', O_RDONLY, 0, ESTALE}, {OUTPUT, 'f', O_WRONLY, 0, ESTALE},
	{ERRORS, 'f', O_WRONLY | O_NONBLOCK, 0, ESTALE},
	/* The same number on another device is another pipe; another device later is an exchange. */
	{INPUT, 'd', 8, 0, ESTALE}, {OUTPUT, 'd', 8, 0, ESTALE}, {ERRORS, 'd', 8, 0, ESTALE},
	{INPUT, 'i', 555, 0, ESTALE}, {OUTPUT, 'i', 555, 0, ESTALE}, {ERRORS, 'i', 555, 0, ESTALE}
};
static const Pipes *g_change;

static void change_pipes(void)
{
	Descriptor *changed = &g.descriptors[g_change->descriptor];
	switch (g_change->fact) {
	case 'f': changed->flags = (int)g_change->value; break;
	case 'd': changed->device = (dev_t)g_change->value; break;
	case 'i': changed->inode = (ino_t)g_change->value; break;
	default: abort();
	}
}

static void every_pipe_of_a_stream(void)
{
	for (size_t index = 0; index < sizeof(PIPES) / sizeof(PIPES[0]); ++index) {
		g_change = &PIPES[index];
		ROW("pipes %zu, before", index);
		begin();
		Owner *owner = NULL;
		Request asked = request(STREAM, &owner);
		change_pipes();
		if (g_change->before != 0) refused_request(asked, g_change->before);
		else {
			CHECK(submit(&asked) == 0);
			finish(owner);
		}
		ROW("pipes %zu, after", index);
		begin();
		owner = NULL;
		g.exchange = change_pipes;
		CHECK(submit(&asked) == g_change->after);
		CHECK(g.calls[INHERIT] == 1);
		nothing_kept(owner);
	}
}

/* One pipe in two places would let the child talk to itself. Whether macOS gives both ends of a
 * pipe one number stays a hardware check; two descriptors of one end have the same everywhere. */
static void a_stream_has_three_pipes(void)
{
	static const int pairs[][2] = {{INPUT, OUTPUT}, {INPUT, ERRORS}, {OUTPUT, ERRORS}};
	for (size_t index = 0; index < 3; ++index) {
		const int *pair = pairs[index];
		ROW("pair %zu, one descriptor", index);
		begin();
		Owner *owner = NULL;
		Request whole = request(STREAM, &owner), asked = whole;
		int *places[] = {&asked.first, &asked.second, &asked.third};
		for (int place = 0; place < 3; ++place) if (*places[place] == pair[1]) *places[place] = pair[0];
		refused_request(asked, EINVAL);
		/* By its number alone: what the kernel would say of it does not matter. */
		arm(FAILS(FCNTL, 1, FAILURE), SOUND);
		CHECK(submit(&asked) == EINVAL);
		nothing_kept(owner);
		ROW("pair %zu, two descriptors of one pipe", index);
		Descriptor *second = &g.descriptors[pair[1]];
		second->inode = g.descriptors[pair[0]].inode;
		refused_request(whole, EINVAL);
		ROW("pair %zu, one number on two devices", index);
		second->device = 8;
		arm(SOUND, SOUND);
		CHECK(submit(&whole) == 0);
		finish(owner);
	}
	/* What the child inherits needs both its function and what it is about. */
	begin();
	Owner *owner = NULL;
	Request asked = request(STREAM, &owner);
	asked.install = NULL;
	refused_request(asked, EINVAL);
	asked = request(STREAM, &owner);
	asked.lease = NULL;
	refused_request(asked, EINVAL);
}

/* ================================================= */
/* ======= 5/ Every system call of a beginning ======= */
/* ================================================= */

#define MASK(kind) (1u << (kind))
enum { ALL = 31 };

/* The calls of some beginnings, from one number to another, and what each says when it fails. */
typedef struct Failing {
	unsigned kinds;
	Call call;
	int first, last;
	int error;
} Failing;
static const Failing FAILING[] = {
	{ALL, CALLOC, 1, 4, ENOMEM}, {ALL, STRDUP, 1, 1, ENOMEM}, {ALL, STAT, 1, 1, FAILURE},
	{ALL, SYSCTL, 1, 1, FAILURE}, {ALL, ATTR_INIT, 1, 1, FAILURE}, {ALL, ACTIONS_INIT, 1, 1, FAILURE},
	{ALL, SETFLAGS, 1, 1, FAILURE}, {ALL, SETPGROUP, 1, 1, FAILURE}, {ALL, SETSIGDEFAULT, 1, 1, FAILURE},
	{ALL, SETSIGMASK, 1, 1, FAILURE}, {ALL, SPAWN, 1, 1, FAILURE},
	{MASK(PLAIN), ADDOPEN, 1, 3, FAILURE}, {MASK(QUERY), ADDOPEN, 1, 1, FAILURE},
	{MASK(WITH_TTY) | MASK(STREAM), ADDDUP2, 1, 3, FAILURE}, {MASK(WITH_SOURCE), ADDDUP2, 1, 4, FAILURE},
	{MASK(QUERY), ADDDUP2, 1, 2, FAILURE}, {MASK(STREAM), INHERIT, 1, 1, FAILURE},
	{MASK(WITH_TTY) | MASK(WITH_SOURCE), ISATTY, 1, 1, EINVAL},
	/* A descriptor nobody can look at is a bad request; one that was good before, a failure. */
	{MASK(WITH_SOURCE), FSTAT, 1, 1, EINVAL}, {MASK(QUERY), FSTAT, 1, 2, EINVAL},
	{MASK(STREAM), FSTAT, 1, 3, EINVAL}, {MASK(STREAM), FSTAT, 4, 6, FAILURE},
	{MASK(STREAM), FCNTL, 1, 3, FAILURE}, {MASK(STREAM), FCNTL, 4, 6, ESTALE}
};

static void every_failing_call(void)
{
	for (size_t index = 0; index < sizeof(FAILING) / sizeof(FAILING[0]); ++index) {
		const Failing *row = &FAILING[index];
		for (Kind kind = 0; kind < KINDS; ++kind) {
			if ((row->kinds & MASK(kind)) == 0) continue;
			for (int at = row->first; at <= row->last; ++at) {
				ROW("kind %d, row %zu, call %d", kind, index, at);
				begin();
				Owner *owner = NULL;
				Request asked = request(kind, &owner);
				arm(FAILS(row->call, at, FAILURE), SOUND);
				CHECK(submit(&asked) == row->error);
				CHECK(g.calls[row->call] >= at);
				nothing_kept(owner);
			}
		}
	}
}

/* The first failure is the one told: the pipes are not looked at again after it. */
static void the_first_failure_is_told(void)
{
	static const Call first[] = {SETFLAGS, SETPGROUP, SETSIGDEFAULT, SETSIGMASK, ADDDUP2, INHERIT};
	for (size_t index = 0; index < sizeof(first) / sizeof(first[0]); ++index) {
		ROW("failure %zu", index);
		begin();
		Owner *owner = NULL;
		Request asked = request(STREAM, &owner);
		arm(FAILS(first[index], 1, FAILURE), FAILS(FSTAT, 4, EIO));
		CHECK(submit(&asked) == FAILURE);
		nothing_kept(owner);
	}
}

/* What the kernel says of the most processes it runs: the census must hold them all. */
typedef struct Limit {
	char fact;
	int value;
	int error;
} Limit;
static const Limit LIMITS[] = {
	{0, 0, EOVERFLOW}, {0, -1, EOVERFLOW}, {0, INT_MIN, EOVERFLOW}, {0, 1, 0}, {0, 4, 0}, {'b', 4, EOVERFLOW},
	/* It says it answered, and did not. */
	{'q', 4, EOVERFLOW},
	/* The size in bytes, twenty more processes included, must fit an int: these are tried, and the
	 * memory is missing. */
	{0, 536870891, ENOMEM}, {0, 536870892, EOVERFLOW}, {0, INT_MAX, EOVERFLOW}
};

static void every_limit_of_processes(void)
{
	for (Kind kind = 0; kind < KINDS; ++kind)
		for (size_t index = 0; index < sizeof(LIMITS) / sizeof(LIMITS[0]); ++index) {
			const Limit *row = &LIMITS[index];
			ROW("kind %d, limit %zu", kind, index);
			begin();
			g.max_processes = row->value;
			Owner *owner = NULL;
			Request asked = request(kind, &owner);
			arm(row->fact != 0 ? LIES(SYSCTL, 1, row->fact) : SOUND, SOUND);
			CHECK(submit(&asked) == row->error);
			if (row->error != 0) nothing_kept(owner);
			else finish(owner);
		}
}

static void only_a_regular_file_is_started(void)
{
	for (Kind kind = 0; kind < KINDS; ++kind) {
		ROW("kind %d", kind);
		begin();
		g.file.st_mode = S_IFDIR | 0755;
		Owner *owner = NULL;
		Request asked = request(kind, &owner);
		CHECK(submit(&asked) == EINVAL);
		nothing_kept(owner);
	}
}

/* The child exists: whatever is wrong then, its owner is given and the child killed. */
static const struct { Fault fault; int error; const char *asked; } BORN_WRONG[] = {
	{{PIDINFO, 1, 0, FAILURE}, FAILURE, "killpg 700 KILL; "}, {{PIDINFO, 1, 'i', 0}, EPROTO, "killpg 700 KILL; "},
	{{PIDINFO, 1, 'p', 0}, EPROTO, "killpg 700 KILL; "}, {{PIDINFO, 1, 'g', 0}, EPROTO, "killpg 700 KILL; "},
	{{GETSID, 2, 'v', 300}, EPROTO, "killpg 700 KILL; "},
	{{MONITOR_OPEN, 1, 0, FAILURE}, FAILURE, "monitor 700; killpg 700 KILL; "}
};

static void a_child_born_wrong_is_killed(void)
{
	for (Kind kind = 0; kind < KINDS; ++kind)
		for (size_t index = 0; index < sizeof(BORN_WRONG) / sizeof(BORN_WRONG[0]); ++index) {
			ROW("kind %d, wrong %zu", kind, index);
			begin();
			Owner *owner = NULL;
			Request asked = request(kind, &owner);
			arm(BORN_WRONG[index].fault, SOUND);
			CHECK(submit(&asked) == BORN_WRONG[index].error);
			CHECK(owner != NULL && g.attributes == NULL && g.actions == NULL);
			const char *after = strstr(g.asked, "spawn; ");
			CHECK(after != NULL && strcmp(after + 7, BORN_WRONG[index].asked) == 0);
			g.asked[0] = '\0';
			/* Killed once: asking again only repeats why. */
			Receipt receipt = ergopti_owned_program_cancel(owner);
			ASKED("");
			CHECK(receipt.error_code == BORN_WRONG[index].error && receipt.cancelled && !receipt.active);
			CHECK(ergopti_owned_program_prepared_identity(owner).error_code == EINVAL);
			CHECK(!ergopti_owned_program_activate(owner).active);
			ASKED("");
			finish(owner);
			/* It has no monitor to close. */
			closes("");
		}
}

/* ================================ */
/* ======= 6/ The identities ======= */
/* ================================ */

static void observed(Observation seen, pid_t pid, pid_t group, bool nonlive)
{
	CHECK(seen.error_code == 0 && seen.process_id == pid && seen.process_group_id == group);
	CHECK(seen.start_seconds == 1000 && seen.start_microseconds == 250 && seen.nonlive == nonlive);
}

static void unseen(Observation seen, int error)
{
	CHECK(seen.error_code == error && seen.process_id == 0 && seen.process_group_id == 0);
	CHECK(seen.start_seconds == 0 && seen.start_microseconds == 0 && !seen.nonlive);
}

static void any_process_is_observed(void)
{
	/* The last one is made of four equal bytes, as memory filled with ones would be. */
	static const pid_t pids[] = {1, CHILD, 0x01010101};
	for (size_t index = 0; index < 3; ++index) {
		ROW("process %d", pids[index]);
		begin();
		Process *seen = add((Process){pids[index], PARENT, 650, 300, RUNNING, USER, USER, 1000, 250});
		observed(ergopti_owned_program_observe(pids[index]), pids[index], 650, false);
		seen->status = STOPPED;
		observed(ergopti_owned_program_observe(pids[index]), pids[index], 650, false);
		seen->status = ZOMBIE;
		observed(ergopti_owned_program_observe(pids[index]), pids[index], 650, true);
		unseen(ergopti_owned_program_observe(9999), ESRCH);
		static const struct { Fault fault; int error; } answers[] = {
			{{PIDINFO, 1, 0, FAILURE}, FAILURE}, {{PIDINFO, 1, 0, 0}, EIO}, {{PIDINFO, 1, 'b', 0}, EIO},
			{{PIDINFO, 1, 'i', 0}, EPROTO}
		};
		for (size_t row = 0; row < sizeof(answers) / sizeof(answers[0]); ++row) {
			ROW("process %d, answer %zu", pids[index], row);
			arm(answers[row].fault, SOUND);
			unseen(ergopti_owned_program_observe(pids[index]), answers[row].error);
		}
		/* What an earlier look left in memory is no answer. Nothing may run between the two, or it
		 * would write over that memory. */
		ROW("process %d, silent", pids[index]);
		arm(LIES(PIDINFO, 2, 'q'), SOUND);
		Observation first = ergopti_owned_program_observe(pids[index]);
		Observation second = ergopti_owned_program_observe(pids[index]);
		observed(first, pids[index], 650, true);
		unseen(second, EPROTO);
		ASKED("");
	}
}

typedef Observation (*Look)(Owner *owner);
static const Look LOOKS[] = {ergopti_owned_program_prepared_identity, ergopti_owned_program_active_identity};

/* A false fact refuses the identity, and costs the caller nothing: the next look sees the child. */
static void only_the_exact_child_is_identified(void)
{
	static const struct { Fault fault; int error; } answers[] = {
		{{PIDINFO, 1, 0, FAILURE}, FAILURE}, {{PIDINFO, 1, 'i', 0}, EPROTO}, {{PIDINFO, 1, 's', 0}, ESTALE},
		{{PIDINFO, 1, 'm', 0}, ESTALE}, {{PIDINFO, 1, 'p', 0}, ESTALE}, {{PIDINFO, 1, 'g', 0}, ESTALE},
		{{PIDINFO, 1, 'u', 0}, ESTALE}, {{PIDINFO, 1, 'r', 0}, ESTALE}, {{PIDINFO, 1, 'z', ZOMBIE}, ESTALE},
		{{GETSID, 1, 'v', 300}, ESTALE}
	};
	for (int active = 0; active < 2; ++active) {
		ROW("active %d", active);
		Owner *owner = owned(active);
		observed(LOOKS[active](owner), CHILD, CHILD, false);
		/* The other name is for the other state. */
		unseen(LOOKS[!active](owner), EINVAL);
		unseen(LOOKS[active](NULL), EINVAL);
		for (size_t index = 0; index < sizeof(answers) / sizeof(answers[0]); ++index) {
			ROW("active %d, answer %zu", active, index);
			arm(answers[index].fault, SOUND);
			unseen(LOOKS[active](owner), answers[index].error);
		}
		arm(SOUND, SOUND);
		/* Suspended is how a prepared child is, and how a running one is not. */
		process(CHILD)->status = active ? STOPPED : RUNNING;
		unseen(LOOKS[active](owner), ESTALE);
		process(CHILD)->status = active ? 1 : STOPPED;
		observed(LOOKS[active](owner), CHILD, CHILD, false);
		ASKED("");
		finish(owner);
	}
}

/* A second has a million microseconds: more is no time at all. */
static void a_birth_is_a_real_time(void)
{
	for (int active = 0; active < 2; ++active)
		for (uint64_t time = 999999; time <= 1000001; ++time) {
			ROW("active %d, %d microseconds", active, (int)time);
			begin();
			g.newborn.microseconds = time;
			Owner *owner = NULL;
			Request asked = request(PLAIN, &owner);
			CHECK(submit(&asked) == 0);
			if (active) {
				CHECK(ergopti_owned_program_activate(owner).active);
				process(CHILD)->status = RUNNING;
			}
			Observation seen = LOOKS[active](owner);
			CHECK(seen.error_code == (time < 1000000 ? 0 : ESTALE));
			CHECK(seen.start_microseconds == (time < 1000000 ? time : 0));
			finish(owner);
		}
}

/* An owner past its state gives no identity and starts nothing. */
static void no_identity_after_the_state(void)
{
	for (int active = 0; active < 2; ++active) {
		ROW("active %d, cancelled", active);
		Owner *owner = owned(active);
		ergopti_owned_program_cancel(owner);
		unseen(LOOKS[active](owner), EINVAL);
		finish(owner);
		ROW("active %d, exited beside a live member", active);
		owner = owned(active);
		add((Process){701, CHILD, CHILD, SESSION, RUNNING, USER, USER, 1001, 1});
		ends(0);
		group_is((Snapshot){2, {CHILD, 701}});
		Receipt receipt = ergopti_owned_program_poll(owner);
		CHECK(receipt.leader_exited && !receipt.retired && receipt.error_code == 0);
		/* Only what the module noted can refuse it: the kernel shows a sound child again. */
		process(CHILD)->status = active ? RUNNING : STOPPED;
		unseen(LOOKS[active](owner), EINVAL);
		finish(owner);
		ROW("active %d, after an error", active);
		owner = owned(active);
		arm(FAILS(PIDINFO, 1, FAILURE), SOUND);
		CHECK(ergopti_owned_program_poll(owner).error_code == FAILURE);
		unseen(LOOKS[active](owner), EINVAL);
		/* A sound look forgets the error. */
		CHECK(ergopti_owned_program_poll(owner).error_code == 0);
		observed(LOOKS[active](owner), CHILD, CHILD, false);
		finish(owner);
	}
}

/* Descriptor 0 is a monitor like another; none at all is not. */
static void a_monitor_is_needed(void)
{
	for (int active = 0; active < 2; ++active) {
		begin();
		g.monitor = 0;
		Owner *owner = NULL;
		Request asked = request(PLAIN, &owner);
		CHECK(submit(&asked) == 0);
		if (active) {
			CHECK(ergopti_owned_program_activate(owner).active);
			process(CHILD)->status = RUNNING;
		}
		observed(LOOKS[active](owner), CHILD, CHILD, false);
		finish(owner);
		closes("close 0; ");
	}
	/* A monitor that is missing without a reason. */
	begin();
	Owner *owner = NULL;
	Request asked = request(PLAIN, &owner);
	arm(FAILS(MONITOR_OPEN, 1, 0), SOUND);
	CHECK(submit(&asked) == 0);
	g.asked[0] = '\0';
	unseen(ergopti_owned_program_prepared_identity(owner), EINVAL);
	Receipt receipt = ergopti_owned_program_activate(owner);
	CHECK(receipt.error_code == EINVAL && !receipt.active);
	ASKED("");
	finish(owner);
	closes("");
}

/* A child is never process 0, which is the kernel; process 1 is one like another. */
static void a_child_has_a_number(void)
{
	static Owner *kept[2];
	for (pid_t pid = 0; pid < 2; ++pid)
		for (int active = 0; active < 2; ++active) {
			ROW("process %d, active %d", pid, active);
			begin();
			g.newborn.pid = g.newborn.group = pid;
			Owner *owner = NULL;
			Request asked = request(PLAIN, &owner);
			CHECK(submit(&asked) == 0);
			if (active) {
				CHECK(ergopti_owned_program_activate(owner).active);
				process(pid)->status = RUNNING;
			}
			if (pid == 0) {
				unseen(LOOKS[active](owner), EINVAL);
				kept[active] = owner;
				continue;
			}
			observed(LOOKS[active](owner), pid, pid, false);
			finish(owner);
		}
	CHECK(kept[0] != NULL && kept[1] != NULL);
}

/* ============================= */
/* ======= 7/ The start ======= */
/* ============================= */

/* A child that is no longer the one prepared, or its program, never runs: it is killed. */
static void only_the_prepared_child_runs(void)
{
	static const struct { Fault fault; char file; int error; const char *asked; } rows[] = {
		{{PIDINFO, 1, 0, FAILURE}, 0, FAILURE, "killpg 700 KILL; "},
		{{PIDINFO, 1, 's', 0}, 0, EPROTO, "killpg 700 KILL; "},
		{{PIDINFO, 1, 'm', 0}, 0, EPROTO, "killpg 700 KILL; "},
		{{PIDINFO, 1, 'g', 0}, 0, EPROTO, "killpg 700 KILL; "},
		{{PIDINFO, 1, 'z', RUNNING}, 0, EPROTO, "killpg 700 KILL; "},
		{{PIDINFO, 1, 'z', ZOMBIE}, 0, EPROTO, "killpg 700 KILL; "},
		{{STAT, 1, 0, FAILURE}, 0, FAILURE, "killpg 700 KILL; "},
		{{NONE, 0, 0, 0}, 'd', ESTALE, "killpg 700 KILL; "}, {{NONE, 0, 0, 0}, 'i', ESTALE, "killpg 700 KILL; "},
		{{NONE, 0, 0, 0}, 's', ESTALE, "killpg 700 KILL; "}, {{NONE, 0, 0, 0}, 'm', ESTALE, "killpg 700 KILL; "},
		{{NONE, 0, 0, 0}, 'n', ESTALE, "killpg 700 KILL; "},
		{{KILL, 1, 0, FAILURE}, 0, FAILURE, "kill 700 CONT; killpg 700 KILL; "}
	};
	for (size_t index = 0; index < sizeof(rows) / sizeof(rows[0]); ++index) {
		ROW("start %zu", index);
		Owner *owner = owned(false);
		switch (rows[index].file) {
		case 0: break;
		case 'd': ++g.file.st_dev; break;
		case 'i': ++g.file.st_ino; break;
		case 's': ++g.file.st_size; break;
		case 'm': ++g.file.st_mtim.tv_sec; break;
		case 'n': ++g.file.st_mtim.tv_nsec; break;
		default: abort();
		}
		arm(rows[index].fault, SOUND);
		Receipt receipt = ergopti_owned_program_activate(owner);
		ASKED(rows[index].asked);
		CHECK(receipt.error_code == rows[index].error && !receipt.active && receipt.cancelled);
		CHECK(!receipt.leader_exited && !receipt.retired && !receipt.status_valid);
		finish(owner);
	}
}

/* Starting is for once, before anything else happened. */
static void a_start_out_of_turn_does_nothing(void)
{
	CHECK(ergopti_owned_program_activate(NULL).error_code == EINVAL);
	ROW("twice");
	Owner *owner = owned(true);
	/* Even a child that looks suspended again. */
	process(CHILD)->status = STOPPED;
	Receipt receipt = ergopti_owned_program_activate(owner);
	ASKED("");
	CHECK(receipt.error_code == EINVAL && receipt.active && !receipt.cancelled);
	finish(owner);
	ROW("cancelled");
	owner = owned(false);
	ergopti_owned_program_cancel(owner);
	g.asked[0] = '\0';
	receipt = ergopti_owned_program_activate(owner);
	ASKED("");
	CHECK(receipt.error_code == EINVAL && !receipt.active);
	finish(owner);
	ROW("after an error");
	owner = owned(false);
	arm(FAILS(PIDINFO, 1, FAILURE), SOUND);
	ergopti_owned_program_poll(owner);
	receipt = ergopti_owned_program_activate(owner);
	ASKED("");
	CHECK(receipt.error_code == EINVAL && !receipt.active && !receipt.cancelled);
	finish(owner);
	/* A number already reaped may belong to anybody: nothing is asked of it. */
	ROW("retired");
	owner = owned(false);
	ends(0);
	CHECK(ergopti_owned_program_poll(owner).retired);
	g.asked[0] = '\0';
	*process(CHILD) = g.newborn;
	receipt = ergopti_owned_program_activate(owner);
	CHECK(receipt.error_code == EINVAL && !receipt.active && receipt.retired);
	receipt = ergopti_owned_program_cancel(owner);
	CHECK(!receipt.cancelled && receipt.retired);
	receipt = ergopti_owned_program_poll(owner);
	CHECK(receipt.retired && receipt.leader_exited && receipt.status_valid);
	ASKED("");
	CHECK(ergopti_owned_program_destroy(&owner));
}

static void a_stream_is_asked_to_stop(void)
{
	Owner *owner = owned(false);
	CHECK(ergopti_owned_program_request_stream_stop(owner) == EINVAL);
	CHECK(ergopti_owned_program_request_stream_stop(NULL) == EINVAL);
	ASKED("");
	finish(owner);
	owner = owned(true);
	CHECK(ergopti_owned_program_request_stream_stop(owner) == 0);
	ASKED("kill 700 TERM; ");
	arm(LIES(PIDINFO, 1, 's'), SOUND);
	CHECK(ergopti_owned_program_request_stream_stop(owner) == ESTALE);
	ASKED("");
	arm(FAILS(KILL, 1, FAILURE), SOUND);
	CHECK(ergopti_owned_program_request_stream_stop(owner) == FAILURE);
	ASKED("kill 700 TERM; ");
	/* It is a request: neither a cancellation nor its delay has begun. */
	g.now.tv_sec += 60;
	Receipt receipt = ergopti_owned_program_poll(owner);
	CHECK(receipt.active && !receipt.cancelled && receipt.error_code == 0);
	ASKED("");
	finish(owner);
}

/* =================================== */
/* ======= 8/ The cancellation ======= */
/* =================================== */

static void a_cancellation_signals_the_group_once(void)
{
	CHECK(ergopti_owned_program_cancel(NULL).error_code == EINVAL);
	static const struct { bool active; int error; int told; const char *asked; } rows[] = {
		{true, 0, 0, "killpg 700 TERM; "}, {false, 0, 0, "killpg 700 KILL; "},
		/* Nobody left in the group is no failure. */
		{true, ESRCH, 0, "killpg 700 TERM; "}, {false, ESRCH, 0, "killpg 700 KILL; "},
		{true, FAILURE, FAILURE, "killpg 700 TERM; "}, {false, FAILURE, FAILURE, "killpg 700 KILL; "},
		{true, EPERM, EPERM, "killpg 700 TERM; "}
	};
	for (size_t index = 0; index < sizeof(rows) / sizeof(rows[0]); ++index) {
		ROW("cancellation %zu", index);
		Owner *owner = owned(rows[index].active);
		arm(rows[index].error != 0 ? FAILS(KILLPG, EVERY, rows[index].error) : SOUND, SOUND);
		Receipt receipt = ergopti_owned_program_cancel(owner);
		ASKED(rows[index].asked);
		CHECK(receipt.error_code == rows[index].told && receipt.cancelled);
		CHECK(receipt.active == rows[index].active && !receipt.retired);
		receipt = ergopti_owned_program_cancel(owner);
		ASKED("");
		CHECK(receipt.error_code == rows[index].told && receipt.cancelled);
		finish(owner);
	}
}

/* Fifty milliseconds from a cancellation at 10.98 s: before, the program may still end by itself. */
static void a_kill_follows_the_delay(void)
{
	static const struct { long seconds, nanoseconds; const char *asked; } rows[] = {
		{10, 980000000, ""}, {10, 990000000, ""}, {11, 20000000, ""}, {11, 29999999, ""},
		{11, 30000000, "killpg 700 KILL; "}, {11, 30000001, "killpg 700 KILL; "},
		{12, 980000000, "killpg 700 KILL; "}, {20, 0, "killpg 700 KILL; "}
	};
	for (size_t index = 0; index < sizeof(rows) / sizeof(rows[0]); ++index) {
		ROW("time %zu", index);
		Owner *owner = owned(true);
		ergopti_owned_program_cancel(owner);
		g.asked[0] = '\0';
		g.now = (struct timespec){rows[index].seconds, rows[index].nanoseconds};
		Receipt receipt = ergopti_owned_program_poll(owner);
		ASKED(rows[index].asked);
		CHECK(receipt.error_code == 0 && receipt.cancelled && receipt.active && !receipt.leader_exited);
		CHECK(g.calls[LISTPIDS] == 0);
		finish(owner);
	}
	/* Without a clock nothing proves the delay still runs: the child does not outlive that. */
	for (int late = 0; late < 2; ++late) {
		ROW("no clock at the %s", late ? "poll" : "cancellation");
		Owner *owner = owned(true);
		if (!late) arm(FAILS(CLOCK, 1, FAILURE), SOUND);
		ergopti_owned_program_cancel(owner);
		g.asked[0] = '\0';
		if (late) arm(FAILS(CLOCK, 1, FAILURE), SOUND);
		CHECK(ergopti_owned_program_poll(owner).error_code == 0);
		ASKED("killpg 700 KILL; ");
		finish(owner);
	}
	ROW("the kill fails");
	Owner *owner = owned(true);
	ergopti_owned_program_cancel(owner);
	g.now.tv_sec = 20;
	arm(FAILS(KILLPG, EVERY, EPERM), SOUND);
	CHECK(ergopti_owned_program_poll(owner).error_code == EPERM);
	/* A group of dead members only refuses the signal: settling it clears that. */
	ends(0);
	g.asked[0] = '\0';
	Receipt receipt = ergopti_owned_program_poll(owner);
	ASKED("killpg 700 KILL; wait 700; ");
	CHECK(receipt.retired && receipt.error_code == 0);
	CHECK(ergopti_owned_program_destroy(&owner));
}

/* A child gone to another group is no longer in the one signaled: it is signaled itself. */
static void a_child_that_left_its_group(void)
{
	ROW("not cancelled");
	Owner *owner = owned(true);
	process(CHILD)->group = 650;
	Receipt receipt = ergopti_owned_program_poll(owner);
	/* Its own group is empty, and it lives: there is nothing to settle. */
	CHECK(receipt.error_code == 0 && !receipt.leader_exited && !receipt.retired);
	CHECK(g.calls[LISTPIDS] == 0);
	ASKED("");
	ROW("canceled while it runs");
	ergopti_owned_program_cancel(owner);
	g.asked[0] = '\0';
	CHECK(ergopti_owned_program_poll(owner).error_code == 0);
	ASKED("kill 700 TERM; ");
	g.now.tv_sec = 20;
	CHECK(ergopti_owned_program_poll(owner).error_code == 0);
	ASKED("killpg 700 KILL; kill 700 KILL; ");
	arm(FAILS(KILL, 1, FAILURE), SOUND);
	CHECK(ergopti_owned_program_poll(owner).error_code == FAILURE);
	g.asked[0] = '\0';
	/* Dead, it needs no signal of its own. */
	process(CHILD)->status = ZOMBIE;
	receipt = ergopti_owned_program_poll(owner);
	ASKED("killpg 700 KILL; wait 700; ");
	CHECK(receipt.retired);
	CHECK(ergopti_owned_program_destroy(&owner));
	ROW("canceled before it ran");
	owner = owned(false);
	process(CHILD)->group = 650;
	ergopti_owned_program_cancel(owner);
	g.asked[0] = '\0';
	CHECK(ergopti_owned_program_poll(owner).error_code == 0);
	ASKED("kill 700 KILL; ");
	finish(owner);
}

/* =============================== */
/* ======= 9/ The settling ======= */
/* =============================== */

static void a_poll_knows_its_child(void)
{
	CHECK(ergopti_owned_program_poll(NULL).error_code == EINVAL);
	static const struct { Fault fault; int error; } rows[] = {
		{{PIDINFO, 1, 0, FAILURE}, FAILURE}, {{PIDINFO, 1, 0, ESRCH}, ESRCH}, {{PIDINFO, 1, 'i', 0}, EPROTO},
		{{PIDINFO, 1, 's', 0}, ESTALE}, {{PIDINFO, 1, 'm', 0}, ESTALE}
	};
	for (size_t index = 0; index < sizeof(rows) / sizeof(rows[0]); ++index) {
		ROW("poll %zu", index);
		Owner *owner = owned(true);
		ends(0);
		arm(rows[index].fault, SOUND);
		Receipt receipt = ergopti_owned_program_poll(owner);
		ASKED("");
		CHECK(receipt.error_code == rows[index].error && !receipt.leader_exited && !receipt.retired);
		CHECK(receipt.active && !receipt.status_valid && receipt.exit_status == 0);
		finish(owner);
	}
}

/* The first look after the start failed: a later one takes the child if it is ours, for good. */
static void a_child_identified_late(void)
{
	begin();
	Owner *owner = NULL;
	Request asked = request(PLAIN, &owner);
	arm(FAILS(PIDINFO, 1, FAILURE), SOUND);
	CHECK(submit(&asked) == FAILURE && owner != NULL);
	g.asked[0] = '\0';
	process(CHILD)->parent = 1;
	Receipt receipt = ergopti_owned_program_poll(owner);
	CHECK(receipt.error_code == ECHILD && !receipt.leader_exited && !receipt.retired);
	arm(FAILS(PIDINFO, 1, FAILURE), SOUND);
	CHECK(ergopti_owned_program_poll(owner).error_code == FAILURE);
	process(CHILD)->parent = SELF;
	CHECK(ergopti_owned_program_poll(owner).error_code == 0);
	CHECK(ergopti_owned_program_poll(owner).error_code == 0);
	arm(LIES(PIDINFO, 1, 's'), SOUND);
	CHECK(ergopti_owned_program_poll(owner).error_code == ESTALE);
	/* Known now, it needs no second proof of its parent. */
	arm(LIES(PIDINFO, 1, 'p'), SOUND);
	CHECK(ergopti_owned_program_poll(owner).error_code == 0);
	finish(owner);
}

/* The group is dead when two complete looks agree on the same dead members. In the group
 * {650, 700, 701}, looks 2 to 4 at a process are the first snapshot, 5 to 7 the second. */
typedef struct Census {
	const char *name;
	Snapshot first, second;
	Fault fault;
	int error;
	bool settled;
} Census;
#define THREE {3, {650, 700, 701}}
static const Census CENSUSES[] = {
	{"alone", {1, {700}}, {1, {700}}, {NONE}, 0, true},
	{"three dead", THREE, THREE, {NONE}, 0, true},
	/* The kernel lists them in no order. */
	{"another order", {3, {701, 650, 700}}, {3, {650, 701, 700}}, {NONE}, 0, true},
	{"nobody", {0}, {0}, {NONE}, 0, true},
	{"process 1", {2, {700, 1}}, {2, {1, 700}}, {NONE}, 0, true},
	{"one gone", THREE, {2, {650, 700}}, {NONE}, 0, false},
	{"one more", {2, {650, 700}}, THREE, {NONE}, 0, false},
	{"all gone", THREE, {0}, {NONE}, 0, false},
	{"the first replaced", THREE, {3, {651, 700, 701}}, {NONE}, 0, false},
	{"the last replaced", THREE, {3, {650, 700, 702}}, {NONE}, 0, false},
	/* Whether the newcomer can be looked at does not matter: the group is another one. */
	{"the first replaced by a secret", THREE, {3, {651, 700, 701}}, {PIDINFO, 5, 0, EPERM}, 0, false},
	{"the last replaced by a secret", THREE, {3, {650, 700, 702}}, {PIDINFO, 7, 0, EPERM}, 0, false},
	{"process 0", {2, {700, 0}}, {2, {700, 0}}, {NONE}, EPROTO, false},
	{"a negative process", {2, {700, -5}}, {2, {700, -5}}, {NONE}, EPROTO, false},
	{"the same twice", {3, {650, 700, 650}}, {3, {650, 700, 650}}, {NONE}, EPROTO, false},
	{"the last twice", {3, {701, 700, 701}}, {3, {701, 700, 701}}, {NONE}, EPROTO, false},
	{"process 0 in the second", THREE, {3, {0, 700, 701}}, {NONE}, EPROTO, false},
	{"the first list fails", THREE, THREE, {LISTPIDS, 1, 'n', EPERM}, EPERM, false},
	{"the first list fails for no reason", THREE, THREE, {LISTPIDS, 1, 'n', 0}, EIO, false},
	{"the first list is an error", THREE, THREE, {LISTPIDS, 1, 0, EPERM}, EPERM, false},
	{"the first list finds no group", THREE, THREE, {LISTPIDS, 1, 0, ESRCH}, 0, false},
	{"the first list is cut", THREE, THREE, {LISTPIDS, 1, 'o', 0}, EOVERFLOW, false},
	{"the second list fails", THREE, THREE, {LISTPIDS, 2, 'n', EPERM}, EPERM, false},
	{"the second list is an error", THREE, THREE, {LISTPIDS, 2, 0, EPERM}, EPERM, false},
	{"the second list is cut", THREE, THREE, {LISTPIDS, 2, 'o', 0}, EOVERFLOW, false}
};

static Owner *owned_dead_group(void)
{
	Owner *owner = owned(true);
	static const pid_t members[] = {1, 650, 651, 701, 702};
	for (size_t index = 0; index < 5; ++index)
		add((Process){members[index], CHILD, CHILD, SESSION, ZOMBIE, USER, USER, 1001, (uint64_t)index});
	ends(3 << 8);
	return owner;
}

static void census(const char *name, Owner *owner, Fault fault, int error, bool settled)
{
	ROW("%s, look %d %c", name, fault.at, fault.fact != 0 ? fault.fact : '-');
	arm(fault, SOUND);
	Receipt receipt = ergopti_owned_program_poll(owner);
	CHECK(receipt.leader_exited && receipt.error_code == error);
	CHECK(receipt.retired == settled && receipt.status_valid == settled);
	CHECK(receipt.exit_status == (settled ? 3 : 0));
	/* A child not reaped keeps its number: nothing may reap it before its group is dead. */
	ASKED(settled ? "wait 700; " : "");
	if (settled) CHECK(ergopti_owned_program_destroy(&owner));
	else finish(owner);
}

static void every_census(void)
{
	for (size_t index = 0; index < sizeof(CENSUSES) / sizeof(CENSUSES[0]); ++index) {
		const Census *row = &CENSUSES[index];
		Owner *owner = owned_dead_group();
		g.group[0] = row->first;
		g.group[1] = row->second;
		census(row->name, owner, row->fault, row->error, row->settled);
	}
}

/* Whichever look at whichever member is false, the group is not settled. */
static void every_look_at_a_member(void)
{
	static const struct { char fact; long value; int error; } looks[] = {
		{0, EPERM, EPERM}, {0, ESRCH, 0}, {0, EAGAIN, 0}, {'i', 0, EPROTO}, {'g', 0, 0}, {'z', RUNNING, 0},
		{'z', STOPPED, 0}, {'s', 0, 0}, {'m', 0, 0}
	};
	for (int at = 2; at <= 7; ++at)
		for (size_t index = 0; index < sizeof(looks) / sizeof(looks[0]); ++index) {
			Owner *owner = owned_dead_group();
			group_is((Snapshot)THREE);
			census("a member", owner, (Fault){PIDINFO, at, looks[index].fact, looks[index].value},
				looks[index].error, false);
		}
	ROW("a live member");
	Owner *owner = owned_dead_group();
	process(701)->status = RUNNING;
	group_is((Snapshot)THREE);
	census("a live member", owner, SOUND, 0, false);
}

/* Four processes at most and twenty more: a list that fills the room may have been cut. */
static void a_full_list_proves_nothing(void)
{
	for (int turn = 0; turn < 2 * KINDS; ++turn) {
		int count = 23 + turn % 2;
		Owner *owner = owned_from((Kind)(turn / 2), true);
		ends(3 << 8);
		Snapshot members = {count, {CHILD}};
		for (int index = 1; index < count; ++index) {
			members.pids[index] = CHILD + index;
			add((Process){CHILD + index, CHILD, CHILD, SESSION, ZOMBIE, USER, USER, 1001, 1});
		}
		group_is(members);
		census(count == 23 ? "room left" : "full", owner, SOUND, count == 23 ? 0 : EOVERFLOW, count == 23);
	}
}

static void every_end_of_a_child(void)
{
	static const struct { int status; bool valid; int said; int error; } rows[] = {
		{0, true, 0, 0}, {3 << 8, true, 3, 0}, {255 << 8, true, 255, 0},
		/* Killed by a signal, with a core or without: 128 and its number, as a shell says. */
		{SIGKILL, true, 137, 0}, {SIGTERM, true, 143, 0}, {SIGSEGV | 0x80, true, 139, 0}, {1, true, 129, 0},
		/* Stopped or continued is no end. */
		{0x137f, false, 0, EPROTO}, {0xffff, false, 0, EPROTO}
	};
	for (size_t index = 0; index < sizeof(rows) / sizeof(rows[0]); ++index) {
		ROW("status %#x", (unsigned)rows[index].status);
		Owner *owner = owned(true);
		ends(rows[index].status);
		Receipt receipt = ergopti_owned_program_poll(owner);
		ASKED("wait 700; ");
		CHECK(receipt.retired && receipt.leader_exited && receipt.error_code == rows[index].error);
		CHECK(receipt.status_valid == rows[index].valid && receipt.exit_status == rows[index].said);
		CHECK(ergopti_owned_program_destroy(&owner));
	}
}

static void every_answer_of_the_wait(void)
{
	static const struct { Fault fault; int error; const char *asked; } rows[] = {
		{{WAITPID, 1, 0, EINTR}, 0, "wait 700; wait 700; "}, {{WAITPID, 1, 0, ECHILD}, ECHILD, "wait 700; "},
		{{WAITPID, 1, 'v', 0}, EAGAIN, "wait 700; "}, {{WAITPID, 1, 'v', 1}, EAGAIN, "wait 700; "},
		{{WAITPID, 1, 'v', 701}, EAGAIN, "wait 700; "}
	};
	for (size_t index = 0; index < sizeof(rows) / sizeof(rows[0]); ++index) {
		ROW("wait %zu", index);
		Owner *owner = owned(true);
		ends(0);
		arm(rows[index].fault, SOUND);
		Receipt receipt = ergopti_owned_program_poll(owner);
		ASKED(rows[index].asked);
		CHECK(receipt.error_code == rows[index].error && receipt.retired == (rows[index].error == 0));
		CHECK(receipt.status_valid == receipt.retired);
		if (receipt.retired) CHECK(ergopti_owned_program_destroy(&owner));
		else finish(owner);
	}
}

static void a_destruction_waits_for_the_end(void)
{
	Owner *none = NULL;
	CHECK(!ergopti_owned_program_destroy(NULL) && !ergopti_owned_program_destroy(&none));
	Owner *owner = owned(true);
	Owner *same = owner;
	CHECK(!ergopti_owned_program_destroy(&owner) && owner == same);
	ASKED("");
	observed(ergopti_owned_program_active_identity(owner), CHILD, CHILD, false);
	finish(owner);
	/* Whether a failed close closed is unknown: closing again could hit another file. */
	static const int reasons[][2] = {{FAILURE, FAILURE}, {0, EIO}};
	static Owner *kept[2];
	for (size_t index = 0; index < 2; ++index) {
		ROW("close %zu", index);
		owner = same = kept[index] = owned(true);
		ends(0);
		CHECK(ergopti_owned_program_poll(owner).retired);
		g.asked[0] = '\0';
		arm(FAILS(CLOSE, 1, reasons[index][0]), SOUND);
		CHECK(!ergopti_owned_program_destroy(&owner) && owner == same);
		ASKED("close 40; ");
		CHECK(ergopti_owned_program_poll(owner).error_code == reasons[index][1]);
		CHECK(!ergopti_owned_program_destroy(&owner) && owner == same);
		ASKED("");
		CHECK(blocks_held() == 5);
	}
}

/* ==================================== */
/* ======= 10/ The private session ======= */
/* ==================================== */

/* Foundation starts the process as the leader of a group: it joins its parent's to leave. */
static const char JOINED[] = "setsid; setpgid 0 400; setsid; ";

static void a_private_session(void)
{
	begin();
	process(SELF)->group = PARENT;
	process(SELF)->session = 300;
	CHECK(ergopti_owned_program_create_private_session() == 0);
	ASKED("setsid; ");
	CHECK(process(SELF)->group == SELF && process(SELF)->session == SELF);
	begin();
	process(SELF)->session = 300;
	CHECK(ergopti_owned_program_create_private_session() == 0);
	ASKED(JOINED);
	CHECK(process(SELF)->group == SELF && process(SELF)->session == SELF);
	/* The lowest numbers a parent, a session and a group may have. */
	begin();
	process(SELF)->session = process(PARENT)->session = 1;
	process(SELF)->parent = 2;
	process(PARENT)->group = 1;
	process(PARENT)->pid = 2;
	CHECK(ergopti_owned_program_create_private_session() == 0);
	ASKED("setsid; setpgid 0 1; setsid; ");
}

/* Its own number: 0 and below are nobody's. */
static void a_process_knows_its_number(void)
{
	static const int numbers[][2] = {{0, EPROTO}, {-1, EPROTO}, {1, 0}};
	for (size_t index = 0; index < 3; ++index) {
		int number = numbers[index][0];
		ROW("process %d", number);
		begin();
		arm((Fault){GETPID, EVERY, 'v', number}, (Fault){SETSID, 1, 'v', number});
		CHECK(ergopti_owned_program_create_private_session() == numbers[index][1]);
		ASKED(number == 1 ? "setsid; " : "");
	}
}

static void every_refused_session(void)
{
	static const struct { Fault first, second; int error; const char *asked; } rows[] = {
		/* Another failure than being a leader is final. */
		{{SETSID, 1, 0, FAILURE}, {NONE}, FAILURE, "setsid; "}, {{SETSID, 1, 0, 0}, {NONE}, EIO, "setsid; "},
		/* Not the leader of its group, or already of its session: the refusal stands. */
		{{GETPGID, 1, 'v', 400}, {NONE}, EPERM, "setsid; "}, {{GETSID, 1, 'v', SELF}, {NONE}, EPERM, "setsid; "},
		/* The parent is gone: launchd took the process. */
		{{GETPPID, EVERY, 'v', 1}, {NONE}, ESTALE, "setsid; "}, {{GETPPID, EVERY, 'v', 0}, {NONE}, ESTALE, "setsid; "},
		{{GETSID, 2, 'v', -1}, {NONE}, ESTALE, "setsid; "}, {{GETSID, 2, 'v', 301}, {NONE}, ESTALE, "setsid; "},
		{{GETPGID, 2, 'v', -1}, {NONE}, ESTALE, "setsid; "}, {{GETPGID, 2, 'v', 401}, {NONE}, ESTALE, "setsid; "},
		{{GETSID, 3, 'v', 301}, {NONE}, ESTALE, "setsid; "}, {{GETPPID, 2, 'v', 1}, {NONE}, ESTALE, "setsid; "},
		{{GETPGID, 3, 'v', 401}, {NONE}, ESTALE, "setsid; "}, {{GETSID, 4, 'v', 301}, {NONE}, ESTALE, "setsid; "},
		{{SETPGID, 1, 0, FAILURE}, {NONE}, FAILURE, "setsid; setpgid 0 400; "},
		{{SETPGID, 1, 0, 0}, {NONE}, EIO, "setsid; setpgid 0 400; "},
		{{SETSID, 2, 0, FAILURE}, {NONE}, FAILURE, JOINED}, {{SETSID, 2, 0, 0}, {NONE}, EIO, JOINED},
		/* The new session must be seen, not only promised. */
		{{GETPGID, 4, 'v', 400}, {NONE}, EPROTO, JOINED}, {{GETSID, 5, 'v', 300}, {NONE}, EPROTO, JOINED}
	};
	for (size_t index = 0; index < sizeof(rows) / sizeof(rows[0]); ++index) {
		ROW("session %zu", index);
		begin();
		process(SELF)->session = 300;
		arm(rows[index].first, rows[index].second);
		CHECK(ergopti_owned_program_create_private_session() == rows[index].error);
		ASKED(rows[index].asked);
	}
	/* A session of its own already: it has nothing to leave, and what it holds is not new. */
	ROW("private already");
	begin();
	CHECK(ergopti_owned_program_create_private_session() == EPERM);
	ASKED("setsid; ");
	/* launchd took the process, and even shares its session: it is no parent to join. */
	ROW("a child of launchd");
	begin();
	process(SELF)->parent = 1;
	process(SELF)->session = 1;
	add((Process){1, 0, 1, 1, RUNNING, 0, 0, 1, 1});
	CHECK(ergopti_owned_program_create_private_session() == ESTALE);
	ASKED("setsid; ");
	/* Consistent answers that name nobody, or this process's own group. */
	ROW("session 0");
	begin();
	process(SELF)->session = process(PARENT)->session = 0;
	CHECK(ergopti_owned_program_create_private_session() == ESTALE);
	ASKED("setsid; ");
	static const pid_t groups[] = {0, -1, SELF};
	for (size_t index = 0; index < 3; ++index) {
		ROW("parent group %d", groups[index]);
		begin();
		process(SELF)->session = 300;
		process(PARENT)->group = groups[index];
		CHECK(ergopti_owned_program_create_private_session() == ESTALE);
		ASKED("setsid; ");
	}
}

static const CCase tests[] = {
		{"every beginning", every_beginning},
		{"every missing part", every_missing_part},
		{"every borrowed descriptor", every_borrowed_descriptor},
		{"every pipe of a stream", every_pipe_of_a_stream},
		{"a stream has three pipes", a_stream_has_three_pipes},
		{"every failing call", every_failing_call},
		{"the first failure is told", the_first_failure_is_told},
		{"every limit of processes", every_limit_of_processes},
		{"only a regular file is started", only_a_regular_file_is_started},
		{"a child born wrong is killed", a_child_born_wrong_is_killed},
		{"any process is observed", any_process_is_observed},
		{"only the exact child is identified", only_the_exact_child_is_identified},
		{"a birth is a real time", a_birth_is_a_real_time},
		{"no identity after the state", no_identity_after_the_state},
		{"a monitor is needed", a_monitor_is_needed},
		{"a child has a number", a_child_has_a_number},
		{"only the prepared child runs", only_the_prepared_child_runs},
		{"a start out of turn does nothing", a_start_out_of_turn_does_nothing},
		{"a stream is asked to stop", a_stream_is_asked_to_stop},
		{"a cancellation signals the group once", a_cancellation_signals_the_group_once},
		{"a kill follows the delay", a_kill_follows_the_delay},
		{"a child that left its group", a_child_that_left_its_group},
		{"a poll knows its child", a_poll_knows_its_child},
		{"a child identified late", a_child_identified_late},
		{"every census", every_census},
		{"every look at a member", every_look_at_a_member},
		{"a full list proves nothing", a_full_list_proves_nothing},
		{"every end of a child", every_end_of_a_child},
		{"every answer of the wait", every_answer_of_the_wait},
		{"a destruction waits for the end", a_destruction_waits_for_the_end},
		{"a private session", a_private_session},
		{"a process knows its number", a_process_knows_its_number},
		{"every refused session", every_refused_session},
	};
RUN_CASES(tests)
