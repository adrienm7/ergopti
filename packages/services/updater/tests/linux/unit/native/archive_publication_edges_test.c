// packages/services/updater/tests/linux/unit/native/archive_publication_edges_test.c
/*
 * MODULE: Published Update Archive Edge Tests
 * DESCRIPTION:
 * What the port of the update archive answers at its edges: a program started
 * without a standard input, whose files get the number 0; a process with a single
 * descriptor left; a removal that says it is done and removed nothing; a second
 * caller in the middle of a closing. The first test, beside this one, runs each
 * step on a real folder with every call failing in turn.
 *
 * FEATURES & RATIONALE:
 * 1. The number 0 goes from folder to folder along a path, so the cases that need
 *    it at one of them run at two depths and check that it was really there.
 * 2. Every refusal starts from a clean errno: an older reason does not count.
 */
#define _GNU_SOURCE
#include "c_cases.h"
#include "archive_publication.h"
#include <dirent.h>
#include <fcntl.h>
#include <limits.h>
#include <malloc.h>
#include <math.h>
#include <stdarg.h>
#include <stdbool.h>
#include <sys/random.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

typedef struct ergopti_archive_publication Publication;

static char g_root[PATH_MAX];

#define REFUSED(call, reason) do { errno = 0; CHECK((call) == -1); CHECK(errno == (reason)); } while (0)

/* ============================ */
/* ======= 1/ The doors ======= */
/* ============================ */

typedef enum Call {
	CALL_NONE, CALL_OPENAT, CALL_CLOSE, CALL_FSTAT, CALL_FSTATAT, CALL_MKDIRAT, CALL_UNLINKAT, CALL_GETRANDOM,
	CALL_READDIR, CALL_FDOPENDIR, CALL_CLOSEDIR, CALL_CALLOC, CALL_STRDUP, CALL_COUNT
} Call;

/* The call that fails, and the one in the middle of which somebody else comes. */
static Call g_refused, g_visited;
static int g_refused_at, g_refusal, g_visit_at;
static void (*g_visitor)(void);
static int g_calls[CALL_COUNT];

static void refuse(Call call, int at, int error)
{
	memset(g_calls, 0, sizeof(g_calls));
	g_refused = call;
	g_refused_at = at;
	g_refusal = error;
}

static void visit(Call call, int at, void (*visitor)(void))
{
	memset(g_calls, 0, sizeof(g_calls));
	g_visited = call;
	g_visit_at = at;
	g_visitor = visitor;
}

/* Counts a call; true when it must fail, errno then says why. */
static bool door(Call call)
{
	++g_calls[call];
	if (g_visitor != NULL && g_visited == call && g_visit_at == g_calls[call]) {
		void (*visitor)(void) = g_visitor;
		g_visitor = NULL;
		int before = errno;
		visitor();
		errno = before;
	}
	if (g_refused != call || g_calls[call] != g_refused_at) return false;
	g_refused = CALL_NONE;
	errno = g_refusal;
	return true;
}

int __real_openat(int folder, const char *path, int flags, ...);
int __wrap_openat(int folder, const char *path, int flags, ...)
{
	va_list rest;
	va_start(rest, flags);
	mode_t mode = ((flags & O_CREAT) || (flags & O_TMPFILE) == O_TMPFILE) ? va_arg(rest, mode_t) : 0;
	va_end(rest);
	return door(CALL_OPENAT) ? -1 : __real_openat(folder, path, flags, mode);
}

/* Linux closes a descriptor even when it reports an error. */
int __real_close(int descriptor);
int __wrap_close(int descriptor)
{
	bool refused = door(CALL_CLOSE);
	int error = errno;
	int answer = __real_close(descriptor);
	if (!refused) return answer;
	errno = error;
	return -1;
}

int __real_fstat(int descriptor, struct stat *info);
int __wrap_fstat(int descriptor, struct stat *info)
{
	return door(CALL_FSTAT) ? -1 : __real_fstat(descriptor, info);
}

