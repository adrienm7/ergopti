// apps/ergoptia/src/macos/launcher/Tests/CPOSIXCompatibilityTests/owned_image_test.c
/*
 * MODULE: Owned Image Tests
 * DESCRIPTION:
 * The launcher starts its model server suspended, and before letting it run it
 * proves that this very child runs the file it holds open. Two entry points do
 * so, for a suspended child and for a running one. Here everything they ask is
 * honest once, then fails, lies about one fact or takes too long, in turn: each
 * must refuse, say why, and give no identity.
 *
 * FEATURES & RATIONALE:
 * 1. The two witnesses they rely on (the owner of the child, the image it maps)
 *    have tests of their own: they are doubles here, and check what they are
 *    asked. A child is never asked about as if it were in its other state.
 * 2. The tables say what is promised: which false fact of which look refuses,
 *    with which error. A check that disappears makes its row wrong.
 */
#include "OwnedSuspendedImageCompatibility.h"
#include "c_cases.h"
#include <fcntl.h>
#include <limits.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stdint.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

/* ============================ */
/* ======= 1/ The doors ======= */
/* ============================ */

typedef enum Call {
	CALL_NONE, CALL_CLOCK, CALL_FSTAT, CALL_FLAGS, CALL_DESCRIPTOR_FLAGS, CALL_OWNER, CALL_IMAGE, CALL_COUNT
} Call;
static const char *const CALL_NAMES[CALL_COUNT] = {
	"none", "clock", "file facts", "file flags", "descriptor flags", "owner", "image"
};
typedef enum Effect { FAILS, FAILS_SILENTLY, TAKES_TOO_LONG, LIES } Effect;
typedef enum Entry { SUSPENDED, ACTIVE, ENTRY_COUNT } Entry;

#define SECOND 1000000000LL
#define MILLISECOND 1000000LL
#define HOUR (3600 * SECOND)
/* A fault of every call of its kind, where the others strike one. */
enum { EVERY = -1 };
enum { FAILURE = ENXIO, USER = 501, CHILD = 4242, BUDGET = 1000 };
static const uint64_t DEVICE = 0xF1000004u, INODE = 0x1234567890u;
static const uint64_t BIRTH = 101, BIRTH_MICROSECONDS = 202;
static const char PROGRAM[] = "/private/var/models/server";

/* Everything the entry points ask, and what strikes one of the calls. */
static struct World {
	Call call;
	int at;
	Effect effect;
	char fact;
	int64_t delay;
	Entry entry;
	int calls[CALL_COUNT];
	int64_t now;
	int descriptor;
	pid_t child;
	int flags;
	off_t size;
	/* What the image witness was given to do its own work, in milliseconds. */
	uint32_t remaining;
} g_world;

static ergopti_owned_program *owner(void)
{
	static char owned;
	return (ergopti_owned_program *)&owned;
}

/* What the runtime calls at the end of the process is none of the test's. */
static bool g_over;
static void close_doors(void)
{
	g_over = true;
}

static void begin(Entry entry)
{
	static bool registered = false;
	if (!registered) CHECK(atexit(close_doors) == 0);
	registered = true;
	/* The other flags of an open file say nothing about writing to it. */
	g_world = (struct World){.entry = entry, .now = 7 * SECOND + SECOND / 4, .descriptor = 9, .child = CHILD,
		.flags = O_RDONLY, .size = 5};
	ROW("honest world for entry %d", (int)entry);
}

static void arm(Call call, int at, Effect effect, char fact, int64_t delay)
{
	g_world.call = call;
	g_world.at = at;
	g_world.effect = effect;
	g_world.fact = fact;
	g_world.delay = delay;
	ROW("entry %d, %s number %d, effect %d, fact %c", (int)g_world.entry, CALL_NAMES[call], at, (int)effect,
		fact ? fact : '-');
}

