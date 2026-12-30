// apps/ergoptia/src/macos/launcher/Tests/CPOSIXCompatibilityTests/image_alias_test.c
/*
 * MODULE: Program Image Alias Tests
 * DESCRIPTION:
 * Before the launcher replaces a running program, it gives the program's file
 * one more name and a private lease folder, and takes both away once the program
 * ended. Each step runs on a real folder; then every system call of the step
 * fails or describes another file, one at a time, and the step must refuse, say
 * why, and leave neither a name of its own nor an open descriptor behind.
 *
 * FEATURES & RATIONALE:
 * 1. The system calls are the real ones: the linker puts a door before each
 *    (--wrap), which only opens a fault when a test armed it.
 * 2. The tables say what each step promises: which fact of which file refuses
 *    it. A check that disappears makes its row wrong.
 * 3. What macOS answers where Linux differs (its own error codes for a link met
 *    by an opening, its file systems) stays on the list of hardware checks.
 */
#include "OwnedImageAliasCompatibility.h"
#include "c_cases.h"
#include <dirent.h>
#include <fcntl.h>
#include <limits.h>
#include <stdarg.h>
#include <stdbool.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <unistd.h>

typedef ergopti_owned_image_alias Alias;

static char g_root[PATH_MAX];

/* ============================ */
/* ======= 1/ The doors ======= */
/* ============================ */

typedef enum Call {
	CALL_NONE, CALL_REALPATH, CALL_OPEN, CALL_OPENAT, CALL_CLOSE, CALL_FSTAT, CALL_LSTAT, CALL_FSTATAT,
	CALL_FCNTL, CALL_MKDIRAT, CALL_LINKAT, CALL_UNLINKAT, CALL_COUNT
} Call;
static const char *const CALL_NAMES[CALL_COUNT] = {
	"none", "realpath", "open", "openat", "close", "fstat", "lstat", "fstatat", "fcntl", "mkdirat",
	"linkat", "unlinkat"
};

/* LOWEST: the only free descriptor is number 0. STAYS: the parent of a folder is itself. */
typedef enum Effect { FAILS, LIES, LOWEST, STAYS } Effect;

typedef struct Fault {
	Call call;
	int at;
	Effect effect;
	int error;
	char fact;
} Fault;

enum { FAULTS = 3 };
static Fault g_faults[FAULTS];
static bool g_armed;
static int g_calls[CALL_COUNT];
static bool g_closed_twice;
/* The file the last fstat() described. */
static struct stat g_last;
/* How long the real spelling of a folder is said to be; 0 leaves the true one. */
static size_t g_spelled;

/* Counts a call; gives the fault armed for this one, if any. */
static const Fault *door(Call call)
{
	if (!g_armed) return NULL;
	/* A walk that no longer ends must fail, not hang. */
	CHECK(++g_calls[call] < 100);
	for (size_t index = 0; index < FAULTS; ++index)
		if (g_faults[index].call == call && g_faults[index].at == g_calls[call]) return &g_faults[index];
	return NULL;
}

static void arm(void)
{
	g_armed = true;
	memset(g_calls, 0, sizeof(g_calls));
	ROW("%s number %d, effect %d, fact %c", CALL_NAMES[g_faults[0].call], g_faults[0].at,
		(int)g_faults[0].effect, g_faults[0].fact ? g_faults[0].fact : '-');
}

static void forget_faults(void)
{
	memset(g_faults, 0, sizeof(g_faults));
}

/* Falsifies one fact of a file. */
static void falsify(struct stat *info, char fact)
{
	switch (fact) {
	case 'i': ++info->st_ino; break;
	case 'd': ++info->st_dev; break;
	case 'u': ++info->st_uid; break;
	case 't': info->st_mode = (info->st_mode & ~(mode_t)S_IFMT) | S_IFIFO; break;
	case 'g': info->st_mode |= 0020; break;
	case 'o': info->st_mode |= 0002; break;
	case 'x': info->st_mode &= ~(mode_t)0111; break;
	case 'p': info->st_mode |= 0010; break;
	case 'n': ++info->st_nlink; break;
	case 'z': info->st_nlink = 0; break;
	/* The root of another disk, whose number is the one of the folder it is mounted on. */
	case 'm': info->st_ino = g_last.st_ino; info->st_dev = g_last.st_dev + 1; break;
	default: abort();
	}
}

/* Leaves number 0 as the only one a new descriptor may take, then gives the others back. */
static struct rlimit g_descriptors;
int __real_close(int descriptor);
static void only_the_lowest(void)
{
	CHECK(__real_close(STDIN_FILENO) == 0);
	CHECK(getrlimit(RLIMIT_NOFILE, &g_descriptors) == 0);
	struct rlimit one = {1, g_descriptors.rlim_max};
	CHECK(setrlimit(RLIMIT_NOFILE, &one) == 0);
}

static void every_descriptor(void)
{
	int before = errno;
	CHECK(setrlimit(RLIMIT_NOFILE, &g_descriptors) == 0);
	errno = before;
}

/* A door whose real call answers a descriptor or an error. */
#define THROUGH(name, real) do { \
	const Fault *fault = door(name); \
	if (fault != NULL && fault->effect == FAILS) { errno = fault->error; return -1; } \
	bool lowest = fault != NULL && fault->effect == LOWEST; \
	if (lowest) only_the_lowest(); \
	int answer = (real); \
	if (lowest) every_descriptor(); \
	return answer; } while (0)