/* The entry of a folder may have become another one. */
static bool g_other_entry;
int __real_fstatat(int folder, const char *path, struct stat *info, int flags);
int __wrap_fstatat(int folder, const char *path, struct stat *info, int flags)
{
	if (door(CALL_FSTATAT)) return -1;
	int answer = __real_fstatat(folder, path, info, flags);
	if (g_other_entry) ++info->st_ino;
	return answer;
}

int __real_mkdirat(int folder, const char *path, mode_t mode);
int __wrap_mkdirat(int folder, const char *path, mode_t mode)
{
	return door(CALL_MKDIRAT) ? -1 : __real_mkdirat(folder, path, mode);
}

/* A removal may answer that it is done and leave the name. A success promises
 * nothing about errno (POSIX), so the one left here looks like a name that is gone. */
static bool g_removes_nothing;
int __real_unlinkat(int folder, const char *path, int flags);
int __wrap_unlinkat(int folder, const char *path, int flags)
{
	if (door(CALL_UNLINKAT)) return -1;
	if (!g_removes_nothing) return __real_unlinkat(folder, path, flags);
	g_removes_nothing = false;
	errno = ENOENT;
	return 0;
}

/* The random bytes and how many are given; none are chosen when there are none here. */
static const unsigned char *g_bytes;
static ssize_t g_given;
ssize_t __real_getrandom(void *bytes, size_t size, unsigned int flags);
ssize_t __wrap_getrandom(void *bytes, size_t size, unsigned int flags)
{
	if (door(CALL_GETRANDOM)) return -1;
	if (g_bytes == NULL) return __real_getrandom(bytes, size, flags);
	memcpy(bytes, g_bytes, (size_t)g_given);
	return g_given;
}

static const struct timespec *g_time;
int __real_clock_gettime(clockid_t clock, struct timespec *now);
int __wrap_clock_gettime(clockid_t clock, struct timespec *now)
{
	if (g_time == NULL) return __real_clock_gettime(clock, now);
	*now = *g_time;
	return 0;
}

struct dirent *__real_readdir(DIR *stream);
struct dirent *__wrap_readdir(DIR *stream)
{
	return door(CALL_READDIR) ? NULL : __real_readdir(stream);
}

DIR *__real_fdopendir(int descriptor);
DIR *__wrap_fdopendir(int descriptor)
{
	return door(CALL_FDOPENDIR) ? NULL : __real_fdopendir(descriptor);
}

int __real_closedir(DIR *stream);
int __wrap_closedir(DIR *stream)
{
	bool refused = door(CALL_CLOSEDIR);
	int error = errno;
	int answer = __real_closedir(stream);
	if (!refused) return answer;
	errno = error;
	return -1;
}

void *__real_calloc(size_t count, size_t size);
void *__wrap_calloc(size_t count, size_t size)
{
	return door(CALL_CALLOC) ? NULL : __real_calloc(count, size);
}

char *__real_strdup(const char *text);
char *__wrap_strdup(const char *text)
{
	return door(CALL_STRDUP) ? NULL : __real_strdup(text);
}

/* Before its version 2.33, the C library could change errno while it freed a block. */
static bool g_free_spoils;
void __real_free(void *block);
void __wrap_free(void *block)
{
	__real_free(block);
	if (g_free_spoils) errno = EAGAIN;
}

/* The answer of a formatting that fails or does not fit; 1 leaves it to the C library. */
static int g_written = 1;
int __wrap_snprintf(char *text, size_t size, const char *format, ...)
{
	if (g_written != 1) {
		text[0] = '\0';
		return g_written;
	}
	va_list rest;
	va_start(rest, format);
	int written = vsnprintf(text, size, format, rest);
	va_end(rest);
	return written;
}

/* ============================= */
/* ======= 2/ The ground ======= */
/* ============================= */

static const char CONTENT[] = "the new version";
enum { LENGTH = sizeof(CONTENT) - 1 };
static const char NAME[] = "ergopti.tar.zst";

/* A folder of its own for one publication; « folder » is the one the port writes in. */
typedef struct World {
	char ground[PATH_MAX];
	char folder[PATH_MAX + 64];
	Publication *owner;
	int output;
} World;