/* Counts a call; true when the fault is this one. */
static bool door(Call call)
{
	int place = ++g_world.calls[call];
	if (g_world.call != call || (g_world.at != EVERY && g_world.at != place)) return false;
	if (g_world.effect == FAILS) errno = FAILURE;
	if (g_world.effect != TAKES_TOO_LONG) return true;
	g_world.now += g_world.delay;
	return false;
}

int __wrap_clock_gettime(clockid_t clock, struct timespec *now)
{
	CHECK(clock == CLOCK_MONOTONIC);
	if (door(CALL_CLOCK)) return -1;
	now->tv_sec = g_world.now / SECOND;
	now->tv_nsec = g_world.now % SECOND;
	return 0;
}

uid_t __wrap_geteuid(void) { return USER; }

int __wrap_fstat(int descriptor, struct stat *info)
{
	CHECK(descriptor == g_world.descriptor);
	bool faulty = door(CALL_FSTAT);
	if (faulty && g_world.effect != LIES) return -1;
	*info = (struct stat){.st_dev = DEVICE, .st_ino = INODE, .st_mode = S_IFREG | 0755, .st_uid = USER,
		.st_size = g_world.size, .st_mtim = {11, 12}, .st_ctim = {13, 14}};
	if (!faulty) return 0;
	switch (g_world.fact) {
	case 't': info->st_mode = S_IFIFO | 0755; break;
	case 'u': ++info->st_uid; break;
	case 'g': info->st_mode |= S_IWGRP; break;
	case 'o': info->st_mode |= S_IWOTH; break;
	case 'U': info->st_mode |= S_ISUID; break;
	case 'G': info->st_mode |= S_ISGID; break;
	case 'x': info->st_mode &= ~(mode_t)S_IXUSR; break;
	case '0': info->st_size = 0; break;
	case '-': info->st_size = -1; break;
	case 'd': ++info->st_dev; break;
	case 'i': ++info->st_ino; break;
	case 's': ++info->st_size; break;
	case 'm': ++info->st_mtim.tv_sec; break;
	case 'M': ++info->st_mtim.tv_nsec; break;
	case 'c': ++info->st_ctim.tv_sec; break;
	case 'C': ++info->st_ctim.tv_nsec; break;
	default: abort();
	}
	return 0;
}

int __real_fcntl(int descriptor, int command, ...);
int __wrap_fcntl(int descriptor, int command, ...)
{
	if (g_over) {
		va_list rest;
		va_start(rest, command);
		void *argument = va_arg(rest, void *);
		va_end(rest);
		return __real_fcntl(descriptor, command, argument);
	}
	CHECK(descriptor == g_world.descriptor && (command == F_GETFL || command == F_GETFD));
	bool status = command == F_GETFL;
	bool faulty = door(status ? CALL_FLAGS : CALL_DESCRIPTOR_FLAGS);
	if (faulty && g_world.effect != LIES) return -1;
	if (!faulty) return status ? g_world.flags : FD_CLOEXEC;
	switch (g_world.fact) {
	case 'w': return O_WRONLY;
	case 'b': return O_RDWR;
	/* A program started later would get the descriptor. */
	case 'e': return 0;
	default: abort();
	}
}

/* ==================================== */
/* ======= 2/ The two witnesses ======= */
/* ==================================== */