/* A folder is opened as one; nothing is opened through a link, for writing, or for a later program. */
static void opened(const char *path, int flags)
{
	if (!g_armed) return;
	CHECK((flags & O_CLOEXEC) != 0 && (flags & O_NOFOLLOW) != 0 && (flags & O_ACCMODE) == O_RDONLY);
	CHECK((flags & O_DIRECTORY) != 0 || strncmp(path, ".ergopti-image-", 15) == 0);
}

char *__real_realpath(const char *path, char *resolved);
char *__wrap_realpath(const char *path, char *resolved)
{
	const Fault *fault = door(CALL_REALPATH);
	if (fault != NULL) {
		errno = fault->error;
		return NULL;
	}
	if (!g_armed || g_spelled == 0) return __real_realpath(path, resolved);
	char *spelling = malloc(g_spelled + 1);
	CHECK(spelling != NULL);
	memset(spelling, 'a', g_spelled);
	spelling[0] = '/';
	spelling[g_spelled] = '\0';
	return spelling;
}

int __real_open(const char *path, int flags, ...);
int __wrap_open(const char *path, int flags, ...)
{
	va_list rest;
	va_start(rest, flags);
	mode_t mode = (flags & O_CREAT) != 0 ? va_arg(rest, mode_t) : 0;
	va_end(rest);
	opened(path, flags);
	THROUGH(CALL_OPEN, __real_open(path, flags, mode));
}

int __real_openat(int folder, const char *path, int flags, ...);
int __wrap_openat(int folder, const char *path, int flags, ...)
{
	opened(path, flags);
	THROUGH(CALL_OPENAT, __real_openat(folder,
		fault != NULL && fault->effect == STAYS ? "." : path, flags, 0));
}

/* A descriptor is closed even when an error is reported: closing again would hit another file. */
int __wrap_close(int descriptor)
{
	const Fault *fault = door(CALL_CLOSE);
	int answer = __real_close(descriptor);
	if (answer != 0 && g_armed) g_closed_twice = true;
	if (fault == NULL) return answer;
	errno = fault->error;
	return -1;
}

/* A door whose real call describes a file. */
#define LOOK(name, real) do { \
	const Fault *fault = door(name); \
	if (fault != NULL && fault->effect == FAILS) { errno = fault->error; return -1; } \
	int answer = (real); \
	if (fault != NULL) falsify(info, fault->fact); \
	return answer; } while (0)

int __real_fstat(int descriptor, struct stat *info);
static int look(int descriptor, struct stat *info)
{
	LOOK(CALL_FSTAT, __real_fstat(descriptor, info));
}
int __wrap_fstat(int descriptor, struct stat *info)
{
	int answer = look(descriptor, info);
	if (answer == 0) g_last = *info;
	return answer;
}

int __real_lstat(const char *path, struct stat *info);
int __wrap_lstat(const char *path, struct stat *info)
{
	LOOK(CALL_LSTAT, __real_lstat(path, info));
}

int __real_fstatat(int folder, const char *path, struct stat *info, int flags);
int __wrap_fstatat(int folder, const char *path, struct stat *info, int flags)
{
	LOOK(CALL_FSTATAT, __real_fstatat(folder, path, info, flags));
}