static double soon(void)
{
	double now = ergopti_archive_publication_clock_ms();
	CHECK(now > 0);
	return now + 60000.0;
}

/* A new private folder, one or two levels below the scratch one. */
static void ground(World *world, int levels)
{
	static int made = 0;
	memset(world, 0, sizeof(*world));
	world->output = -1;
	int length = snprintf(world->ground, PATH_MAX, "%s/ground-%d", g_root, made++);
	CHECK(mkdir(world->ground, 0700) == 0);
	if (levels == 2) {
		CHECK(snprintf(world->ground + length, PATH_MAX - (size_t)length, "/deeper") > 0);
		CHECK(mkdir(world->ground, 0700) == 0);
	}
}

/* The port makes its own folder in the ground. */
static void create(World *world, int levels)
{
	ground(world, levels);
	CHECK(ergopti_archive_publication_create_directory(world->ground, soon(), &world->owner) == 0);
	DIR *scan = opendir(world->ground);
	CHECK(scan != NULL);
	for (struct dirent *entry; (entry = readdir(scan)) != NULL;)
		if (strlen(entry->d_name) > 2) CHECK(snprintf(world->folder, sizeof(world->folder), "%s/%s", world->ground, entry->d_name) > 0);
	CHECK(closedir(scan) == 0 && world->folder[0]);
}

/* The port writes in the ground itself. */
static void capture(World *world, int levels)
{
	ground(world, levels);
	CHECK(ergopti_archive_publication_capture_directory(world->ground, soon(), &world->owner) == 0);
	strcpy(world->folder, world->ground);
}

/* An archive nobody named, as large as the real one. */
static int unnamed(const char *folder)
{
	int file = open(folder, O_TMPFILE | O_RDWR | O_CLOEXEC, 0600);
	CHECK(file >= 0 && write(file, CONTENT, LENGTH) == LENGTH);
	return file;
}

static void allocate(World *world)
{
	CHECK(ergopti_archive_publication_allocate_output(world->owner, soon(), &world->output) == 0);
	CHECK(write(world->output, CONTENT, LENGTH) == LENGTH);
}

static void publish(World *world, const char *name)
{
	CHECK(ergopti_archive_publication_stage(world->owner, world->output, LENGTH, name, soon()) == 0);
	CHECK(ergopti_archive_publication_commit(world->owner) == 0);
}

/* Somebody else's file, in the folder of the port. */
static void put(const World *world, const char *name)
{
	char path[PATH_MAX + 128];
	CHECK(snprintf(path, sizeof(path), "%s/%s", world->folder, name) > 0);
	CHECK(close(open(path, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC, 0600)) == 0);
}

/* It is still there, and goes. */
static void take(const World *world, const char *name)
{
	char path[PATH_MAX + 128];
	CHECK(snprintf(path, sizeof(path), "%s/%s", world->folder, name) > 0);
	CHECK(unlink(path) == 0);
}

/* The port cleans up and leaves nothing: neither a name nor a descriptor. */
static void finish(World *world)
{
	if (world->output >= 0) CHECK(close(world->output) == 0);
	world->output = -1;
	CHECK(ergopti_archive_publication_cleanup(world->owner) == 0);
	CHECK(ergopti_archive_publication_descriptors_closed(world->owner) == 1);
	CHECK(ergopti_archive_publication_dispose_unpublished(world->owner) == 0);
	CHECK(rmdir(world->ground) == 0);
}

/* A port keeping a debt is never freed: it stays here, where no leak is reported. */
static void keep(World *world)
{
	static Publication *kept[16];
	static size_t count = 0;
	CHECK(count < sizeof(kept) / sizeof(kept[0]));
	kept[count++] = world->owner;
	if (world->output >= 0) CHECK(close(world->output) == 0);
}

/* Cleans up, expecting a refusal; returns whether the port says it may be tried again. */
static int disposition_of(World *world, int reason)
{
	int disposition = 7;
	REFUSED(ergopti_archive_publication_cleanup_with_disposition(world->owner, &disposition), reason);
	return disposition;
}

