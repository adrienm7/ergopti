// packages/services/updater/tests/linux/unit/native/archive_publication_test.c
/*
 * MODULE: Published Update Archive Tests
 * DESCRIPTION:
 * The downloaded update goes through this port before it replaces the
 * application: a private folder, an unnamed file, one name given to it, and its
 * removal. Each step runs on a real folder; then every system call of the step
 * fails, takes too long or describes another file, one at a time, and the step
 * must refuse, say why, and leave neither a name nor an open descriptor behind.
 *
 * FEATURES & RATIONALE:
 * 1. The system calls are the real ones: the linker puts a door before each
 *    (--wrap), which only opens a fault when a test armed it.
 * 2. The tables say what each step promises: which fact of which file refuses
 *    it. A check that disappears makes its row wrong.
 */
#define _GNU_SOURCE
#include "archive_publication.h"
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <math.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/random.h>
#include <sys/stat.h>
#include <sys/vfs.h>
#include <time.h>
#include <unistd.h>

typedef struct ergopti_archive_publication Publication;

static char g_root[PATH_MAX];
static const char *g_case;

#define CHECK(condition) do { if (!(condition)) { \
	fprintf(stderr, "FAIL %s:%d %s (%s, errno %d)\n", g_case, __LINE__, #condition, g_said, errno); \
	exit(1); } } while (0)

/* A refusal says why itself: an older errno does not count. */
#define REFUSED(call, reason) do { errno = 0; CHECK((call) == -1); CHECK(errno == (reason)); } while (0)

/* What a failure prints beside the line: the fault under way. */
static char g_said[160] = "no fault";

/* ============================ */
/* ======= 1/ The doors ======= */
/* ============================ */

typedef enum Call {
	CALL_NONE, CALL_OPEN, CALL_OPENAT, CALL_CLOSE, CALL_FSTAT, CALL_FSTATAT, CALL_FCNTL, CALL_MKDIRAT,
	CALL_LINKAT, CALL_UNLINKAT, CALL_GETRANDOM, CALL_CLOCK, CALL_FSTATFS, CALL_FDOPENDIR, CALL_READDIR,
	CALL_CLOSEDIR, CALL_CALLOC, CALL_COUNT
} Call;
static const char *const CALL_NAMES[CALL_COUNT] = {
	"none", "open", "openat", "close", "fstat", "fstatat", "fcntl", "mkdirat", "linkat", "unlinkat",
	"getrandom", "clock", "fstatfs", "fdopendir", "readdir", "closedir", "calloc"
};

typedef enum Effect { FAILS, ACTS_THEN_FAILS, TAKES_TOO_LONG, LIES } Effect;

typedef struct Fault {
	Call call;
	int at;
	Effect effect;
	int error;
	char fact;
} Fault;

static Fault g_fault;
/* A later failure of the same kind of call, with an error of its own. */
static int g_second_at;
static int g_second_error;
/* What runs in the middle of a call, as another thread would. */
static void (*g_visitor)(void);
static Call g_visited;
static bool g_armed;
static bool g_late;
static int g_calls[CALL_COUNT];
static int g_after_late[CALL_COUNT];
static bool g_closed_twice;

/* Counts a call; true when the armed fault is this one. */
static bool door(Call call)
{
	if (!g_armed) return false;
	++g_calls[call];
	if (g_late) ++g_after_late[call];
	if (g_visitor != NULL && call == g_visited) {
		void (*visitor)(void) = g_visitor;
		g_visitor = NULL;
		int before = errno;
		visitor();
		errno = before;
	}
	if (g_second_at != 0 && g_fault.call == call && g_calls[call] == g_second_at) {
		g_fault.error = g_second_error;
		return true;
	}
	if (g_fault.call != call || g_calls[call] != g_fault.at) return false;
	if (g_fault.effect == TAKES_TOO_LONG) {
		g_late = true;
		return false;
	}
	return true;
}

static void arm(Fault fault)
{
	g_fault = fault;
	g_armed = true;
	g_late = false;
	memset(g_calls, 0, sizeof(g_calls));
	memset(g_after_late, 0, sizeof(g_after_late));
	snprintf(g_said, sizeof(g_said), "%s number %d, effect %d, fact %c", CALL_NAMES[fault.call], fault.at,
		(int)fault.effect, fault.fact ? fault.fact : '-');
}

static void disarm(void)
{
	g_armed = false;
}

/* Falsifies one fact of a file: its inode, device, type, group rights, user, size or links. */
static void falsify(struct stat *info)
{
	switch (g_fault.fact) {
	case 'i': ++info->st_ino; break;
	case 'd': ++info->st_dev; break;
	case 't': info->st_mode = (info->st_mode & ~(mode_t)S_IFMT) | S_IFIFO; break;
	case 'g': info->st_mode |= 0040; break;
	case 'u': ++info->st_uid; break;
	case 's': ++info->st_size; break;
	case 'n': ++info->st_nlink; break;
	default: abort();
	}
}

/* A door whose real call answers an int. */
#define THROUGH(call, real) do { \
	bool faulty = door(call); \
	if (faulty && g_fault.effect == FAILS) { errno = g_fault.error; return -1; } \
	int answer = (real); \
	if (faulty && g_fault.effect == ACTS_THEN_FAILS) { errno = g_fault.error; return -1; } \
	return answer; } while (0)

/* Every folder is opened as one, never through a link, and no program started later gets it. */
static void opened(const char *path, int flags)
{
	if (!g_armed) return;
	CHECK((flags & O_CLOEXEC) != 0 && (flags & O_DIRECTORY) != 0);
	/* The kernel's own list of descriptors is a link by nature. */
	CHECK((flags & O_NOFOLLOW) != 0 || strcmp(path, "/proc/self/fd") == 0);
	CHECK((flags & O_ACCMODE) == ((flags & O_TMPFILE) == O_TMPFILE ? O_RDWR : O_RDONLY));
}

int __real_open(const char *path, int flags, ...);
int __wrap_open(const char *path, int flags, ...)
{
	va_list rest;
	va_start(rest, flags);
	mode_t mode = ((flags & O_CREAT) || (flags & O_TMPFILE) == O_TMPFILE) ? va_arg(rest, mode_t) : 0;
	va_end(rest);
	opened(path, flags);
	THROUGH(CALL_OPEN, __real_open(path, flags, mode));
}

int __real_openat(int folder, const char *path, int flags, ...);
int __wrap_openat(int folder, const char *path, int flags, ...)
{
	va_list rest;
	va_start(rest, flags);
	mode_t mode = ((flags & O_CREAT) || (flags & O_TMPFILE) == O_TMPFILE) ? va_arg(rest, mode_t) : 0;
	va_end(rest);
	opened(path, flags);
	THROUGH(CALL_OPENAT, __real_openat(folder, path, flags, mode));
}

/* Linux closes a descriptor even when it reports an error: closing again hits another file. */
int __real_close(int descriptor);
int __wrap_close(int descriptor)
{
	bool faulty = door(CALL_CLOSE);
	int answer = __real_close(descriptor);
	if (answer != 0 && g_armed) g_closed_twice = true;
	if (!faulty) return answer;
	errno = g_fault.error;
	return -1;
}

int __real_fstat(int descriptor, struct stat *info);
int __wrap_fstat(int descriptor, struct stat *info)
{
	bool faulty = door(CALL_FSTAT);
	int answer = __real_fstat(descriptor, info);
	if (faulty && g_fault.effect == LIES) falsify(info);
	if (!faulty || g_fault.effect == LIES) return answer;
	errno = g_fault.error;
	return -1;
}