static ergopti_owned_program_observation observed(ergopti_owned_program *asked)
{
	CHECK(asked == owner());
	ergopti_owned_program_observation answer = {.process_id = g_world.child, .process_group_id = g_world.child,
		.start_seconds = BIRTH, .start_microseconds = BIRTH_MICROSECONDS};
	if (!door(CALL_OWNER)) return answer;
	/* A refusal is the error it carries: the facts beside it look right. */
	if (g_world.effect != LIES) { answer.error_code = FAILURE; return answer; }
	switch (g_world.fact) {
	case 'n': answer.nonlive = true; break;
	case '0': answer.process_id = answer.process_group_id = 0; break;
	case '-': answer.process_id = answer.process_group_id = -1; break;
	case 'p': ++answer.process_id; break;
	case 'P': ++answer.process_id; ++answer.process_group_id; break;
	case 'g': ++answer.process_group_id; break;
	case 'l': answer.start_microseconds = 1000000; break;
	case 'S': ++answer.start_seconds; break;
	case 'M': ++answer.start_microseconds; break;
	default: abort();
	}
	return answer;
}
ergopti_owned_program_observation ergopti_owned_program_prepared_identity(ergopti_owned_program *asked)
{
	CHECK(g_world.entry == SUSPENDED);
	return observed(asked);
}
ergopti_owned_program_observation ergopti_owned_program_active_identity(ergopti_owned_program *asked)
{
	CHECK(g_world.entry == ACTIVE);
	return observed(asked);
}

static int mapped(const char *executable, const ergopti_listener_identity *expected, uint32_t remaining,
	ergopti_listener_identity *identity)
{
	CHECK(strcmp(executable, PROGRAM) == 0);
	/* It looks for the child the owner named, and for the file held open. */
	CHECK(expected->pid == g_world.child && expected->uid == USER && expected->start_seconds == BIRTH);
	CHECK(expected->start_microseconds == BIRTH_MICROSECONDS);
	CHECK(expected->device == DEVICE && expected->inode == INODE);
	g_world.remaining = remaining;
	bool faulty = door(CALL_IMAGE);
	if (faulty && g_world.effect != LIES) return FAILURE;
	*identity = *expected;
	if (!faulty) return 0;
	switch (g_world.fact) {
	case 'p': ++identity->pid; break;
	case 'u': ++identity->uid; break;
	case 'S': ++identity->start_seconds; break;
	case 'M': ++identity->start_microseconds; break;
	case 'd': ++identity->device; break;
	case 'i': ++identity->inode; break;
	default: abort();
	}
	return 0;
}
int ergopti_suspended_image_validate(const char *executable, const ergopti_listener_identity *expected,
	uint32_t remaining, ergopti_listener_identity *identity)
{
	CHECK(g_world.entry == SUSPENDED);
	return mapped(executable, expected, remaining, identity);
}
int ergopti_active_image_validate(const char *executable, const ergopti_listener_identity *expected,
	uint32_t remaining, ergopti_listener_identity *identity)
{
	CHECK(g_world.entry == ACTIVE);
	return mapped(executable, expected, remaining, identity);
}

/* =================================== */
/* ======= 3/ The entry points ======= */
/* =================================== */

static bool same(const ergopti_listener_identity *a, const ergopti_listener_identity *b)
{
	return a->pid == b->pid && a->uid == b->uid && a->start_seconds == b->start_seconds &&
		a->start_microseconds == b->start_microseconds && a->device == b->device && a->inode == b->inode;
}

/* What is asked, all of it right until a test changes it. */
typedef struct Request {
	ergopti_owned_program *owner;
	const char *executable;
	uint64_t inode;
	uint32_t budget;
} Request;
static Request usual(void)
{
	return (Request){owner(), PROGRAM, INODE, BUDGET};
}

static int call(const Request *request, ergopti_listener_identity *identity)
{
	errno = 0;
	return (g_world.entry == SUSPENDED ? ergopti_owned_suspended_image_validate : ergopti_owned_active_image_validate)(
		request->owner, request->executable, g_world.descriptor, DEVICE, request->inode, request->budget, identity);
}

/* Runs the entry: a success gives the whole identity, a refusal gives none. */
static int verdict(Request request)
{
	const ergopti_listener_identity none = {0}, whole = {.pid = g_world.child, .uid = USER,
		.start_seconds = BIRTH, .start_microseconds = BIRTH_MICROSECONDS, .device = DEVICE, .inode = INODE};
	ergopti_listener_identity identity = {-7, 7, 7, 7, 7, 7};
	int error = call(&request, &identity);
	CHECK(same(&identity, error == 0 ? &whole : &none));
	return error;
}