/* A daemon started without a standard input: its next file gets the number 0. */
static int g_input = -1;
static void without_input(void)
{
	g_input = fcntl(0, F_DUPFD_CLOEXEC, 100);
	CHECK(g_input >= 0 && close(0) == 0);
}

static void with_input(void)
{
	CHECK(dup2(g_input, 0) == 0 && close(g_input) == 0);
}

/* Whether the number 0 stands for this file. */
static bool at_zero(const char *path)
{
	struct stat zero, file;
	return fstat(0, &zero) == 0 && stat(path, &file) == 0 && zero.st_dev == file.st_dev && zero.st_ino == file.st_ino;
}

/* ================================================= */
/* ======= 3/ What a refusal says and leaves ======= */
/* ================================================= */

static void the_first_instant_of_the_clock(void)
{
	World world;
	ground(&world, 1);
	REFUSED(ergopti_archive_publication_capture_directory(world.ground, NAN, &world.owner), EINVAL);
	CHECK(ergopti_archive_publication_cleanup(world.owner) == 0);
	CHECK(ergopti_archive_publication_dispose_unpublished(world.owner) == 0);
	/* A machine that has just started is at zero: that is a time like another. */
	g_time = &(struct timespec){0, 0};
	CHECK(ergopti_archive_publication_capture_directory(world.ground, 1, &world.owner) == 0);
	/* An instant before zero is none. */
	g_time = &(struct timespec){0, -1};
	REFUSED(ergopti_archive_publication_clock_ms(), EOVERFLOW);
	g_time = NULL;
	finish(&world);
}