int __real_fstatat(int folder, const char *path, struct stat *info, int flags);
int __wrap_fstatat(int folder, const char *path, struct stat *info, int flags)
{
	bool faulty = door(CALL_FSTATAT);
	int answer = __real_fstatat(folder, path, info, flags);
	if (faulty && g_fault.effect == LIES) falsify(info);
	if (!faulty || g_fault.effect == LIES) return answer;
	errno = g_fault.error;
	return -1;
}

int __real_fcntl(int descriptor, int command, ...);
int __wrap_fcntl(int descriptor, int command, ...)
{
	va_list rest;
	va_start(rest, command);
	int value = va_arg(rest, int);
	va_end(rest);
	THROUGH(CALL_FCNTL, __real_fcntl(descriptor, command, value));
}

int __real_mkdirat(int folder, const char *path, mode_t mode);
int __wrap_mkdirat(int folder, const char *path, mode_t mode)
{
	THROUGH(CALL_MKDIRAT, __real_mkdirat(folder, path, mode));
}

int __real_linkat(int from, const char *old, int to, const char *name, int flags);
int __wrap_linkat(int from, const char *old, int to, const char *name, int flags)
{
	THROUGH(CALL_LINKAT, __real_linkat(from, old, to, name, flags));
}

int __real_unlinkat(int folder, const char *path, int flags);
int __wrap_unlinkat(int folder, const char *path, int flags)
{
	THROUGH(CALL_UNLINKAT, __real_unlinkat(folder, path, flags));
}

ssize_t __real_getrandom(void *bytes, size_t size, unsigned int flags);
ssize_t __wrap_getrandom(void *bytes, size_t size, unsigned int flags)
{
	if (!door(CALL_GETRANDOM)) return __real_getrandom(bytes, size, flags);
	if (g_fault.effect == LIES) return (ssize_t)size - 1;
	errno = g_fault.error;
	return -1;
}

static struct timespec g_time;
static bool g_time_set;
int __real_clock_gettime(clockid_t clock, struct timespec *now);
int __wrap_clock_gettime(clockid_t clock, struct timespec *now)
{
	if (door(CALL_CLOCK)) {
		errno = g_fault.error;
		return -1;
	}
	if (g_time_set) {
		*now = g_time;
		return 0;
	}
	int answer = __real_clock_gettime(clock, now);
	if (g_armed && g_late) now->tv_sec += 3600;
	return answer;
}

int __real_fstatfs(int descriptor, struct statfs *info);
int __wrap_fstatfs(int descriptor, struct statfs *info)
{
	bool faulty = door(CALL_FSTATFS);
	int answer = __real_fstatfs(descriptor, info);
	if (faulty && g_fault.effect == LIES) ++info->f_type;
	if (!faulty || g_fault.effect == LIES) return answer;
	errno = g_fault.error;
	return -1;
}

DIR *__real_fdopendir(int descriptor);
DIR *__wrap_fdopendir(int descriptor)
{
	if (!door(CALL_FDOPENDIR)) return __real_fdopendir(descriptor);
	errno = g_fault.error;
	return NULL;
}

struct dirent *__real_readdir(DIR *stream);
struct dirent *__wrap_readdir(DIR *stream)
{
	if (!door(CALL_READDIR)) return __real_readdir(stream);
	errno = g_fault.error;
	return NULL;
}

int __real_closedir(DIR *stream);
int __wrap_closedir(DIR *stream)
{
	bool faulty = door(CALL_CLOSEDIR);
	int answer = __real_closedir(stream);
	if (!faulty) return answer;
	errno = g_fault.error;
	return -1;
}

void *__real_calloc(size_t count, size_t size);
void *__wrap_calloc(size_t count, size_t size)
{
	if (!door(CALL_CALLOC)) return __real_calloc(count, size);
	errno = g_fault.error;
	return NULL;
}

/* ============================= */
/* ======= 2/ The ground ======= */
/* ============================= */

static double soon(void)
{
	double now = ergopti_archive_publication_clock_ms();
	CHECK(now > 0);
	return now + 60000.0;
}

static int open_descriptors(void)
{
	DIR *scan = opendir("/proc/self/fd");
	CHECK(scan != NULL);
	int count = 0;
	while (readdir(scan) != NULL) ++count;
	CHECK(closedir(scan) == 0);
	return count;
}

/* How many names a folder holds. */
static int entries(const char *folder)
{
	DIR *scan = opendir(folder);
	CHECK(scan != NULL);
	int count = -2;
	while (readdir(scan) != NULL) ++count;
	CHECK(closedir(scan) == 0);
	return count;
}

/* A new private folder below the scratch one. */
static void ground(char *folder)
{
	static int made = 0;
	snprintf(folder, PATH_MAX, "%s/ground-%d", g_root, made++);
	CHECK(mkdir(folder, 0700) == 0);
}

static const char CONTENT[] = "the new version";
enum { LENGTH = sizeof(CONTENT) - 1 };
static const char NAME[] = "ergopti.tar.zst";

/* ============================ */
/* ======= 3/ The steps ======= */
/* ============================ */

typedef enum Step { CREATE, CAPTURE, RESERVE, ALLOCATE, STAGE, READER, CLEANUP, STEP_COUNT } Step;
/* One publication under way, on its own ground. */
typedef struct World {
	char ground[PATH_MAX];
	Publication *owner;
	int folder;
	int output;
	int reader;
	int before;
} World;

/* Runs one step; the answer is the port's own. */
static int step(World *world, Step which)
{
	double deadline = soon();
	arm(g_fault);
	int answer = -2;
	errno = 0;
	switch (which) {
	case CREATE:
		answer = ergopti_archive_publication_create_directory(world->ground, deadline, &world->owner);
		break;
	case CAPTURE:
		answer = ergopti_archive_publication_capture_directory(world->ground, deadline, &world->owner);
		break;
	case RESERVE:
		answer = ergopti_archive_publication_reserve(world->folder, &world->owner);
		break;
	case ALLOCATE:
		answer = ergopti_archive_publication_allocate_output(world->owner, deadline, &world->output);
		break;
	case STAGE:
		answer = ergopti_archive_publication_stage(world->owner, world->output, LENGTH, NAME, deadline);
		break;
	case READER:
		answer = ergopti_archive_publication_allocate_reader(world->owner, deadline, &world->reader);
		break;
	case CLEANUP:
		answer = ergopti_archive_publication_cleanup(world->owner);
		break;
	default: abort();
	}
	disarm();
	return answer;
}