/* ===================================== */
/* ======= 4/ Every call in turn ======= */
/* ===================================== */

static void every_failing_call(void)
{
	static const struct { Call call; int count; } rows[] = {
		{CALL_CLOCK, 3}, {CALL_FSTAT, 2}, {CALL_FLAGS, 2}, {CALL_DESCRIPTOR_FLAGS, 2}, {CALL_OWNER, 2}, {CALL_IMAGE, 1}
	};
	for (Entry entry = SUSPENDED; entry < ENTRY_COUNT; ++entry)
		for (size_t index = 0; index < sizeof(rows) / sizeof(rows[0]); ++index) {
			begin(entry);
			CHECK(verdict(usual()) == 0);
			CHECK(g_world.calls[rows[index].call] == rows[index].count);
			for (int at = 1; at <= rows[index].count; ++at) {
				begin(entry);
				arm(rows[index].call, at, FAILS, 0, 0);
				CHECK(verdict(usual()) == FAILURE);
				/* The witnesses give their reason themselves; a system call may give none. */
				if (rows[index].call == CALL_OWNER || rows[index].call == CALL_IMAGE) continue;
				begin(entry);
				arm(rows[index].call, at, FAILS_SILENTLY, 0, 0);
				CHECK(verdict(usual()) == EIO);
			}
		}
}

/* Which false fact of which look refuses: the letters are those of each answer above. */
static void every_false_fact(void)
{
	static const struct { Call call; int at; const char *facts; int error; } rows[] = {
		/* The file is ours, an ordinary program nobody else can change, and the one named. */
		{CALL_FSTAT, 1, "tugoUGx0-di", ESTALE}, {CALL_FSTAT, 2, "tugoUGx0-di", ESTALE},
		/* A false fact that never changes is no better. */
		{CALL_FSTAT, EVERY, "tugoUGx0-di", ESTALE},
		/* It did not change meanwhile. */
		{CALL_FSTAT, 2, "smMcC", ESTALE},
		{CALL_FLAGS, 1, "wb", EPERM}, {CALL_FLAGS, 2, "wb", EPERM},
		{CALL_DESCRIPTOR_FLAGS, 1, "e", EPERM}, {CALL_DESCRIPTOR_FLAGS, 2, "e", EPERM},
		/* The child lives, leads its own group, and stays the same one. */
		{CALL_OWNER, 1, "n0-pgl", ESTALE}, {CALL_OWNER, 2, "npPgSM", ESTALE},
		{CALL_IMAGE, 1, "puSMdi", ESTALE}
	};
	for (Entry entry = SUSPENDED; entry < ENTRY_COUNT; ++entry)
		for (size_t index = 0; index < sizeof(rows) / sizeof(rows[0]); ++index)
			for (const char *fact = rows[index].facts; *fact; ++fact) {
				begin(entry);
				arm(rows[index].call, rows[index].at, LIES, *fact, 0);
				CHECK(verdict(usual()) == rows[index].error);
			}
}

/* Whichever call outlasts the time, the image is not vouched for. */
static void every_slow_call(void)
{
	static const struct { Call call; int count; } rows[] = {
		{CALL_FSTAT, 2}, {CALL_FLAGS, 2}, {CALL_DESCRIPTOR_FLAGS, 2}, {CALL_OWNER, 2}, {CALL_IMAGE, 1}
	};
	for (Entry entry = SUSPENDED; entry < ENTRY_COUNT; ++entry)
		for (size_t index = 0; index < sizeof(rows) / sizeof(rows[0]); ++index)
			for (int at = 1; at <= rows[index].count; ++at) {
				begin(entry);
				arm(rows[index].call, at, TAKES_TOO_LONG, 0, HOUR);
				CHECK(verdict(usual()) == ETIMEDOUT);
				/* Once the time is up, the image is not even looked for. */
				bool before = at == 1 && rows[index].call != CALL_IMAGE;
				CHECK(g_world.calls[CALL_IMAGE] == (before ? 0 : 1));
			}
}