int __real_fcntl(int descriptor, int command, ...);
int __wrap_fcntl(int descriptor, int command, ...)
{
	int value = 0;
	if (command != F_GETFL) {
		va_list rest;
		va_start(rest, command);
		value = va_arg(rest, int);
		va_end(rest);
	}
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

/* ============================= */
/* ======= 2/ The ground ======= */
/* ============================= */

/* Holds both ends of the digits and of the letters a nonce may have. */
#define NONCE "09af09af09af09af09af09af09af0af9"
#define LEASE ".ergopti-lease-" NONCE
#define IMAGE ".ergopti-image-" NONCE

static int open_descriptors(void)
{
	DIR *scan = opendir("/proc/self/fd");
	CHECK(scan != NULL);
	int count = 0;
	while (readdir(scan) != NULL) ++count;
	CHECK(closedir(scan) == 0);
	return count;
}

/* One program in its folder, itself in a private one: ground (0700) / runtime (0755) / ollama. */
typedef struct World {
	char ground[PATH_MAX];
	char runtime[PATH_MAX];
	char program[PATH_MAX];
	char lease[PATH_MAX];
	char image[PATH_MAX];
	int source;
	int before;
	Alias owner;
	Alias guest;
} World;

static bool is_there(const char *path)
{
	struct stat info;
	return lstat(path, &info) == 0;
}

/* Which names stand beside the program: 1 the lease, 2 the image. */
static int names_left(const World *world)
{
	CHECK(is_there(world->program));
	return (is_there(world->lease) ? 1 : 0) + (is_there(world->image) ? 2 : 0);
}

static struct stat described(const char *path)
{
	struct stat info;
	CHECK(lstat(path, &info) == 0);
	return info;
}

/* Puts a new file somewhere, with exactly these rights. */
static void write_file(const char *path, const char *text, mode_t mode)
{
	int file = open(path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0600);
	CHECK(file >= 0 && write(file, text, strlen(text)) == (ssize_t)strlen(text));
	CHECK(fchmod(file, mode) == 0 && close(file) == 0);
}

#define JOIN(target, folder, name) \
	CHECK(snprintf(target, sizeof(target), "%s/%s", folder, name) < (int)sizeof(target))

static void build(World *world, mode_t rights)
{
	static int made = 0;
	memset(world, 0, sizeof(*world));
	/* What was in the memory of an alias before means nothing. */
	memset(&world->owner, 0x55, sizeof(world->owner));
	memset(&world->guest, 0x55, sizeof(world->guest));
	forget_faults();
	char name[32];
	snprintf(name, sizeof(name), "ground-%d", made++);
	JOIN(world->ground, g_root, name);
	JOIN(world->runtime, world->ground, "runtime");
	JOIN(world->program, world->runtime, "ollama");
	JOIN(world->lease, world->runtime, LEASE);
	JOIN(world->image, world->runtime, IMAGE);
	CHECK(mkdir(world->ground, 0700) == 0);
	CHECK(mkdir(world->runtime, 0700) == 0 && chmod(world->runtime, 0755) == 0);
	write_file(world->program, "a program", rights);
	world->before = open_descriptors();
	world->source = open(world->program, O_RDONLY | O_CLOEXEC);
	CHECK(world->source >= 0);
}

/* ============================ */
/* ======= 3/ The steps ======= */
/* ============================ */

typedef enum Step { CREATE, ADMIT, RETIRE, CLOSE } Step;

/* What the one that made the alias tells the one that borrows it. */
typedef struct Proof {
	uint64_t directory_device, directory_inode, ancestor_device, ancestor_inode;
	uint64_t lease_device, lease_inode, device, inode;
} Proof;

static Proof proof_of(const Alias *alias)
{
	return (Proof){alias->directory_device, alias->directory_inode, alias->ancestor_device,
		alias->ancestor_inode, alias->lease_device, alias->lease_inode, alias->device, alias->inode};
}

static int admit(World *world, const Proof *proof)
{
	return ergopti_image_alias_admit(world->runtime, NONCE, proof->directory_device,
		proof->directory_inode, proof->ancestor_device, proof->ancestor_inode, proof->lease_device,
		proof->lease_inode, proof->device, proof->inode, &world->guest);
}

/* Runs one step under the armed faults; the answer is the module's own. */
static int step(World *world, Step which)
{
	Proof proof = proof_of(&world->owner);
	int answer = -1;
	arm();
	/* The error of an earlier call says nothing about this step. */
	errno = ENOTTY;
	switch (which) {
	case CREATE:
		answer = ergopti_image_alias_create(world->source, world->runtime, NONCE, &world->owner);
		break;
	case ADMIT: answer = admit(world, &proof); break;
	case RETIRE: answer = ergopti_image_alias_retire(&world->owner); break;
	case CLOSE: answer = ergopti_image_alias_close(&world->owner); break;
	}
	g_armed = false;
	return answer;
}

/* Brings a new world to just before a step. */
static void reach(World *world, Step wanted)
{
	build(world, 0755);
	if (wanted != CREATE) CHECK(step(world, CREATE) == 0);
}

static void all_closed(const Alias *alias)
{
	CHECK(alias->directory_fd == -1 && alias->lease_fd == -1);
	CHECK(alias->image_fd == -1 && alias->ancestor_fd == -1);
}

/* Ends a world: the owner retires with this answer, and leaves only these names. */
static void finish(World *world, int answer, int names)
{
	forget_faults();
	CHECK(step(world, RETIRE) == answer);
	CHECK(names_left(world) == names);
	if (names != 0) CHECK(ergopti_image_alias_close(&world->owner) == 0);
	all_closed(&world->owner);
	/* Asked again, it says the same and closes nothing of others. */
	CHECK(step(world, RETIRE) == answer);
	if (world->source >= 0) CHECK(close(world->source) == 0);
	CHECK(open_descriptors() == world->before);
	CHECK(!g_closed_twice);
}

/* ================================================= */
/* ======= 4/ Every system call of every step ======= */
/* ================================================= */

/* One kind of call of a step, and how many there are. */
typedef struct Expected {
	Step step;
	Call call;
	int count;
} Expected;
static const Expected CALLS[] = {
	{CREATE, CALL_REALPATH, 1}, {CREATE, CALL_OPEN, 1}, {CREATE, CALL_LSTAT, 1},
	{CREATE, CALL_FCNTL, 4}, {CREATE, CALL_FSTAT, 7}, {CREATE, CALL_OPENAT, 2},
	{CREATE, CALL_CLOSE, 2}, {CREATE, CALL_FSTATAT, 2}, {CREATE, CALL_MKDIRAT, 1},
	{CREATE, CALL_LINKAT, 1},
	{ADMIT, CALL_REALPATH, 1}, {ADMIT, CALL_OPEN, 1}, {ADMIT, CALL_LSTAT, 1}, {ADMIT, CALL_FCNTL, 1},
	{ADMIT, CALL_FSTAT, 6}, {ADMIT, CALL_OPENAT, 3}, {ADMIT, CALL_CLOSE, 1},
	{RETIRE, CALL_FSTATAT, 2}, {RETIRE, CALL_FSTAT, 2}, {RETIRE, CALL_UNLINKAT, 2},
	{RETIRE, CALL_CLOSE, 4}, {CLOSE, CALL_CLOSE, 4}
};

/* Why a step refuses when a call fails with an input or output error. */
static int reason(const Expected *row, int at)
{
	/* A source whose mode of opening nobody can tell may be open for writing. */
	if (row->step == CREATE && row->call == CALL_FCNTL && at == 2) return EPERM;
	/* A borrowed name that does not open is no name to borrow. */
	if (row->step == ADMIT && row->call == CALL_OPENAT && at >= 2) return EBADF;
	return EIO;
}

static void a_failing_call(const Expected *row, int at)
{
	World world;
	reach(&world, row->step);
	g_faults[0] = (Fault){row->call, at, FAILS, EIO, 0};
	CHECK(step(&world, row->step) == reason(row, at));
	forget_faults();
	/* A descriptor that could not be closed is a debt the alias keeps telling. */
	int debt = row->call == CALL_CLOSE ? EIO : 0;
	switch (row->step) {
	case CREATE:
		CHECK(world.owner.close_error == debt);
		/* The new lease could not be opened: nothing proves which folder has its name. */
		if (row->call == CALL_OPENAT && at == 2) {
			CHECK(names_left(&world) == 1);
			finish(&world, ESTALE, 1);
			CHECK(rmdir(world.lease) == 0);
			return;
		}
		break;
	case ADMIT:
		CHECK(world.guest.close_error == debt);
		CHECK(ergopti_image_alias_retire(&world.guest) == debt);
		all_closed(&world.guest);
		CHECK(names_left(&world) == 3);
		debt = 0;
		break;
	case RETIRE:
		if (row->call == CALL_CLOSE) {
			CHECK(names_left(&world) == 0);
			all_closed(&world.owner);
			break;
		}
		/* What was not taken away is still owned, and still there. */
		CHECK(names_left(&world) == (row->call == CALL_UNLINKAT && at == 2 ? 2 : 3));
		CHECK(world.owner.image_created == 1);
		CHECK(world.owner.lease_created == (row->call == CALL_UNLINKAT && at == 2 ? 0 : 1));
		break;
	case CLOSE:
		all_closed(&world.owner);
		CHECK(names_left(&world) == 3);
		CHECK(step(&world, CLOSE) == EIO);
		CHECK(rmdir(world.lease) == 0 && unlink(world.image) == 0);
		CHECK(close(world.source) == 0 && open_descriptors() == world.before && !g_closed_twice);
		return;
	}
	finish(&world, debt, 0);
}

static void every_failing_call(void)
{
	for (size_t index = 0; index < sizeof(CALLS) / sizeof(CALLS[0]); ++index) {
		const Expected *row = &CALLS[index];
		World whole;
		reach(&whole, row->step);
		CHECK(step(&whole, row->step) == 0);
		ROW("%s in step %d", CALL_NAMES[row->call], (int)row->step);
		CHECK(g_calls[row->call] == row->count);
		if (row->step == ADMIT) CHECK(ergopti_image_alias_close(&whole.guest) == 0);
		if (row->step == CLOSE) {
			CHECK(rmdir(whole.lease) == 0 && unlink(whole.image) == 0);
			CHECK(close(whole.source) == 0 && open_descriptors() == whole.before);
		} else finish(&whole, 0, 0);
		for (int at = 1; at <= row->count; ++at) a_failing_call(row, at);
	}
}

/* The first closing that fails is the one told, whatever fails before or after it. */
static void the_first_debt(void)
{
	static const struct {
		Fault faults[FAULTS];
		int answer;
		int debt;
	} CASES[] = {
		{{{CALL_FSTAT, 2, FAILS, EIO, 0}, {CALL_CLOSE, 1, FAILS, ENOSPC, 0}}, EIO, ENOSPC},
		{{{CALL_FSTAT, 2, LIES, 0, 't'}, {CALL_CLOSE, 1, FAILS, ENOSPC, 0}}, EPERM, ENOSPC},
		{{{CALL_OPENAT, 1, FAILS, EIO, 0}, {CALL_CLOSE, 1, FAILS, ENOSPC, 0}}, EIO, ENOSPC},
		{{{CALL_FSTAT, 3, FAILS, EIO, 0}, {CALL_CLOSE, 1, FAILS, ENOSPC, 0},
			{CALL_CLOSE, 2, FAILS, EDQUOT, 0}}, EIO, ENOSPC},
		{{{CALL_CLOSE, 1, FAILS, ENOSPC, 0}, {CALL_CLOSE, 2, FAILS, EDQUOT, 0}}, ENOSPC, ENOSPC},
		{{{CALL_OPENAT, 1, STAYS, 0, 0}, {CALL_CLOSE, 2, FAILS, EDQUOT, 0}}, EPERM, EDQUOT}
	};
	for (size_t index = 0; index < sizeof(CASES) / sizeof(CASES[0]); ++index) {
		World world;
		reach(&world, CREATE);
		memcpy(g_faults, CASES[index].faults, sizeof(g_faults));
		CHECK(step(&world, CREATE) == CASES[index].answer);
		CHECK(world.owner.close_error == CASES[index].debt);
		finish(&world, CASES[index].debt, 0);
	}
	World world;
	reach(&world, RETIRE);
	g_faults[0] = (Fault){CALL_CLOSE, 2, FAILS, ENOSPC, 0};
	g_faults[1] = (Fault){CALL_CLOSE, 4, FAILS, EDQUOT, 0};
	CHECK(step(&world, RETIRE) == ENOSPC);
	finish(&world, ENOSPC, 0);
}

/* Which false facts of which look refuse a step: the letters are those of falsify(). */
typedef struct Look {
	Step step;
	Call call;
	int at;
	const char *refused;
	int error;
} Look;
static const Look LOOKS[] = {
	/* The folder: ours, written by nobody else, and still the one of its name. */
	{CREATE, CALL_FSTAT, 1, "tugoid", ESTALE}, {CREATE, CALL_LSTAT, 1, "id", ESTALE},
	/* Every folder of the walk to the private one. */
	{CREATE, CALL_FSTAT, 2, "tugo", EPERM}, {CREATE, CALL_FSTAT, 4, "tugo", EPERM},
	/* The program: a file of ours that runs, with a single name, the one it was opened by. */
	{CREATE, CALL_FSTAT, 5, "tuxn", EPERM}, {CREATE, CALL_FSTAT, 5, "id", ESTALE},
	{CREATE, CALL_FSTATAT, 1, "tid", ESTALE},
	/* The lease: a folder of ours, open to nobody else. */
	{CREATE, CALL_FSTAT, 6, "tup", EPERM},
	/* The new name: the program itself, which now has two. */
	{CREATE, CALL_FSTAT, 7, "tu", EPERM}, {CREATE, CALL_FSTAT, 7, "idn", ESTALE},
	{CREATE, CALL_FSTATAT, 2, "tid", ESTALE},
	{ADMIT, CALL_FSTAT, 1, "tugoid", ESTALE}, {ADMIT, CALL_LSTAT, 1, "id", ESTALE},
	{ADMIT, CALL_FSTAT, 4, "id", ESTALE}, {ADMIT, CALL_FSTAT, 5, "tup", EPERM},
	{ADMIT, CALL_FSTAT, 5, "id", ESTALE}, {ADMIT, CALL_FSTAT, 6, "tu", EPERM},
	{ADMIT, CALL_FSTAT, 6, "idxnz", ESTALE},
	/* A name that became another file's is not taken away. */
	{RETIRE, CALL_FSTATAT, 1, "id", ESTALE}, {RETIRE, CALL_FSTAT, 1, "id", ESTALE},
	{RETIRE, CALL_FSTATAT, 2, "id", ESTALE}, {RETIRE, CALL_FSTAT, 2, "id", ESTALE}
};

static void every_false_fact(void)
{
	for (size_t index = 0; index < sizeof(LOOKS) / sizeof(LOOKS[0]); ++index)
		for (const char *fact = LOOKS[index].refused; *fact; ++fact) {
			const Look *row = &LOOKS[index];
			World world;
			reach(&world, row->step);
			g_faults[0] = (Fault){row->call, row->at, LIES, 0, *fact};
			CHECK(step(&world, row->step) == row->error);
			if (row->step == RETIRE) {
				CHECK(g_calls[CALL_UNLINKAT] == 0 && g_calls[CALL_CLOSE] == 0);
				CHECK(names_left(&world) == 3);
			}
			if (row->step == ADMIT) {
				CHECK(ergopti_image_alias_close(&world.guest) == 0);
				CHECK(names_left(&world) == 3);
			}
			finish(&world, 0, 0);
		}
	/* The descriptor and the new name agree with each other, but not with the program. */
	for (const char *fact = "id"; *fact; ++fact) {
		World world;
		reach(&world, CREATE);
		g_faults[0] = (Fault){CALL_FSTAT, 7, LIES, 0, *fact};
		g_faults[1] = (Fault){CALL_FSTATAT, 2, LIES, 0, *fact};
		CHECK(step(&world, CREATE) == ESTALE);
		finish(&world, 0, 0);
	}
}

/* Number 0 is a descriptor like the others, and any free one will do. */
static void the_lowest_descriptor(void)
{
	static const struct { Step step; Call call; int at; } CASES[] = {
		{CREATE, CALL_OPEN, 1}, {CREATE, CALL_FCNTL, 1}, {CREATE, CALL_OPENAT, 1},
		{CREATE, CALL_FCNTL, 3}, {CREATE, CALL_FCNTL, 4}, {CREATE, CALL_OPENAT, 2},
		{ADMIT, CALL_OPEN, 1}, {ADMIT, CALL_FCNTL, 1}, {ADMIT, CALL_OPENAT, 1},
		{ADMIT, CALL_OPENAT, 2}, {ADMIT, CALL_OPENAT, 3}
	};
	for (size_t index = 0; index < sizeof(CASES) / sizeof(CASES[0]); ++index) {
		World world;
		reach(&world, CASES[index].step);
		g_faults[0] = (Fault){CASES[index].call, CASES[index].at, LOWEST, 0, 0};
		CHECK(step(&world, CASES[index].step) == 0);
		if (CASES[index].step == ADMIT) CHECK(ergopti_image_alias_close(&world.guest) == 0);
		forget_faults();
		CHECK(step(&world, RETIRE) == 0);
		CHECK(names_left(&world) == 0);
		errno = 0;
		CHECK(fcntl(STDIN_FILENO, F_GETFD, 0) == -1 && errno == EBADF);
		CHECK(__real_open("/dev/null", O_RDONLY) == STDIN_FILENO);
		finish(&world, 0, 0);
	}
	/* The program itself may be the one held by number 0. */
	for (int fails = 0; fails < 2; ++fails) {
		World world;
		reach(&world, CREATE);
		CHECK(dup2(world.source, STDIN_FILENO) == STDIN_FILENO && close(world.source) == 0);
		world.source = STDIN_FILENO;
		if (fails) g_faults[0] = (Fault){CALL_FSTAT, 5, FAILS, EIO, 0};
		CHECK(step(&world, CREATE) == (fails ? EIO : 0));
		forget_faults();
		CHECK(step(&world, RETIRE) == 0 && close(STDIN_FILENO) == 0);
		CHECK(__real_open("/dev/null", O_RDONLY) == STDIN_FILENO);
		world.source = -1;
		finish(&world, 0, 0);
	}
}

/* ============================= */
/* ======= 5/ The whole ======= */
/* ============================= */

/* A descriptor held by an alias is the file of this path. */
static void holds(int descriptor, const char *path, uint64_t device, uint64_t inode)
{
	struct stat held, named = described(path);
	CHECK(fstat(descriptor, &held) == 0);
	CHECK(held.st_ino == named.st_ino && held.st_dev == named.st_dev);
	CHECK(inode == named.st_ino && device == (uint32_t)named.st_dev);
	CHECK((fcntl(descriptor, F_GETFD, 0) & FD_CLOEXEC) != 0);
}

static void holds_everything(const World *world, const Alias *alias)
{
	holds(alias->directory_fd, world->runtime, alias->directory_device, alias->directory_inode);
	holds(alias->ancestor_fd, world->ground, alias->ancestor_device, alias->ancestor_inode);
	holds(alias->lease_fd, world->lease, alias->lease_device, alias->lease_inode);
	holds(alias->image_fd, world->image, alias->device, alias->inode);
	CHECK(strcmp(alias->nonce, NONCE) == 0 && strcmp(alias->executable, world->image) == 0);
	CHECK(alias->close_error == 0);
}

static void a_whole_life(void)
{
	World world;
	reach(&world, CREATE);
	CHECK(step(&world, CREATE) == 0);
	holds_everything(&world, &world.owner);
	CHECK(world.owner.lease_created == 1 && world.owner.image_created == 1);
	struct stat lease = described(world.lease), image = described(world.image);
	CHECK(S_ISDIR(lease.st_mode) && (lease.st_mode & 07777) == 0700);
	CHECK(image.st_ino == described(world.program).st_ino && image.st_nlink == 2);
	/* The program's own name goes away, as it does when a new version replaces it. */
	for (int links = 2; links >= 1; --links) {
		ROW("%d name(s)", links);
		CHECK(step(&world, ADMIT) == 0);
		holds_everything(&world, &world.guest);
		CHECK(world.guest.lease_created == 0 && world.guest.image_created == 0);
		CHECK(ergopti_image_alias_close(&world.guest) == 0);
		all_closed(&world.guest);
		CHECK(names_left(&world) == 3);
		if (links == 2) {
			CHECK(unlink(world.program) == 0);
			write_file(world.program, "the next version", 0755);
		}
	}
	CHECK(step(&world, RETIRE) == 0);
	CHECK(world.owner.lease_created == 0 && world.owner.image_created == 0);
	CHECK(described(world.program).st_nlink == 1);
	finish(&world, 0, 0);
}

/* A borrower names every file it was told of; one that differs is refused. */
static void every_part_of_the_proof(void)
{
	World world;
	reach(&world, ADMIT);
	Proof proof = proof_of(&world.owner);
	uint64_t *parts[] = {&proof.directory_device, &proof.directory_inode, &proof.ancestor_device,
		&proof.ancestor_inode, &proof.lease_device, &proof.lease_inode, &proof.device, &proof.inode};
	for (size_t index = 0; index < sizeof(parts) / sizeof(parts[0]); ++index) {
		ROW("part %zu", index);
		++*parts[index];
		CHECK(admit(&world, &proof) == ESTALE);
		CHECK(ergopti_image_alias_close(&world.guest) == 0);
		--*parts[index];
	}
	CHECK(admit(&world, &proof) == 0);
	CHECK(ergopti_image_alias_close(&world.guest) == 0);
	finish(&world, 0, 0);
}

/* ================================ */
/* ======= 6/ What is asked ======= */
/* ================================ */

/* A request that is refused before anything is touched. */
static void refused_request(World *world, const char *directory, const char *nonce)
{
	memset(&world->owner, 0x55, sizeof(world->owner));
	arm();
	CHECK(ergopti_image_alias_create(world->source, directory, nonce, &world->owner) == EINVAL);
	CHECK(ergopti_image_alias_admit(directory, nonce, 1, 1, 1, 1, 1, 1, 1, 1, &world->guest) == EINVAL);
	g_armed = false;
	for (int call = 0; call < CALL_COUNT; ++call) CHECK(g_calls[call] == 0);
	all_closed(&world->owner);
	CHECK(world->owner.lease_created == 0 && world->owner.image_created == 0);
	CHECK(world->owner.close_error == 0 && world->owner.inode == 0);
	CHECK(world->owner.executable[0] == '\0' && names_left(world) == 0);
}

static void a_wrong_request(void)
{
	World world;
	reach(&world, CREATE);
	refused_request(&world, NULL, NONCE);
	refused_request(&world, "", NONCE);
	CHECK(chdir(world.ground) == 0);
	refused_request(&world, "runtime", NONCE);
	refused_request(&world, world.runtime, NULL);
	refused_request(&world, world.runtime, "");
	refused_request(&world, world.runtime, NONCE "0");
	/* Every neighbor of the allowed characters, first and last. */
	for (const char *wrong = "/:`gAF"; *wrong; ++wrong)
		for (int at = 0; at < 32; at += 31) {
			char nonce[] = NONCE;
			nonce[at] = *wrong;
			ROW("nonce %s", nonce);
			refused_request(&world, world.runtime, nonce);
		}
	char shorter[] = NONCE;
	shorter[31] = '\0';
	refused_request(&world, world.runtime, shorter);
	CHECK(ergopti_image_alias_create(world.source, world.runtime, NONCE, NULL) == EINVAL);
	CHECK(ergopti_image_alias_admit(world.runtime, NONCE, 1, 1, 1, 1, 1, 1, 1, 1, NULL) == EINVAL);
	CHECK(ergopti_image_alias_close(NULL) == EINVAL && ergopti_image_alias_retire(NULL) == EINVAL);
	/* Nothing after the end of the nonce is read. */
	char *exact = malloc(33);
	CHECK(exact != NULL);
	memcpy(exact, NONCE, 33);
	CHECK(ergopti_image_alias_create(world.source, world.runtime, exact, &world.owner) == 0);
	free(exact);
	finish(&world, 0, 0);
}

/* The alias is told by its real path, whole or not at all. */
static void the_path_of_the_alias(void)
{
	World world;
	reach(&world, CREATE);
	char link[PATH_MAX], through[PATH_MAX];
	JOIN(link, g_root, "link");
	JOIN(through, link, "runtime");
	CHECK(symlink(world.ground, link) == 0);
	CHECK(ergopti_image_alias_create(world.source, through, NONCE, &world.owner) == 0);
	CHECK(strcmp(world.owner.executable, world.image) == 0);
	finish(&world, 0, 0);
	CHECK(unlink(link) == 0);

	/* 48 characters follow the folder, and 4096 hold the path and its end. */
	reach(&world, CREATE);
	g_spelled = 4048;
	CHECK(step(&world, CREATE) == ENAMETOOLONG);
	CHECK(g_calls[CALL_OPEN] == 0);
	finish(&world, 0, 0);
	reach(&world, CREATE);
	g_spelled = 4047;
	CHECK(step(&world, CREATE) == 0);
	CHECK(strlen(world.owner.executable) == 4095);
	CHECK(strcmp(world.owner.executable + 4047, "/" IMAGE) == 0);
	g_spelled = 0;
	finish(&world, 0, 0);
}

/* The walk ends at the first folder open to nobody else, and only there. */
static void the_private_folder(void)
{
	World world;
	reach(&world, CREATE);
	CHECK(chmod(world.runtime, 0700) == 0);
	CHECK(step(&world, CREATE) == 0);
	holds(world.owner.ancestor_fd, world.runtime, world.owner.ancestor_device, world.owner.ancestor_inode);
	CHECK(g_calls[CALL_OPENAT] == 1);
	finish(&world, 0, 0);
	/* No folder is private up to the root of the disk. */
	reach(&world, CREATE);
	g_faults[0] = (Fault){CALL_OPENAT, 1, STAYS, 0, 0};
	CHECK(step(&world, CREATE) == EPERM);
	finish(&world, 0, 0);
	/* Two disks number their files alike: the walk goes on through a mount point. */
	reach(&world, CREATE);
	g_faults[0] = (Fault){CALL_FSTAT, 3, LIES, 0, 'm'};
	CHECK(step(&world, CREATE) == 0);
	finish(&world, 0, 0);
}

/* The source must be the program, open for reading only, and able to run. */
static void the_program_given(void)
{
	static const struct { mode_t rights; int answer; } RIGHTS[] = {
		{0755, 0}, {0744, 0}, {0654, 0}, {0645, 0}, {0644, EPERM}, {0666, EPERM}
	};
	for (size_t index = 0; index < sizeof(RIGHTS) / sizeof(RIGHTS[0]); ++index) {
		World world;
		build(&world, RIGHTS[index].rights);
		CHECK(step(&world, CREATE) == RIGHTS[index].answer);
		ROW("rights %o", (unsigned)RIGHTS[index].rights);
		finish(&world, 0, 0);
	}
	static const int WRITERS[] = {O_RDWR, O_WRONLY};
	for (size_t index = 0; index < 2; ++index) {
		World world;
		reach(&world, CREATE);
		CHECK(close(world.source) == 0);
		world.source = open(world.program, WRITERS[index] | O_CLOEXEC);
		CHECK(world.source >= 0);
		CHECK(step(&world, CREATE) == EPERM);
		finish(&world, 0, 0);
	}
	World world;
	reach(&world, CREATE);
	int kept = world.source;
	world.source = -1;
	CHECK(step(&world, CREATE) == EBADF);
	world.source = kept;
	finish(&world, 0, 0);
	/* A link to the program is not the program, and another program is not it either. */
	reach(&world, CREATE);
	char moved[PATH_MAX];
	JOIN(moved, world.ground, "moved");
	CHECK(rename(world.program, moved) == 0 && symlink(moved, world.program) == 0);
	CHECK(step(&world, CREATE) == ESTALE);
	CHECK(ergopti_image_alias_close(&world.owner) == 0);
	CHECK(unlink(world.program) == 0);
	write_file(world.program, "another", 0755);
	CHECK(step(&world, CREATE) == ESTALE);
	finish(&world, 0, 0);
}

/* A borrowed image must still be able to run, whoever may run it. */
static void the_borrowed_rights(void)
{
	static const struct { mode_t rights; int answer; } RIGHTS[] = {
		{0744, 0}, {0654, 0}, {0645, 0}, {0644, ESTALE}, {0666, ESTALE}
	};
	World world;
	reach(&world, ADMIT);
	for (size_t index = 0; index < sizeof(RIGHTS) / sizeof(RIGHTS[0]); ++index) {
		CHECK(chmod(world.image, RIGHTS[index].rights) == 0);
		CHECK(step(&world, ADMIT) == RIGHTS[index].answer);
		ROW("rights %o", (unsigned)RIGHTS[index].rights);
		CHECK(ergopti_image_alias_close(&world.guest) == 0);
	}
	finish(&world, 0, 0);
}

/* ================================== */
/* ======= 7/ What others put ======= */
/* ================================== */

/* A name somebody else took first stays theirs. */
static void names_already_taken(void)
{
	World world;
	reach(&world, CREATE);
	CHECK(mkdir(world.lease, 0755) == 0);
	CHECK(step(&world, CREATE) == EEXIST);
	finish(&world, 0, 1);
	CHECK(rmdir(world.lease) == 0);
	reach(&world, CREATE);
	write_file(world.image, "foreign", 0600);
	CHECK(step(&world, CREATE) == EEXIST);
	finish(&world, 0, 2);
	CHECK(described(world.image).st_size == 7);
}

/* What replaced a name of ours is never taken away; the rest waits for a later try. */
static void names_replaced(void)
{
	World world;
	char aside[PATH_MAX], inside[PATH_MAX];
	reach(&world, RETIRE);
	JOIN(aside, world.ground, "aside");
	JOIN(inside, world.lease, "foreign");
	CHECK(rename(world.image, aside) == 0);
	write_file(world.image, "foreign", 0600);
	CHECK(step(&world, RETIRE) == ESTALE);
	CHECK(names_left(&world) == 3 && described(world.image).st_size == 7);
	CHECK(rename(aside, world.image) == 0);

	CHECK(rename(world.lease, aside) == 0 && mkdir(world.lease, 0700) == 0);
	CHECK(step(&world, RETIRE) == ESTALE);
	CHECK(names_left(&world) == 3);
	CHECK(rmdir(world.lease) == 0 && rename(aside, world.lease) == 0);

	write_file(inside, "foreign", 0600);
	CHECK(step(&world, RETIRE) == ENOTEMPTY);
	CHECK(names_left(&world) == 3 && is_there(inside));
	CHECK(unlink(inside) == 0);
	finish(&world, 0, 0);
}

/* A name whose descriptor is gone can no longer be proved ours: it stays. */
static void names_without_descriptor(void)
{
	for (int which = 0; which < 3; ++which) {
		World world;
		reach(&world, RETIRE);
		int *lost[] = {&world.owner.directory_fd, &world.owner.lease_fd, &world.owner.image_fd};
		int kept = *lost[which];
		*lost[which] = -1;
		CHECK(step(&world, RETIRE) == ESTALE);
		ROW("descriptor %d", which);
		for (int call = 0; call < CALL_COUNT; ++call) CHECK(g_calls[call] == 0);
		CHECK(names_left(&world) == 3);
		*lost[which] = kept;
		finish(&world, 0, 0);
	}
	World world;
	reach(&world, CLOSE);
	CHECK(step(&world, CLOSE) == 0);
	all_closed(&world.owner);
	CHECK(step(&world, RETIRE) == ESTALE);
	finish(&world, ESTALE, 3);
	CHECK(rmdir(world.lease) == 0 && unlink(world.image) == 0);
}

static const CCase tests[] = {
		{"a whole life", a_whole_life},
		{"every part of the proof", every_part_of_the_proof},
		{"every failing call", every_failing_call},
		{"the first debt", the_first_debt},
		{"every false fact", every_false_fact},
		{"the lowest descriptor", the_lowest_descriptor},
		{"a wrong request", a_wrong_request},
		{"the path of the alias", the_path_of_the_alias},
		{"the private folder", the_private_folder},
		{"the program given", the_program_given},
		{"the borrowed rights", the_borrowed_rights},
		{"names already taken", names_already_taken},
		{"names replaced", names_replaced},
		{"names without descriptor", names_without_descriptor}
	};

/* The scratch folder comes before the case's name. */
int main(int argc, char **argv)
{
	CHECK(argc == 3 && realpath(argv[1], g_root) != NULL);
	/* Number 0 is taken whatever started the program, so that a case can free it. */
	int null = __real_open("/dev/null", O_RDONLY);
	CHECK(null >= 0);
	if (null != STDIN_FILENO) CHECK(dup2(null, STDIN_FILENO) == STDIN_FILENO && __real_close(null) == 0);
	for (size_t index = 0; index < sizeof(tests) / sizeof(tests[0]); ++index)
		if (strcmp(tests[index].name, argv[2]) == 0) {
			tests[index].run();
			printf("PASS %s\n", tests[index].name);
			return 0;
		}
	fprintf(stderr, "unknown case: %s\n", argv[2]);
	return 2;
}