/* Brings a new world to just before a step. */
static void reach(World *world, Step wanted)
{
	memset(world, 0, sizeof(*world));
	world->folder = world->output = world->reader = -1;
	g_fault = (Fault){0};
	ground(world->ground);
	world->before = open_descriptors();
	if (wanted == RESERVE) {
		world->folder = open(world->ground, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
		CHECK(world->folder >= 0);
	}
	if (wanted <= RESERVE) return;
	CHECK(step(world, CREATE) == 0);
	if (wanted == ALLOCATE) return;
	CHECK(step(world, ALLOCATE) == 0);
	CHECK(write(world->output, CONTENT, LENGTH) == LENGTH);
	if (wanted == STAGE) return;
	CHECK(step(world, STAGE) == 0);
	CHECK(ergopti_archive_publication_commit(world->owner) == 0);
	if (wanted == READER) return;
	CHECK(step(world, READER) == 0);
}

static void close_given(World *world)
{
	int *given[] = {&world->folder, &world->output, &world->reader};
	for (size_t index = 0; index < sizeof(given) / sizeof(given[0]); ++index) {
		if (*given[index] >= 0) CHECK(close(*given[index]) == 0);
		*given[index] = -1;
	}
}

/* Ends a world whose port can still clean up: nothing may be left of it. */
static void finish(World *world)
{
	g_fault = (Fault){0};
	close_given(world);
	if (world->owner != NULL) {
		CHECK(ergopti_archive_publication_cleanup(world->owner) == 0);
		CHECK(ergopti_archive_publication_named_remaining(world->owner) == 0);
		CHECK(ergopti_archive_publication_descriptors_closed(world->owner) == 1);
		CHECK(ergopti_archive_publication_dispose_unpublished(world->owner) == 0);
	}
	CHECK(entries(world->ground) == 0);
	CHECK(open_descriptors() == world->before);
	CHECK(!g_closed_twice);
}

/* ================================================= */
/* ======= 4/ Every system call of every step ======= */
/* ================================================= */

/* How deep the ground lies: the walk opens each folder of its path. */
static int depth(const char *path)
{
	int count = 0;
	for (; *path; ++path) count += *path == '/';
	return count;
}

/* One kind of call of a step: how many there are, beside one per folder of the path when it
 * walks, and which leave a debt no later cleanup may forget (bit 0 is the first call, bit 31
 * every call, bit 30 the last one). */
typedef struct Expected {
	Step step;
	Call call;
	bool walks;
	int count;
	unsigned debts;
} Expected;
#define EVERY (1u << 31)
#define LAST (1u << 30)
static const Expected CALLS[] = {
	{CREATE, CALL_CALLOC, false, 1, 0}, {CREATE, CALL_OPEN, false, 1, 0},
	/* The new folder exists, and nobody could look at it. */
	{CREATE, CALL_OPENAT, true, 1, LAST},
	/* A descriptor whose closing failed is never closed again. */
	{CREATE, CALL_CLOSE, true, 0, EVERY},
	{CREATE, CALL_FSTAT, false, 3, 0}, {CREATE, CALL_FSTATAT, false, 1, 0},
	{CREATE, CALL_MKDIRAT, false, 1, EVERY}, {CREATE, CALL_GETRANDOM, false, 1, 0},
	{CREATE, CALL_CLOCK, true, 4, 0},
	{CAPTURE, CALL_CALLOC, false, 1, 0}, {CAPTURE, CALL_OPEN, false, 1, 0},
	{CAPTURE, CALL_OPENAT, true, 0, 0}, {CAPTURE, CALL_CLOSE, true, 0, EVERY},
	{CAPTURE, CALL_FSTAT, false, 1, 0}, {CAPTURE, CALL_CLOCK, true, 2, 0},
	{RESERVE, CALL_CALLOC, false, 1, 0}, {RESERVE, CALL_FCNTL, false, 1, 0},
	{RESERVE, CALL_FSTAT, false, 2, 0},
	{ALLOCATE, CALL_OPENAT, false, 1, 0}, {ALLOCATE, CALL_FSTAT, false, 3, 0},
	{ALLOCATE, CALL_FCNTL, false, 1, 0}, {ALLOCATE, CALL_CLOCK, false, 2, 0},
	{STAGE, CALL_OPEN, false, 1, 0}, {STAGE, CALL_CLOSE, false, 1, EVERY},
	{STAGE, CALL_FSTAT, false, 7, 0}, {STAGE, CALL_FSTATAT, false, 2, 0},
	{STAGE, CALL_FCNTL, false, 1, 0}, {STAGE, CALL_LINKAT, false, 1, 0},
	{STAGE, CALL_FSTATFS, false, 1, 0}, {STAGE, CALL_CLOCK, false, 4, 0},
	{READER, CALL_FSTAT, false, 4, 0}, {READER, CALL_FCNTL, false, 1, 0},
	{READER, CALL_CLOCK, false, 2, 0},
	/* A count of the folder that could not end keeps its own descriptor. */
	{CLEANUP, CALL_OPENAT, false, 2, 0}, {CLEANUP, CALL_FDOPENDIR, false, 2, EVERY},
	{CLEANUP, CALL_CLOSEDIR, false, 2, EVERY}, {CLEANUP, CALL_READDIR, false, 7, 0},
	{CLEANUP, CALL_CLOSE, false, 4, EVERY}, {CLEANUP, CALL_FSTAT, false, 5, 1u << 1 | 1u << 3},
	/* The last look finds the folder gone, which it then never is again. */
	{CLEANUP, CALL_FSTATAT, false, 4, 1u << 3}, {CLEANUP, CALL_UNLINKAT, false, 2, 0}
};

static void refuses_nothing_more(World *world)
{
	int given = 7;
	REFUSED(ergopti_archive_publication_allocate_output(world->owner, soon(), &given), EINVAL);
	CHECK(given == -1);
	REFUSED(ergopti_archive_publication_commit(world->owner), EINVAL);
}

/* A port keeping a debt is never freed: it stays here, where no leak is reported. */
static Publication *g_kept[256];
static void keep(Publication *owner)
{
	static size_t count = 0;
	CHECK(count < sizeof(g_kept) / sizeof(g_kept[0]));
	g_kept[count++] = owner;
}

/* Drops a world whose port keeps a debt: its descriptors stay, its folder too. */
static void abandon(World *world)
{
	keep(world->owner);
	g_fault = (Fault){0};
	close_given(world);
	CHECK(ergopti_archive_publication_cleanup(world->owner) == -1);
	CHECK(ergopti_archive_publication_cleanup(world->owner) == -1);
	CHECK(ergopti_archive_publication_descriptors_closed(world->owner) == 0);
	REFUSED(ergopti_archive_publication_dispose_unpublished(world->owner), EBUSY);
	CHECK(!g_closed_twice);
}

/* A call that fails, before or after doing its work. */
static void a_failing_call(const Expected *row, int at, bool keeps, Effect effect)
{
	World world;
	reach(&world, row->step);
	g_fault = (Fault){row->call, at, effect, EIO, 0};
	int answer = step(&world, row->step);
	int error = errno;
	CHECK(answer == -1);
	/* A removed name that cannot be looked up for a reason of its own is no proof it is gone. */
	bool proof = row->step == CLEANUP && row->call == CALL_FSTATAT && at % 2 == 0;
	CHECK(error == (proof ? ESTALE : EIO));
	if (row->step == READER) CHECK(world.reader == -1);
	if (row->step == ALLOCATE) CHECK(world.output == -1);
	if (row->call == CALL_CALLOC) CHECK(world.owner == NULL);
	else CHECK(world.owner != NULL);
	if (world.owner != NULL) refuses_nothing_more(&world);
	if (keeps) abandon(&world);
	else finish(&world);
}

static void every_failing_call(void)
{
	for (size_t index = 0; index < sizeof(CALLS) / sizeof(CALLS[0]); ++index) {
		const Expected *row = &CALLS[index];
		World whole;
		reach(&whole, row->step);
		/* A fault that never comes only counts. */
		g_fault = (Fault){row->call, INT_MAX, FAILS, EIO, 0};
		CHECK(step(&whole, row->step) == 0);
		int count = row->count + (row->walks ? depth(whole.ground) : 0);
		CHECK(g_calls[row->call] == count);
		finish(&whole);
		for (int at = 1; at <= count; ++at) {
			bool keeps = (row->debts & EVERY) != 0 || (at < 30 && (row->debts & 1u << (at - 1)) != 0) ||
				(at == count && (row->debts & LAST) != 0);
			a_failing_call(row, at, keeps, FAILS);
		}
	}
}

/* The disk did the work and still reported an error. */
static void a_call_that_acted_before_failing(void)
{
	a_failing_call(&(Expected){CREATE, CALL_MKDIRAT, false, 1, 0}, 1, true, ACTS_THEN_FAILS);
	a_failing_call(&(Expected){STAGE, CALL_LINKAT, false, 1, 0}, 1, false, ACTS_THEN_FAILS);
	a_failing_call(&(Expected){CLEANUP, CALL_UNLINKAT, false, 2, 0}, 1, false, ACTS_THEN_FAILS);
	a_failing_call(&(Expected){CLEANUP, CALL_UNLINKAT, false, 2, 0}, 2, true, ACTS_THEN_FAILS);
}

/* Whichever call outlasts the deadline, the step refuses and gives no name afterwards. */
static void every_slow_call(void)
{
	for (size_t index = 0; index < sizeof(CALLS) / sizeof(CALLS[0]); ++index) {
		const Expected *row = &CALLS[index];
		if (row->step == RESERVE || row->step == CLEANUP || row->call == CALL_CLOCK) continue;
		int count = row->count + (row->walks ? depth(g_root) + 1 : 0);
		for (int at = 1; at <= count; ++at) {
			World world;
			reach(&world, row->step);
			g_fault = (Fault){row->call, at, TAKES_TOO_LONG, 0, 0};
			REFUSED(step(&world, row->step), ETIMEDOUT);
			CHECK(g_after_late[CALL_MKDIRAT] == 0 && g_after_late[CALL_LINKAT] == 0);
			CHECK(g_after_late[CALL_GETRANDOM] == 0 && g_after_late[CALL_FDOPENDIR] == 0);
			if (row->step == CAPTURE) CHECK(g_after_late[CALL_OPENAT] == 0);
			if (row->step == READER) CHECK(world.reader == -1);
			if (row->step == ALLOCATE) CHECK(world.output == -1);
			if (row->step == STAGE)
				CHECK(ergopti_archive_publication_named_remaining(world.owner) ==
					(g_calls[CALL_LINKAT] ? 1 : 0));
			finish(&world);
		}
	}
}

/* Which false fact of which look refuses a step: its letters are those of falsify(). */
typedef struct Look {
	Step step;
	Call call;
	int at;
	const char *refused;
	int error;
} Look;
static const Look LOOKS[] = {
	/* The parent may be anybody's; it must stay the same folder. */
	{CREATE, CALL_FSTAT, 1, "id", ESTALE}, {CREATE, CALL_FSTAT, 2, "idtgu", ESTALE},
	{CREATE, CALL_FSTAT, 3, "id", ESTALE}, {CREATE, CALL_FSTATAT, 1, "idtgu", ESTALE},
	{CAPTURE, CALL_FSTAT, 1, "tgu", EPERM},
	{RESERVE, CALL_FSTAT, 1, "id", EPERM}, {RESERVE, CALL_FSTAT, 2, "idtgu", EPERM},
	{ALLOCATE, CALL_FSTAT, 1, "idtgu", ESTALE}, {ALLOCATE, CALL_FSTAT, 2, "tgusn", ESTALE},
	{ALLOCATE, CALL_FSTAT, 3, "idtgu", ESTALE},
	{STAGE, CALL_FSTAT, 1, "id", ESTALE}, {STAGE, CALL_FSTAT, 1, "tgusn", EPERM},
	{STAGE, CALL_FSTAT, 2, "ids", ESTALE}, {STAGE, CALL_FSTAT, 3, "ids", ESTALE},
	{STAGE, CALL_FSTAT, 4, "idtgu", ESTALE}, {STAGE, CALL_FSTAT, 5, "ids", ESTALE},
	{STAGE, CALL_FSTAT, 6, "ids", ESTALE}, {STAGE, CALL_FSTAT, 7, "idtgu", ESTALE},
	{STAGE, CALL_FSTATAT, 1, "idts", ESTALE}, {STAGE, CALL_FSTATAT, 2, "idt", ESTALE},
	{READER, CALL_FSTAT, 1, "idtgus", ESTALE}, {READER, CALL_FSTAT, 2, "idtgu", ESTALE},
	{READER, CALL_FSTAT, 3, "idgus", ESTALE}, {READER, CALL_FSTAT, 4, "idtgu", ESTALE},
	{CLEANUP, CALL_FSTAT, 1, "idtgu", ESTALE}, {CLEANUP, CALL_FSTAT, 3, "ids", ESTALE},
	{CLEANUP, CALL_FSTAT, 5, "id", ESTALE},
	{CLEANUP, CALL_FSTATAT, 1, "idt", ESTALE}, {CLEANUP, CALL_FSTATAT, 3, "idtgu", ESTALE}
};

static void every_false_fact(void)
{
	for (size_t index = 0; index < sizeof(LOOKS) / sizeof(LOOKS[0]); ++index)
		for (const char *fact = LOOKS[index].refused; *fact; ++fact) {
			const Look *look = &LOOKS[index];
			World world;
			reach(&world, look->step);
			g_fault = (Fault){look->call, look->at, LIES, 0, *fact};
			CHECK(step(&world, look->step) == -1);
			CHECK(errno == look->error);
			if (look->step == READER) CHECK(world.reader == -1);
			if (look->step == ALLOCATE) CHECK(world.output == -1);
			/* A step that noted a false identity itself keeps refusing: that is safe. */
			bool noted = look->call == CALL_FSTAT && look->error == ESTALE &&
				((look->step == CREATE && look->at <= 2) || (look->step == STAGE && look->at == 1));
			if (noted || look->step == CAPTURE || look->step == RESERVE) {
				keep(world.owner);
				close_given(&world);
			} else finish(&world);
		}
}

/* ============================= */
/* ======= 5/ The whole ======= */
/* ============================= */

static void a_whole_publication(void)
{
	World world;
	reach(&world, STAGE);
	struct stat output, folder, published;
	CHECK(fstat(world.output, &output) == 0 && output.st_nlink == 0 && (output.st_mode & 07777) == 0600);
	CHECK(entries(world.ground) == 1);
	char path[ERGOPTI_ARCHIVE_PUBLICATION_DISPLAY_BYTES];
	memset(path, 'x', sizeof(path));
	REFUSED(ergopti_archive_publication_copy_display_path(world.owner, path, sizeof(path)), EINVAL);
	CHECK(path[0] == '\0');
	CHECK(ergopti_archive_publication_named_remaining(world.owner) == 0);
	CHECK(step(&world, STAGE) == 0);
	CHECK(ergopti_archive_publication_named_remaining(world.owner) == 1);
	REFUSED(ergopti_archive_publication_copy_display_path(world.owner, path, sizeof(path)), EINVAL);
	REFUSED(ergopti_archive_publication_allocate_reader(world.owner, soon(), &world.reader), EINVAL);
	CHECK(world.reader == -1);
	CHECK(ergopti_archive_publication_commit(world.owner) == 0);
	REFUSED(ergopti_archive_publication_commit(world.owner), EINVAL);
	CHECK(ergopti_archive_publication_copy_display_path(world.owner, path, sizeof(path)) == 0);
	size_t start = strlen(world.ground);
	CHECK(strncmp(path, world.ground, start) == 0);
	CHECK(strncmp(path + start, "/.ergopti-transfer-", 19) == 0);
	CHECK(strspn(path + start + 19, "0123456789abcdef") == 32);
	CHECK(path[start + 51] == '/' && strcmp(path + start + 52, NAME) == 0);
	/* Too small by one byte: nothing is given, not even a part. */
	size_t needed = strlen(path) + 1;
	char *exact = malloc(needed);
	CHECK(exact != NULL);
	CHECK(ergopti_archive_publication_copy_display_path(world.owner, exact, needed) == 0);
	CHECK(strcmp(exact, path) == 0);
	REFUSED(ergopti_archive_publication_copy_display_path(world.owner, exact, needed - 1), ERANGE);
	CHECK(exact[0] == '\0');
	free(exact);
	CHECK(lstat(path, &published) == 0 && published.st_ino == output.st_ino && published.st_nlink == 1);
	path[start + 51] = '\0';
	CHECK(lstat(path, &folder) == 0 && (folder.st_mode & 07777) == 0700);
	/* Each reader has a descriptor of its own on the same bytes. */
	CHECK(step(&world, READER) == 0);
	int first = world.reader;
	CHECK(step(&world, READER) == 0);
	CHECK(first != world.reader && first >= 3 && world.reader >= 3 && first != world.output);
	CHECK((fcntl(first, F_GETFD) & FD_CLOEXEC) != 0);
	char text[LENGTH + 1] = {0};
	CHECK(pread(world.reader, text, LENGTH, 0) == LENGTH && strcmp(text, CONTENT) == 0);
	CHECK(close(first) == 0);
	/* Its descriptors cannot go while the name stands. */
	REFUSED(ergopti_archive_publication_dispose_unpublished(world.owner), EBUSY);
	REFUSED(ergopti_archive_publication_retire(world.owner), EBUSY);
	CHECK(ergopti_archive_publication_descriptors_closed(world.owner) == 0);
	CHECK(entries(world.ground) == 1);
	REFUSED(ergopti_archive_publication_allocate_reader(world.owner, soon(), &first), EINVAL);
	finish(&world);
}

/* The name of the folder is made of the random bytes the kernel gave. */
static void the_folder_name_is_random(void)
{
	World first, second;
	reach(&first, ALLOCATE);
	reach(&second, ALLOCATE);
	char names[2][NAME_MAX + 1];
	for (int index = 0; index < 2; ++index) {
		DIR *scan = opendir(index ? second.ground : first.ground);
		CHECK(scan != NULL);
		for (struct dirent *entry; (entry = readdir(scan)) != NULL;)
			if (strlen(entry->d_name) > 2) strcpy(names[index], entry->d_name);
		CHECK(closedir(scan) == 0);
	}
	CHECK(strcmp(names[0], names[1]) != 0);
	/* Thirty-two digits all alike in one half would not be bytes read in full. */
	bool high = false, low = false;
	for (int at = 18; at < 50; at += 2) {
		high |= names[0][at] != names[0][18];
		low |= names[0][at + 1] != names[0][19];
	}
	CHECK(high && low);
	/* The second world opened its descriptors before the first one ends. */
	int before = first.before;
	first.before = open_descriptors() - (second.before - before);
	second.before = before;
	finish(&first);
	finish(&second);
	World world;
	reach(&world, CREATE);
	g_fault = (Fault){CALL_GETRANDOM, 1, LIES, 0, 0};
	REFUSED(step(&world, CREATE), EIO);
	CHECK(entries(world.ground) == 0);
	finish(&world);
}

static void a_folder_of_somebody_else(void)
{
	World world;
	reach(&world, CAPTURE);
	CHECK(chmod(world.ground, 0750) == 0);
	REFUSED(step(&world, CAPTURE), EPERM);
	finish(&world);
	/* A parent others may read still gets a private child. */
	reach(&world, CREATE);
	CHECK(chmod(world.ground, 0755) == 0);
	CHECK(step(&world, CREATE) == 0);
	finish(&world);
	/* A link never stands for a folder. */
	reach(&world, CAPTURE);
	char link[PATH_MAX];
	CHECK(snprintf(link, sizeof(link), "%s-link", world.ground) > 0);
	CHECK(symlink(world.ground, link) == 0);
	CHECK(ergopti_archive_publication_capture_directory(link, soon(), &world.owner) == -1);
	CHECK(errno == ENOTDIR || errno == ELOOP);
	finish(&world);
}

/* What stands at the wanted name is never replaced, never removed. */
static void a_name_already_taken(void)
{
	World world;
	reach(&world, STAGE);
	char path[PATH_MAX];
	DIR *scan = opendir(world.ground);
	CHECK(scan != NULL);
	for (struct dirent *entry; (entry = readdir(scan)) != NULL;)
		if (entry->d_name[1] == 'e') CHECK(snprintf(path, sizeof(path), "%s/%s/%s", world.ground, entry->d_name, NAME) > 0);
	CHECK(closedir(scan) == 0);
	int other = open(path, O_CREAT | O_EXCL | O_WRONLY, 0600);
	CHECK(other >= 0 && write(other, "mine", 4) == 4 && close(other) == 0);
	REFUSED(step(&world, STAGE), EEXIST);
	CHECK(ergopti_archive_publication_named_remaining(world.owner) == 2);
	int disposition = 7;
	REFUSED(ergopti_archive_publication_cleanup_with_disposition(world.owner, &disposition), ESTALE);
	CHECK(disposition == 1);
	struct stat kept;
	CHECK(stat(path, &kept) == 0 && kept.st_size == 4);
	CHECK(unlink(path) == 0);
	finish(&world);
}

/* A file nobody expected in the folder stops the removal, and says so. */
static void an_unexpected_file(void)
{
	for (int published = 0; published < 2; ++published) {
		World world;
		reach(&world, published ? READER : STAGE);
		char path[PATH_MAX + 64] = "";
		DIR *scan = opendir(world.ground);
		CHECK(scan != NULL);
		for (struct dirent *entry; (entry = readdir(scan)) != NULL;)
			if (entry->d_name[1] == 'e') CHECK(snprintf(path, sizeof(path), "%s/%s/other", world.ground, entry->d_name) > 0);
		CHECK(closedir(scan) == 0);
		CHECK(close(open(path, O_CREAT | O_EXCL | O_WRONLY, 0600)) == 0);
		int disposition = 7;
		REFUSED(ergopti_archive_publication_cleanup_with_disposition(world.owner, &disposition), ENOTEMPTY);
	CHECK(disposition == 1);
		REFUSED(ergopti_archive_publication_cleanup(world.owner), ENOTEMPTY);
		CHECK(ergopti_archive_publication_named_remaining(world.owner) == published);
		CHECK(access(path, F_OK) == 0);
		CHECK(unlink(path) == 0);
		disposition = 7;
		CHECK(ergopti_archive_publication_cleanup_with_disposition(world.owner, &disposition) == 0);
		CHECK(disposition == 0);
		finish(&world);
	}
}

/* The archive somebody removed already is no obstacle. */
static void a_name_already_gone(void)
{
	World world;
	reach(&world, READER);
	char path[ERGOPTI_ARCHIVE_PUBLICATION_DISPLAY_BYTES];
	CHECK(ergopti_archive_publication_copy_display_path(world.owner, path, sizeof(path)) == 0);
	CHECK(unlink(path) == 0);
	finish(&world);
}

/* =================================== */
/* ======= 6/ What is refused ======= */
/* =================================== */

static void refused_paths(void)
{
	char longest[PATH_MAX + 2];
	memset(longest, 'a', sizeof(longest));
	for (size_t at = 0; at < sizeof(longest); at += 200) longest[at] = '/';
	longest[PATH_MAX] = '\0';
	char component[300];
	memset(component, 'a', sizeof(component));
	component[0] = '/';
	component[257] = '\0';
	const char *const paths[] = {NULL, "", "/", "tmp", "tmp/", "/tmp/", "//tmp", "/tmp//x", "/tmp/./x",
		"/tmp/../x", "/.", "/..", longest, component};
	for (size_t index = 0; index < sizeof(paths) / sizeof(paths[0]); ++index) {
		snprintf(g_said, sizeof(g_said), "path %zu", index);
		Publication *owner = NULL;
		errno = 0;
		REFUSED(ergopti_archive_publication_capture_directory(paths[index], soon(), &owner), EINVAL);
	CHECK(owner == NULL);
		REFUSED(ergopti_archive_publication_create_directory(paths[index], soon(), &owner), EINVAL);
	CHECK(owner == NULL);
	}
	/* One byte shorter each is a path like another: it is looked for. */
	longest[PATH_MAX - 1] = '\0';
	component[256] = '\0';
	const char *const absent[] = {longest, component, "/...", "/.a", "/..a"};
	for (size_t index = 0; index < sizeof(absent) / sizeof(absent[0]); ++index) {
		snprintf(g_said, sizeof(g_said), "absent path %zu", index);
		Publication *owner = NULL;
		REFUSED(ergopti_archive_publication_capture_directory(absent[index], soon(), &owner), ENOENT);
	CHECK(owner != NULL);
		CHECK(ergopti_archive_publication_cleanup(owner) == 0);
		CHECK(ergopti_archive_publication_dispose_unpublished(owner) == 0);
	}
	REFUSED(ergopti_archive_publication_capture_directory("/tmp", soon(), NULL), EINVAL);
	REFUSED(ergopti_archive_publication_create_directory("/tmp", soon(), NULL), EINVAL);
	REFUSED(ergopti_archive_publication_reserve(0, NULL), EINVAL);
	Publication *owner = NULL;
	REFUSED(ergopti_archive_publication_reserve(-1, &owner), EINVAL);
	CHECK(owner == NULL);
}

static void refused_deadlines(void)
{
	static const struct { double deadline; int error; } rows[] = {
		{NAN, EINVAL}, {INFINITY, EINVAL}, {-INFINITY, EINVAL}, {0, EINVAL}, {-1, EINVAL},
		{0.5, ETIMEDOUT}, {2000.0, ETIMEDOUT}, {2000.25, 0}
	};
	World world;
	reach(&world, CAPTURE);
	g_time = (struct timespec){2, 0};
	g_time_set = true;
	for (size_t index = 0; index < sizeof(rows) / sizeof(rows[0]); ++index) {
		snprintf(g_said, sizeof(g_said), "deadline %zu", index);
		Publication *owner = NULL;
		int answer = ergopti_archive_publication_capture_directory(world.ground, rows[index].deadline, &owner);
		CHECK(answer == (rows[index].error ? -1 : 0));
		if (rows[index].error) CHECK(errno == rows[index].error);
		CHECK(ergopti_archive_publication_cleanup(owner) == 0);
		CHECK(ergopti_archive_publication_dispose_unpublished(owner) == 0);
	}
	g_time_set = false;
	finish(&world);
}

static void the_clock(void)
{
	static const struct { struct timespec time; double answer; } rows[] = {
		{{0, 0}, 0}, {{1, 500000}, 1000.5}, {{0, 999999999}, 999.999999}, {{0, 1000000000}, -1},
		{{-1, 0}, -1}, {{1, -1}, -1},
		/* The last nanosecond a 64-bit count holds, and the next. */
		{{18446744073, 709551615}, 18446744073709.551615}, {{18446744073, 709551616}, -1},
		{{18446744074, 0}, -1}
	};
	g_time_set = true;
	for (size_t index = 0; index < sizeof(rows) / sizeof(rows[0]); ++index) {
		snprintf(g_said, sizeof(g_said), "time %zu", index);
		g_time = rows[index].time;
		errno = 0;
		CHECK(ergopti_archive_publication_clock_ms() == rows[index].answer);
		CHECK(errno == (rows[index].answer < 0 ? EOVERFLOW : 0));
	}
	g_time_set = false;
	arm((Fault){CALL_CLOCK, 1, FAILS, EPERM, 0});
	REFUSED(ergopti_archive_publication_clock_ms(), EPERM);
	disarm();
	CHECK(ergopti_archive_publication_abi_version() == 1);
}

static void refused_archives(void)
{
	char name[NAME_MAX + 2];
	memset(name, 'n', sizeof(name));
	name[NAME_MAX + 1] = '\0';
	const struct { int64_t length; const char *name; int error; } rows[] = {
		{0, NAME, EINVAL}, {-1, NAME, EINVAL}, {LENGTH, NULL, EINVAL}, {LENGTH, "", EINVAL},
		{LENGTH, ".", EINVAL}, {LENGTH, "..", EINVAL}, {LENGTH, "a/b", EINVAL}, {LENGTH, name, EINVAL},
		{LENGTH - 1, NAME, EPERM}, {LENGTH + 1, NAME, EPERM}
	};
	for (size_t index = 0; index < sizeof(rows) / sizeof(rows[0]); ++index) {
		snprintf(g_said, sizeof(g_said), "archive %zu", index);
		World world;
		reach(&world, STAGE);
		CHECK(ergopti_archive_publication_stage(world.owner, world.output, rows[index].length,
			rows[index].name, soon()) == -1);
		CHECK(errno == rows[index].error);
		/* A wrong call changes nothing: the right one still works. */
		if (rows[index].error == EINVAL) CHECK(step(&world, STAGE) == 0);
		finish(&world);
	}
	World world;
	reach(&world, STAGE);
	REFUSED(ergopti_archive_publication_stage(world.owner, -1, LENGTH, NAME, soon()), EINVAL);
	name[NAME_MAX] = '\0';
	CHECK(ergopti_archive_publication_stage(world.owner, world.output, LENGTH, name, soon()) == 0);
	finish(&world);
	/* One byte is an archive too. */
	reach(&world, STAGE);
	CHECK(ftruncate(world.output, 1) == 0);
	CHECK(ergopti_archive_publication_stage(world.owner, world.output, 1, "a", soon()) == 0);
	finish(&world);
	/* Another file as large as the one given is not the one given. */
	reach(&world, STAGE);
	int other = open(world.ground, O_TMPFILE | O_RDWR | O_CLOEXEC, 0600);
	CHECK(other >= 0 && write(other, CONTENT, LENGTH) == LENGTH);
	REFUSED(ergopti_archive_publication_stage(world.owner, other, LENGTH, NAME, soon()), ESTALE);
	CHECK(close(other) == 0);
	finish(&world);
	/* The namespace the link goes through must be the kernel's. */
	reach(&world, STAGE);
	g_fault = (Fault){CALL_FSTATFS, 1, LIES, 0, 0};
	REFUSED(step(&world, STAGE), EPERM);
	finish(&world);
}

/* A folder given by its owner takes a file made elsewhere, once. */
static void a_given_folder(void)
{
	for (int captured = 0; captured < 2; ++captured) {
		World world;
		reach(&world, captured ? CAPTURE : RESERVE);
		CHECK(step(&world, captured ? CAPTURE : RESERVE) == 0);
		world.output = open(world.ground, O_TMPFILE | O_RDWR | O_CLOEXEC, 0600);
		CHECK(world.output >= 0 && write(world.output, CONTENT, LENGTH) == LENGTH);
		CHECK(step(&world, STAGE) == 0);
		CHECK(ergopti_archive_publication_commit(world.owner) == 0);
		char path[PATH_MAX], wanted[PATH_MAX + 32];
		int told = ergopti_archive_publication_copy_display_path(world.owner, path, sizeof(path));
		/* Only a folder named by its path can be named again. */
		CHECK(told == (captured ? 0 : -1));
		snprintf(wanted, sizeof(wanted), "%s/%s", world.ground, NAME);
		if (captured) CHECK(strcmp(path, wanted) == 0);
		else CHECK(errno == EINVAL);
		CHECK(access(wanted, F_OK) == 0);
		finish(&world);
		CHECK(access(world.ground, F_OK) == 0);
	}
}

static void refused_orders(void)
{
	int given = 7;
	REFUSED(ergopti_archive_publication_allocate_output(NULL, soon(), &given), EINVAL);
	CHECK(given == -1);
	given = 7;
	REFUSED(ergopti_archive_publication_allocate_reader(NULL, soon(), &given), EINVAL);
	CHECK(given == -1);
	REFUSED(ergopti_archive_publication_stage(NULL, 0, LENGTH, NAME, soon()), EINVAL);
	REFUSED(ergopti_archive_publication_commit(NULL), EINVAL);
	REFUSED(ergopti_archive_publication_cleanup(NULL), EBUSY);
	REFUSED(ergopti_archive_publication_retire(NULL), EINVAL);
	REFUSED(ergopti_archive_publication_dispose_unpublished(NULL), EBUSY);
	CHECK(ergopti_archive_publication_descriptors_closed(NULL) == 0);
	CHECK(ergopti_archive_publication_named_remaining(NULL) == 0);
	char text[4] = "abc";
	REFUSED(ergopti_archive_publication_copy_display_path(NULL, text, sizeof(text)), EINVAL);
	CHECK(!text[0]);
	World world;
	reach(&world, ALLOCATE);
	REFUSED(ergopti_archive_publication_copy_display_path(world.owner, NULL, 9), EINVAL);
	text[0] = 'a';
	REFUSED(ergopti_archive_publication_copy_display_path(world.owner, text, 0), EINVAL);
	CHECK(text[0] == 'a');
	REFUSED(ergopti_archive_publication_allocate_output(world.owner, soon(), NULL), EINVAL);
	REFUSED(ergopti_archive_publication_allocate_reader(world.owner, soon(), NULL), EINVAL);
	REFUSED(ergopti_archive_publication_cleanup_with_disposition(world.owner, NULL), EINVAL);
	REFUSED(ergopti_archive_publication_commit(world.owner), EINVAL);
	CHECK(ergopti_archive_publication_descriptors_closed(world.owner) == 0);
	REFUSED(ergopti_archive_publication_dispose_unpublished(world.owner), EBUSY);
	/* One output per folder, even when the first one is still empty. */
	CHECK(step(&world, ALLOCATE) == 0);
	given = 7;
	REFUSED(ergopti_archive_publication_allocate_output(world.owner, soon(), &given), EINVAL);
	CHECK(given == -1);
	finish(&world);
	/* An empty file is no archive, whatever its length is said to be. */
	reach(&world, ALLOCATE);
	CHECK(step(&world, ALLOCATE) == 0);
	REFUSED(step(&world, STAGE), EPERM);
	finish(&world);
	/* An archive that changed since it was published is not read. */
	reach(&world, READER);
	CHECK(pwrite(world.output, "!", 1, LENGTH) == 1);
	REFUSED(step(&world, READER), ESTALE);
	CHECK(world.reader == -1);
	CHECK(ftruncate(world.output, LENGTH) == 0);
	CHECK(step(&world, READER) == 0);
	finish(&world);
}

/* The folder's own name must still fit the path given back. */
static void a_path_that_grows_too_long(void)
{
	char path[PATH_MAX];
	ground(path);
	char base[PATH_MAX];
	strcpy(base, path);
	int folder = open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
	CHECK(folder >= 0);
	/* The name takes 50 bytes and a slash: 4,045 is the first length it does not fit after. */
	const size_t first_refused = PATH_MAX - 51;
	size_t length = strlen(path);
	while (length < first_refused - 1) {
		size_t left = first_refused - 1 - length - 1;
		size_t part = left > 200 ? (left < 210 ? 100 : 200) : left;
		char name[256];
		memset(name, 'd', part);
		name[part] = '\0';
		CHECK(mkdirat(folder, name, 0700) == 0);
		int next = openat(folder, name, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
		CHECK(next >= 0 && close(folder) == 0);
		folder = next;
		path[length] = '/';
		memcpy(path + length + 1, name, part + 1);
		length += part + 1;
	}
	CHECK(strlen(path) == first_refused - 1);
	Publication *owner = NULL;
	CHECK(ergopti_archive_publication_create_directory(path, soon(), &owner) == 0);
	CHECK(ergopti_archive_publication_cleanup(owner) == 0);
	CHECK(ergopti_archive_publication_dispose_unpublished(owner) == 0);
	/* The same folder one letter longer. */
	char *last = strrchr(path, '/') + 1;
	int parent = openat(folder, "..", O_RDONLY | O_DIRECTORY | O_CLOEXEC);
	char longer[256];
	snprintf(longer, sizeof(longer), "%sd", last);
	CHECK(parent >= 0 && renameat(parent, last, parent, longer) == 0);
	strcpy(last, longer);
	owner = NULL;
	REFUSED(ergopti_archive_publication_create_directory(path, soon(), &owner), ENAMETOOLONG);
	CHECK(ergopti_archive_publication_cleanup(owner) == 0);
	CHECK(ergopti_archive_publication_dispose_unpublished(owner) == 0);
	CHECK(close(parent) == 0 && close(folder) == 0);
}

/* ================================================ */
/* ======= 7/ Owners, numbers and two faults ======= */
/* ================================================ */

/* A program started without its standard streams gets the numbers 0 to 2 for its files. */
static void the_lowest_descriptors(void)
{
	for (Step which = CREATE; which < STEP_COUNT; ++which)
		for (int lowest = 0; lowest < 2; ++lowest) {
			World world;
			reach(&world, which);
			int kept = fcntl(lowest, F_DUPFD_CLOEXEC, 100);
			CHECK(kept >= 0 && close(lowest) == 0);
			int answer = step(&world, which);
			int error = errno;
			int before = world.before;
			/* What the step opened may stand at that number until the port ends. */
			if (which != CLEANUP && answer == 0) {
				close_given(&world);
				answer = ergopti_archive_publication_cleanup(world.owner);
				error = errno;
				CHECK(ergopti_archive_publication_descriptors_closed(world.owner) == 1);
			}
			bool freed = fcntl(lowest, F_GETFD) == -1;
			CHECK(dup2(kept, lowest) == lowest && close(kept) == 0);
			errno = error;
			CHECK(answer == 0);
			CHECK(freed);
			world.before = before;
			finish(&world);
		}
}

/* The whole life with one number free from the start: each folder in turn may hold it. */
static void a_life_from_the_lowest_descriptor(void)
{
	for (int lowest = 0; lowest < 2; ++lowest) {
		World world;
		reach(&world, CREATE);
		int kept = fcntl(lowest, F_DUPFD_CLOEXEC, 100);
		CHECK(kept >= 0 && close(lowest) == 0);
		double deadline = soon();
		int answers[5];
		answers[0] = ergopti_archive_publication_create_directory(world.ground, deadline, &world.owner);
		bool held = fcntl(lowest, F_GETFD) != -1;
		answers[1] = ergopti_archive_publication_allocate_output(world.owner, deadline, &world.output);
		answers[2] = write(world.output, CONTENT, LENGTH) == LENGTH ? 0 : -1;
		answers[3] = ergopti_archive_publication_stage(world.owner, world.output, LENGTH, NAME, deadline);
		int open_before = ergopti_archive_publication_descriptors_closed(world.owner);
		close_given(&world);
		answers[4] = ergopti_archive_publication_cleanup(world.owner);
		bool freed = fcntl(lowest, F_GETFD) == -1;
		CHECK(dup2(kept, lowest) == lowest && close(kept) == 0);
		for (int index = 0; index < 5; ++index) CHECK(answers[index] == 0);
		CHECK(held && open_before == 0 && freed);
		finish(&world);
	}
}

static World *g_world;
/* Nobody ends, reads or fills a publication while a step is in the middle of it. */
static void a_visit(void)
{
	bool armed = g_armed;
	g_armed = false;
	Publication *owner = g_world->owner;
	CHECK(owner != NULL);
	int given = 7;
	REFUSED(ergopti_archive_publication_retire(owner), EBUSY);
	REFUSED(ergopti_archive_publication_cleanup(owner), EBUSY);
	REFUSED(ergopti_archive_publication_dispose_unpublished(owner), EBUSY);
	REFUSED(ergopti_archive_publication_allocate_output(owner, soon(), &given), EINVAL);
	REFUSED(ergopti_archive_publication_allocate_reader(owner, soon(), &given), EINVAL);
	REFUSED(ergopti_archive_publication_stage(owner, 0, LENGTH, NAME, soon()), EINVAL);
	REFUSED(ergopti_archive_publication_commit(owner), EINVAL);
	CHECK(ergopti_archive_publication_descriptors_closed(owner) == 0);
	g_armed = armed;
}

static void a_visit_during_a_step(void)
{
	static const struct { Step step; Call call; } visits[] = {
		{CREATE, CALL_OPEN}, {CREATE, CALL_GETRANDOM}, {CAPTURE, CALL_OPEN}, {RESERVE, CALL_FSTAT},
		{ALLOCATE, CALL_FSTAT}, {ALLOCATE, CALL_FCNTL}, {STAGE, CALL_FSTAT}, {STAGE, CALL_LINKAT},
		{READER, CALL_FSTAT}, {READER, CALL_FCNTL}, {CLEANUP, CALL_FSTAT}, {CLEANUP, CALL_UNLINKAT}
	};
	for (size_t index = 0; index < sizeof(visits) / sizeof(visits[0]); ++index) {
		World world;
		reach(&world, visits[index].step);
		g_world = &world;
		g_visited = visits[index].call;
		g_visitor = a_visit;
		CHECK(step(&world, visits[index].step) == 0);
		CHECK(g_visitor == NULL);
		finish(&world);
	}
}

/* Two closings fail while the port ends: the first one is told, and it stays a debt. */
static void two_failing_closings(void)
{
	/* At the end stand the archive, the kernel's list, the folder and its parent. */
	for (int first = 1; first <= 4; ++first)
		for (int second = first + 1; second <= 4; ++second) {
			World world;
			reach(&world, CLEANUP);
			g_fault = (Fault){CALL_CLOSE, first, FAILS, EIO, 0};
			g_second_at = second;
			g_second_error = ENOSPC;
			CHECK(step(&world, CLEANUP) == -1);
			g_second_at = 0;
			CHECK(errno == EIO);
			REFUSED(ergopti_archive_publication_retire(world.owner), EIO);
			CHECK(ergopti_archive_publication_descriptors_closed(world.owner) == 0);
			abandon(&world);
		}
}

/* Ends a port left in the middle of a step: every descriptor goes, each error once. */
static void retire_unfinished(void)
{
	static const struct { Step step; Fault fault; int closings; } rows[] = {
		/* The next folder of the path was open already. */
		{CAPTURE, {CALL_CLOSE, 1, FAILS, EIO, 0}, 1},
		/* The unnamed file has no owner yet. */
		{ALLOCATE, {CALL_FSTAT, 2, FAILS, EIO, 0}, 1},
		{ALLOCATE, {CALL_FCNTL, 1, FAILS, EIO, 0}, 1},
		/* The count of the folder never began. */
		{CLEANUP, {CALL_FDOPENDIR, 1, FAILS, EIO, 0}, 2}
	};
	for (size_t index = 0; index < sizeof(rows) / sizeof(rows[0]); ++index)
		for (int failing = 0; failing <= rows[index].closings; ++failing) {
			World world;
			reach(&world, rows[index].step);
			g_fault = rows[index].fault;
			CHECK(step(&world, rows[index].step) == -1);
			close_given(&world);
			arm((Fault){CALL_CLOSE, failing ? failing : INT_MAX, FAILS, ENOSPC, 0});
			errno = 0;
			int answer = ergopti_archive_publication_retire(world.owner);
			int error = errno;
			disarm();
			CHECK(g_calls[CALL_CLOSE] == rows[index].closings);
			CHECK(answer == -1);
			/* A closing that already failed, a folder still named, or the new failure. */
			CHECK(error == (failing ? ENOSPC : rows[index].step == CAPTURE ? EIO : EBUSY));
			CHECK(!g_closed_twice);
			keep(world.owner);
		}
}

/* The port says a removal may be tried again only while it still holds the very same files. */
static void a_conflict_told_only_when_sure(void)
{
	static const Look looks[] = {
		/* After the count: the folder, its parent, its name, then what the port holds. */
		{READER, CALL_FSTAT, 3, "idtgu", 0}, {READER, CALL_FSTAT, 4, "id", 0},
		{READER, CALL_FSTATAT, 1, "idtgu", 0}, {READER, CALL_FSTAT, 5, "idtgus", 0},
		{STAGE, CALL_FSTAT, 5, "idtgu", 0}
	};
	for (size_t index = 0; index < sizeof(looks) / sizeof(looks[0]); ++index)
		for (const char *fact = looks[index].refused;; ++fact) {
			const Look *look = &looks[index];
			World world;
			reach(&world, look->step);
			char path[PATH_MAX + 64] = "";
			DIR *scan = opendir(world.ground);
			CHECK(scan != NULL);
			for (struct dirent *entry; (entry = readdir(scan)) != NULL;)
				if (entry->d_name[1] == 'e') CHECK(snprintf(path, sizeof(path), "%s/%s/other", world.ground, entry->d_name) > 0);
			CHECK(closedir(scan) == 0);
			CHECK(close(open(path, O_CREAT | O_EXCL | O_WRONLY, 0600)) == 0);
			/* The end of the letters stands for a look that fails. */
			arm((Fault){look->call, look->at, *fact ? LIES : FAILS, EIO, *fact});
			int disposition = 7;
			errno = 0;
			int answer = ergopti_archive_publication_cleanup_with_disposition(world.owner, &disposition);
			int error = errno;
			disarm();
			CHECK(g_calls[look->call] >= look->at);
			CHECK(answer == -1 && error == ENOTEMPTY);
			CHECK(disposition == 0);
			CHECK(unlink(path) == 0);
			g_fault = (Fault){0};
			finish(&world);
			if (!*fact) break;
		}
}

/* A false look at the folder being counted keeps the count's own descriptor. */
static void a_count_of_another_folder(void)
{
	for (int at = 2; at <= 4; at += 2)
		for (const char *fact = "idtgu"; *fact; ++fact) {
			World world;
			reach(&world, CLEANUP);
			g_fault = (Fault){CALL_FSTAT, at, LIES, 0, *fact};
			CHECK(step(&world, CLEANUP) == -1 && errno == ESTALE);
			abandon(&world);
		}
}

int main(int argc, char **argv)
{
	static const struct { const char *name; void (*run)(void); } tests[] = {
		{"every failing call", every_failing_call},
		{"a call that acted before failing", a_call_that_acted_before_failing},
		{"every slow call", every_slow_call},
		{"every false fact", every_false_fact},
		{"a whole publication", a_whole_publication},
		{"the folder name is random", the_folder_name_is_random},
		{"a folder of somebody else", a_folder_of_somebody_else},
		{"a name already taken", a_name_already_taken},
		{"an unexpected file", an_unexpected_file},
		{"a name already gone", a_name_already_gone},
		{"refused paths", refused_paths},
		{"refused deadlines", refused_deadlines},
		{"the clock", the_clock},
		{"refused archives", refused_archives},
		{"a given folder", a_given_folder},
		{"refused orders", refused_orders},
		{"a path that grows too long", a_path_that_grows_too_long},
		{"the lowest descriptors", the_lowest_descriptors},
		{"a life from the lowest descriptor", a_life_from_the_lowest_descriptor},
		{"a visit during a step", a_visit_during_a_step},
		{"two failing closings", two_failing_closings},
		{"retire unfinished", retire_unfinished},
		{"a conflict told only when sure", a_conflict_told_only_when_sure},
		{"a count of another folder", a_count_of_another_folder}
	};
	if (argc != 3 || realpath(argv[1], g_root) == NULL) return 2;
	for (size_t index = 0; index < sizeof(tests) / sizeof(tests[0]); ++index)
		if (strcmp(tests[index].name, argv[2]) == 0) {
			g_case = tests[index].name;
			tests[index].run();
			printf("PASS %s\n", g_case);
			return 0;
		}
	fprintf(stderr, "unknown case: %s\n", argv[2]);
	return 2;
}