/* The caller frees what it is given: a refusal without an owner must say there is none. */
static void no_owner_is_given(void)
{
	World world;
	ground(&world, 1);
	Publication *const older = (Publication *)&world;
	world.owner = older;
	REFUSED(ergopti_archive_publication_capture_directory("/tmp/", soon(), &world.owner), EINVAL);
	CHECK(world.owner == NULL);
	int folder = open(world.ground, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
	CHECK(folder >= 0);
	world.owner = older;
	refuse(CALL_CALLOC, 1, ENOMEM);
	REFUSED(ergopti_archive_publication_reserve(folder, &world.owner), ENOMEM);
	CHECK(world.owner == NULL);
	/* Without a copy of the path there is nothing to walk: not even the root is taken. */
	for (int captured = 0; captured < 2; ++captured) {
		ROW("captured: %d", captured);
		world.owner = older;
		double deadline = soon();
		refuse(CALL_STRDUP, 1, ENOMEM);
		REFUSED(captured ? ergopti_archive_publication_capture_directory(world.ground, deadline, &world.owner)
			: ergopti_archive_publication_create_directory(world.ground, deadline, &world.owner), ENOMEM);
		CHECK(world.owner == NULL);
	}
	CHECK(close(folder) == 0);
}

static void a_reason_survives_the_memory_freed(void)
{
	World world;
	ground(&world, 1);
	strcat(world.ground, "/absent");
	g_free_spoils = true;
	errno = 0;
	int answer = ergopti_archive_publication_capture_directory(world.ground, soon(), &world.owner);
	int error = errno;
	g_free_spoils = false;
	CHECK(answer == -1 && error == ENOENT);
	CHECK(ergopti_archive_publication_cleanup(world.owner) == 0);
	CHECK(ergopti_archive_publication_dispose_unpublished(world.owner) == 0);
}

/* An owner holds one path and little beside it. */
static void the_memory_of_one_owner(void)
{
	World world;
	capture(&world, 1);
	CHECK(malloc_usable_size(world.owner) >= PATH_MAX && malloc_usable_size(world.owner) < 2 * PATH_MAX);
	finish(&world);
}

static void the_random_bytes(void)
{
	World world;
	ground(&world, 1);
	static const unsigned char bytes[] = {0x01, 0x23, 0x45, 0x67, 0x89, 0xab, 0xcd, 0xef, 0xfe, 0xdc, 0xba, 0x98, 0x76,
		0x54, 0x32, 0x10};
	/* The kernel's own reason when it has none to give yet, and ours when it gave none. */
	for (int none = 0; none < 2; ++none) {
		if (none) g_bytes = bytes;
		else refuse(CALL_GETRANDOM, 1, EAGAIN);
		g_given = 0;
		REFUSED(ergopti_archive_publication_create_directory(world.ground, soon(), &world.owner), none ? EIO : EAGAIN);
		CHECK(ergopti_archive_publication_cleanup(world.owner) == 0);
		CHECK(ergopti_archive_publication_dispose_unpublished(world.owner) == 0);
	}
	/* Every byte counts whole: a lost bit makes two folders likelier to meet. */
	g_given = sizeof(bytes);
	create(&world, 1);
	CHECK(strcmp(world.folder + strlen(world.ground), "/.ergopti-transfer-0123456789abcdeffedcba9876543210") == 0);
	finish(&world);
}

static void a_folder_refused_can_be_dropped(void)
{
	World world;
	ground(&world, 1);
	CHECK(chmod(world.ground, 0750) == 0);
	int folder = open(world.ground, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
	CHECK(folder >= 0);
	REFUSED(ergopti_archive_publication_reserve(folder, &world.owner), EPERM);
	CHECK(close(folder) == 0);
	finish(&world);
}

/* After an output that failed, no other file is published in its place. */
static void a_failed_output_ends_the_publication(void)
{
	World world;
	capture(&world, 1);
	refuse(CALL_OPENAT, 1, ENOSPC);
	REFUSED(ergopti_archive_publication_allocate_output(world.owner, soon(), &world.output), ENOSPC);
	world.output = unnamed(world.ground);
	REFUSED(ergopti_archive_publication_stage(world.owner, world.output, LENGTH, NAME, soon()), EINVAL);
	CHECK(ergopti_archive_publication_named_remaining(world.owner) == 0);
	finish(&world);
}

/* The link goes through a number written as text: without that text there is no link. */
static void a_number_that_cannot_be_written(void)
{
	/* The C library fails, writes nothing, or fills the text without its end. */
	static const int answers[] = {-1, 0, 32};
	for (size_t index = 0; index < sizeof(answers) / sizeof(answers[0]); ++index) {
		World world;
		create(&world, 1);
		allocate(&world);
		double deadline = soon();
		g_written = answers[index];
		errno = 0;
		int answer = ergopti_archive_publication_stage(world.owner, world.output, LENGTH, NAME, deadline);
		int error = errno;
		g_written = 1;
		CHECK(answer == -1 && error == EINVAL);
		CHECK(ergopti_archive_publication_named_remaining(world.owner) == 0);
		finish(&world);
	}
}

static void a_name_of_one_letter(void)
{
	World world;
	capture(&world, 1);
	world.output = unnamed(world.ground);
	publish(&world, "a");
	char path[ERGOPTI_ARCHIVE_PUBLICATION_DISPLAY_BYTES], wanted[PATH_MAX + 8];
	CHECK(ergopti_archive_publication_copy_display_path(world.owner, path, sizeof(path)) == 0);
	CHECK(snprintf(wanted, sizeof(wanted), "%s/a", world.ground) > 0 && strcmp(path, wanted) == 0);
	finish(&world);
}

/* ===================================== */
/* ======= 4/ The lowest numbers ======= */
/* ===================================== */

/* The folder and the archive a caller gives may stand at the number 0. */
static void given_at_the_number_zero(void)
{
	World world;
	ground(&world, 1);
	without_input();
	int folder = open(world.ground, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
	int reserved = ergopti_archive_publication_reserve(folder, &world.owner);
	int closed = close(folder);
	int archive = unnamed(world.ground);
	int staged = ergopti_archive_publication_stage(world.owner, archive, LENGTH, NAME, soon());
	closed |= close(archive);
	with_input();
	CHECK(folder == 0 && reserved == 0 && archive == 0 && staged == 0 && closed == 0);
	finish(&world);
}

/* The whole life without a standard input, the new folder being the one at 0 once. */
static void a_life_without_input(void)
{
	int seen = 0;
	for (int levels = 1; levels <= 2; ++levels) {
		World world;
		without_input();
		create(&world, levels);
		seen += at_zero(world.folder);
		allocate(&world);
		publish(&world, NAME);
		finish(&world);
		with_input();
	}
	CHECK(seen == 1);
}

/* A process with one number left above the standard streams can still take it. */
static void the_last_number_left(void)
{
	/* What the runner left open would hold the number. */
	for (int left = 3; left < 64; ++left) close(left);
	for (int step = 0; step < 4; ++step) {
		ROW("step %d", step);
		CHECK(open("/dev/null", O_RDONLY | O_CLOEXEC) == 3);
		World world;
		int folder = -1, reader = -1, answer = -2;
		if (step == 0) {
			ground(&world, 1);
			folder = open(world.ground, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
			CHECK(folder >= 0);
		} else create(&world, 1);
		if (step >= 2) allocate(&world);
		if (step == 3) publish(&world, NAME);
		double deadline = soon();
		without_input();
		struct rlimit usual, tight;
		CHECK(close(3) == 0 && getrlimit(RLIMIT_NOFILE, &usual) == 0);
		tight = (struct rlimit){4, usual.rlim_max};
		CHECK(setrlimit(RLIMIT_NOFILE, &tight) == 0);
		if (step == 0) answer = ergopti_archive_publication_reserve(folder, &world.owner);
		if (step == 1) answer = ergopti_archive_publication_allocate_output(world.owner, deadline, &world.output);
		if (step == 2) answer = ergopti_archive_publication_stage(world.owner, world.output, LENGTH, NAME, deadline);
		if (step == 3) answer = ergopti_archive_publication_allocate_reader(world.owner, deadline, &reader);
		int error = errno;
		CHECK(setrlimit(RLIMIT_NOFILE, &usual) == 0);
		errno = error;
		CHECK(answer == 0);
		if (folder >= 0) CHECK(close(folder) == 0);
		if (reader >= 0) CHECK(close(reader) == 0);
		finish(&world);
		with_input();
	}
}

/* =================================== */
/* ======= 5/ A second attempt ======= */
/* =================================== */

/* Only a file known to be foreign lets a cleanup be tried again: a count that failed knows nothing. */
static void a_count_that_failed(void)
{
	static const struct { Call call; const char *other; int reason; } rows[] = {
		{CALL_OPENAT, NULL, EIO}, {CALL_READDIR, NULL, EIO},
		/* The foreign file was seen; the closing after it is no better reason, and leaves a doubt. */
		{CALL_CLOSEDIR, "other", ENOTEMPTY}
	};
	for (size_t index = 0; index < sizeof(rows) / sizeof(rows[0]); ++index) {
		ROW("count %zu", index);
		World world;
		create(&world, 1);
		if (rows[index].other) put(&world, rows[index].other);
		refuse(rows[index].call, 1, EIO);
		CHECK(disposition_of(&world, rows[index].reason) == 0);
		if (rows[index].other) keep(&world);
		else finish(&world);
	}
}

/* The descriptor of a count that never began is a debt, at the number 0 too. */
static void a_count_that_never_began(void)
{
	World world;
	create(&world, 1);
	without_input();
	refuse(CALL_FDOPENDIR, 1, EIO);
	CHECK(disposition_of(&world, EIO) == 0);
	CHECK(at_zero(world.folder));
	REFUSED(ergopti_archive_publication_cleanup(world.owner), EBUSY);
	CHECK(at_zero(world.folder));
	keep(&world);
}

/* An output that failed half-way keeps its file: the port no longer knows all it holds. */
static void a_conflict_beside_a_lost_output(void)
{
	for (int zero = 0; zero < 2; ++zero) {
		ROW("number zero: %d", zero);
		World world;
		create(&world, 1);
		if (zero) without_input();
		refuse(CALL_FSTAT, 2, EIO);
		REFUSED(ergopti_archive_publication_allocate_output(world.owner, soon(), &world.output), EIO);
		CHECK(!zero || fcntl(0, F_GETFD) != -1);
		put(&world, "other");
		CHECK(disposition_of(&world, ENOTEMPTY) == 0);
		take(&world, "other");
		finish(&world);
		if (zero) with_input();
	}
}

/* A foreign file in a folder that is surely the port's own: the caller may try again. */
static void a_conflict_at_the_number_zero(void)
{
	int seen = 0;
	for (int row = 0; row < 4; ++row) {
		ROW("row %d", row);
		World world;
		without_input();
		if (row < 2) create(&world, 1 + row % 2);
		else capture(&world, 1 + row % 2);
		seen += at_zero(world.folder);
		put(&world, "other");
		CHECK(disposition_of(&world, ENOTEMPTY) == 1);
		/* The folder is still held, and an owner holding something is never freed. */
		CHECK(ergopti_archive_publication_descriptors_closed(world.owner) == 0);
		REFUSED(ergopti_archive_publication_dispose_unpublished(world.owner), EBUSY);
		take(&world, "other");
		finish(&world);
		with_input();
	}
	CHECK(seen == 2);
}

/* The name of the folder leads elsewhere now, whatever number its parent has. */
static void a_conflict_in_a_folder_replaced(void)
{
	int seen = 0;
	for (int levels = 1; levels <= 2; ++levels) {
		World world;
		without_input();
		create(&world, levels);
		seen += at_zero(world.ground);
		put(&world, "other");
		g_other_entry = true;
		int disposition = disposition_of(&world, ENOTEMPTY);
		g_other_entry = false;
		CHECK(disposition == 0);
		take(&world, "other");
		finish(&world);
		with_input();
	}
	CHECK(seen == 1);
}

/* ============================ */
/* ======= 6/ The debts ======= */
/* ============================ */

/* A folder that may exist without a descriptor: only its parent, perhaps at 0, is held. */
static void a_folder_perhaps_made(void)
{
	int seen = 0;
	for (int levels = 1; levels <= 2; ++levels) {
		World world;
		ground(&world, levels);
		without_input();
		refuse(CALL_MKDIRAT, 1, EIO);
		REFUSED(ergopti_archive_publication_create_directory(world.ground, soon(), &world.owner), EIO);
		seen += at_zero(world.ground);
		REFUSED(ergopti_archive_publication_cleanup(world.owner), ESTALE);
		REFUSED(ergopti_archive_publication_retire(world.owner), EBUSY);
		CHECK(ergopti_archive_publication_descriptors_closed(world.owner) == 0);
		REFUSED(ergopti_archive_publication_dispose_unpublished(world.owner), EBUSY);
		keep(&world);
		/* The input takes the parent's number back: nothing uses this port again. */
		with_input();
	}
	CHECK(seen == 1);
}

/* A removal is only believed once the name is gone. */
static void a_removal_that_removed_nothing(void)
{
	World world;
	create(&world, 1);
	allocate(&world);
	publish(&world, NAME);
	g_removes_nothing = true;
	REFUSED(ergopti_archive_publication_cleanup(world.owner), ESTALE);
	CHECK(ergopti_archive_publication_named_remaining(world.owner) == 2);
	finish(&world);
	/* The folder itself: from then on no conflict in it is a sure one. */
	create(&world, 1);
	g_removes_nothing = true;
	REFUSED(ergopti_archive_publication_cleanup(world.owner), ESTALE);
	put(&world, "other");
	CHECK(disposition_of(&world, ENOTEMPTY) == 0);
	take(&world, "other");
	finish(&world);
}

static World *g_world;
static void the_name_comes_back(void)
{
	put(g_world, NAME);
}

/* A file that takes the name of the removed archive is somebody else's. */
static void a_name_taken_again(void)
{
	World world;
	capture(&world, 1);
	world.output = unnamed(world.ground);
	publish(&world, NAME);
	g_world = &world;
	/* The second count of the folder comes after the archive went. */
	visit(CALL_OPENAT, 2, the_name_comes_back);
	REFUSED(ergopti_archive_publication_cleanup(world.owner), ENOTEMPTY);
	CHECK(g_visitor == NULL && ergopti_archive_publication_named_remaining(world.owner) == 0);
	take(&world, NAME);
	finish(&world);
}

/* The folder, the port's own hold on the output, then the parent: each failed closing is told. */
static void a_failing_closing_beside_an_output(void)
{
	for (int at = 1; at <= 3; ++at) {
		ROW("closing %d", at);
		World world;
		create(&world, 1);
		allocate(&world);
		refuse(CALL_CLOSE, at, EIO);
		REFUSED(ergopti_archive_publication_cleanup(world.owner), EIO);
		CHECK(g_calls[CALL_CLOSE] == 3);
		CHECK(ergopti_archive_publication_descriptors_closed(world.owner) == 0);
		REFUSED(ergopti_archive_publication_dispose_unpublished(world.owner), EBUSY);
		keep(&world);
	}
}

/* Freed now, the owner would be written to by the closing under way. */
static void still_closing(void)
{
	CHECK(fcntl(0, F_GETFD) != -1);
	CHECK(ergopti_archive_publication_descriptors_closed(g_world->owner) == 0);
	REFUSED(ergopti_archive_publication_dispose_unpublished(g_world->owner), EBUSY);
}

/* The folder goes first; the last descriptor left, at the number 0, still counts. */
static void a_visit_during_the_last_closing(void)
{
	for (int count = 0; count < 2; ++count) {
		ROW("what is left is the count: %d", count);
		World world;
		capture(&world, 1);
		without_input();
		if (count) {
			refuse(CALL_FDOPENDIR, 1, EIO);
			REFUSED(ergopti_archive_publication_cleanup(world.owner), EIO);
		} else {
			refuse(CALL_FSTAT, 2, EIO);
			REFUSED(ergopti_archive_publication_allocate_output(world.owner, soon(), &world.output), EIO);
		}
		g_world = &world;
		visit(CALL_CLOSE, 1, still_closing);
		CHECK(ergopti_archive_publication_retire(world.owner) == 0);
		CHECK(g_visitor == NULL && fcntl(0, F_GETFD) == -1);
		with_input();
		finish(&world);
	}
}

int main(int argc, char **argv)
{
	static const CCase tests[] = {
		{"the first instant of the clock", the_first_instant_of_the_clock},
		{"no owner is given", no_owner_is_given},
		{"a reason survives the memory freed", a_reason_survives_the_memory_freed},
		{"the memory of one owner", the_memory_of_one_owner},
		{"the random bytes", the_random_bytes},
		{"a folder refused can be dropped", a_folder_refused_can_be_dropped},
		{"a failed output ends the publication", a_failed_output_ends_the_publication},
		{"a number that cannot be written", a_number_that_cannot_be_written},
		{"a name of one letter", a_name_of_one_letter},
		{"given at the number zero", given_at_the_number_zero},
		{"a life without input", a_life_without_input},
		{"the last number left", the_last_number_left},
		{"a count that failed", a_count_that_failed},
		{"a count that never began", a_count_that_never_began},
		{"a conflict beside a lost output", a_conflict_beside_a_lost_output},
		{"a conflict at the number zero", a_conflict_at_the_number_zero},
		{"a conflict in a folder replaced", a_conflict_in_a_folder_replaced},
		{"a folder perhaps made", a_folder_perhaps_made},
		{"a removal that removed nothing", a_removal_that_removed_nothing},
		{"a name taken again", a_name_taken_again},
		{"a failing closing beside an output", a_failing_closing_beside_an_output},
		{"a visit during the last closing", a_visit_during_the_last_closing}
	};
	if (argc != 3 || realpath(argv[1], g_root) == NULL) return 2;
	for (size_t index = 0; index < sizeof(tests) / sizeof(tests[0]); ++index)
		if (strcmp(tests[index].name, argv[2]) == 0) {
			tests[index].run();
			printf("PASS %s\n", tests[index].name);
			return 0;
		}
	fprintf(stderr, "unknown case: %s\n", argv[2]);
	return 2;
}