/* The image witness gets the whole milliseconds left: one begun is one spent. */
static void the_time_left(void)
{
	static const struct { uint32_t budget; int64_t spent; uint32_t left; } rows[] = {
		{1000, 0, 1000}, {1000, 1, 999}, {1000, MILLISECOND, 999}, {1000, MILLISECOND + 1, 998},
		{1000, 999 * MILLISECOND, 1}, {2000, SECOND, 1000}, {2000, 2 * SECOND - MILLISECOND, 1},
		{1, 0, 1}, {INT32_MAX, 0, INT32_MAX},
		/* Less than one is none, and a clock that runs backward tells nothing. */
		{1000, 999 * MILLISECOND + 1, 0}, {1000, SECOND, 0}, {1000, SECOND + 1, 0}, {1, 1, 0},
		{1000, -1, 0}, {1000, -HOUR, 0}
	};
	for (Entry entry = SUSPENDED; entry < ENTRY_COUNT; ++entry)
		for (size_t index = 0; index < sizeof(rows) / sizeof(rows[0]); ++index) {
			begin(entry);
			arm(CALL_OWNER, 1, TAKES_TOO_LONG, 0, rows[index].spent);
			ROW("time %zu of entry %d", index, (int)entry);
			Request request = usual();
			request.budget = rows[index].budget;
			CHECK(verdict(request) == (rows[index].left ? 0 : ETIMEDOUT));
			CHECK(g_world.remaining == rows[index].left);
		}
}

/* ================================ */
/* ======= 5/ What is asked ======= */
/* ================================ */

static void refused_requests(void)
{
	enum { NO_OWNER, NO_PATH, EMPTY, RELATIVE, SLASH_SECOND, NO_DESCRIPTOR, NO_INODE, NO_TIME, TOO_MUCH_TIME, REQUESTS };
	for (Entry entry = SUSPENDED; entry < ENTRY_COUNT; ++entry) {
		for (int which = 0; which < REQUESTS; ++which) {
			begin(entry);
			ROW("request %d of entry %d", which, (int)entry);
			Request request = usual();
			if (which == NO_OWNER) request.owner = NULL;
			if (which == NO_PATH) request.executable = NULL;
			if (which == EMPTY) request.executable = "";
			if (which == RELATIVE) request.executable = "models/server";
			if (which == SLASH_SECOND) request.executable = "./server";
			if (which == NO_DESCRIPTOR) g_world.descriptor = -1;
			if (which == NO_INODE) request.inode = 0;
			if (which == NO_TIME) request.budget = 0;
			if (which == TOO_MUCH_TIME) request.budget = (uint32_t)INT32_MAX + 1;
			CHECK(verdict(request) == EINVAL);
			/* A request that means nothing asks nothing. */
			for (int asked = 0; asked < CALL_COUNT; ++asked) CHECK(g_world.calls[asked] == 0);
		}
		begin(entry);
		Request request = usual();
		CHECK(call(&request, NULL) == EINVAL);
		CHECK(g_world.calls[CALL_CLOCK] == 0);
	}
}

/* The smallest of everything is still right: descriptor 0, process 1, a file of one byte. */
static void the_smallest_request(void)
{
	for (Entry entry = SUSPENDED; entry < ENTRY_COUNT; ++entry) {
		begin(entry);
		g_world.descriptor = 0;
		g_world.child = 1;
		g_world.size = 1;
		g_world.flags = O_RDONLY | O_NONBLOCK;
		CHECK(verdict(usual()) == 0);
	}
}

static const CCase tests[] = {
		{"every failing call", every_failing_call},
		{"every false fact", every_false_fact},
		{"every slow call", every_slow_call},
		{"the time left", the_time_left},
		{"refused requests", refused_requests},
		{"the smallest request", the_smallest_request},
	};
RUN_CASES(tests)
