// apps/ergoptia/src/macos/launcher/Tests/CPOSIXCompatibilityTests/listener_event_test.c
/*
 * MODULE: Listener Event Channel Tests
 * DESCRIPTION:
 * The program the launcher starts tells it, through a private socket, that its
 * own port is open. The launcher makes the socket in a new folder, accepts one
 * producer, proves it is the program it started, reads one exact line, and takes
 * folder and socket away. Each step runs on a real socket in a real folder; then
 * every call of the step fails, is late or describes something else, one at a
 * time, and the step must refuse, say why, and keep what it cannot prove its own.
 *
 * FEATURES & RATIONALE:
 * 1. The linker puts a door before each system call (--wrap): it opens a fault
 *    when a test armed it, and stands for /private/tmp, which Linux has not, with
 *    a folder of the scratch one said to be root's.
 * 2. Who the producer is comes from the test: Linux has neither getpeereid() nor
 *    LOCAL_PEERPID, and the check of the running image has its own program.
 * 3. The addresses are laid out as macOS wants them; the door reads one, then
 *    gives Linux its own. What macOS does with them stays a hardware check.
 */
#include "OwnedListenerEventCompatibility.h"
#include "c_cases.h"
#include <dirent.h>
#include <fcntl.h>
#include <limits.h>
#include <stdarg.h>
#include <stddef.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>

typedef ergopti_owned_listener_event Event;

#define PLACE "/private/tmp"
#define TEMPLATE PLACE "/ergopti-listener-XXXXXX"
#define NONCE "09af09af09af09af09af09af09af0af9"
#define LINE "V1 LISTENER_BOUND " NONCE "\n"

/* The folder standing for /private/tmp. */
static char g_place[PATH_MAX];
static struct stat g_place_facts;

/* ============================ */
/* ======= 1/ The doors ======= */
/* ============================ */

typedef enum Call {
	CALL_NONE, CALL_GETSID, CALL_CALLOC, CALL_OPEN, CALL_FSTAT, CALL_LSTAT, CALL_FSTATAT, CALL_MKDTEMP,
	CALL_SOCKET, CALL_FCNTL, CALL_BIND, CALL_LISTEN, CALL_CLOCK, CALL_ACCEPT, CALL_PEER_USER,
	CALL_PEER_PROCESS, CALL_IMAGE, CALL_READ, CALL_CLOSE, CALL_UNLINKAT, CALL_RMDIR, CALL_COUNT
} Call;
static const char *const CALL_NAMES[CALL_COUNT] = {
	"none", "getsid", "calloc", "open", "fstat", "lstat", "fstatat", "mkdtemp", "socket", "fcntl", "bind",
	"listen", "clock", "accept", "peer user", "peer process", "image", "read", "close", "unlinkat", "rmdir"
};

/* LOWEST: the only free descriptor is number 0. NOTHING: a success that wrote no answer. */
typedef enum Effect { FAILS, LIES, LOWEST, NOTHING } Effect;

typedef struct Fault {
	Call call;
	int at;
	Effect effect;
	int error;
	char fact;
} Fault;

enum { FAULTS = 2 };
static Fault g_faults[FAULTS];
static bool g_armed;
static int g_calls[CALL_COUNT];
static bool g_closed_twice;

/* Counts a call; gives the fault armed for this one, if any. */
static const Fault *door(Call call)
{
	if (!g_armed) return NULL;
	++g_calls[call];
	for (size_t index = 0; index < FAULTS; ++index)
		if (g_faults[index].call == call && g_faults[index].at == g_calls[call]) return &g_faults[index];
	return NULL;
}

static bool failing(const Fault *fault)
{
	if (fault == NULL || fault->effect != FAILS) return false;
	errno = fault->error;
	return true;
}

static void arm(void)
{
	g_armed = true;
	memset(g_calls, 0, sizeof(g_calls));
	ROW("%s number %d, effect %d, fact %c, error %d", CALL_NAMES[g_faults[0].call], g_faults[0].at,
		(int)g_faults[0].effect, g_faults[0].fact ? g_faults[0].fact : '-', g_faults[0].error);
	/* The error of an earlier call says nothing about this step. */
	errno = ENOTTY;
}

static void forget_faults(void)
{
	memset(g_faults, 0, sizeof(g_faults));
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
	if (failing(fault)) return -1; \
	bool lowest = fault != NULL && fault->effect == LOWEST; \
	if (lowest) only_the_lowest(); \
	int answer = (real); \
	if (lowest) every_descriptor(); \
	return answer; } while (0)

/* The real path of one below /private/tmp: the module names no other. */
static const char *mapped(const char *path)
{
	static char real[PATH_MAX + 64];
	CHECK(strncmp(path, PLACE, sizeof(PLACE) - 1) == 0);
	snprintf(real, sizeof(real), "%s%s", g_place, path + sizeof(PLACE) - 1);
	return real;
}

pid_t __real_getsid(pid_t process);
pid_t __wrap_getsid(pid_t process)
{
	/* Only the caller's own session is this one: it may be process 1 of its host. */
	if (process != 0) return -1;
	return __real_getsid(process) + (door(CALL_GETSID) != NULL ? 1 : 0);
}

void *__real_calloc(size_t count, size_t size);
void *__wrap_calloc(size_t count, size_t size)
{
	return failing(door(CALL_CALLOC)) ? NULL : __real_calloc(count, size);
}

int __real_open(const char *path, int flags, ...);
int __wrap_open(const char *path, int flags, ...)
{
	if (!g_armed) {
		va_list rest;
		va_start(rest, flags);
		mode_t mode = (flags & O_CREAT) != 0 ? va_arg(rest, mode_t) : 0;
		va_end(rest);
		return __real_open(path, flags, mode);
	}
	/* Both are folders, met through no link, that no later program gets. */
	CHECK((flags & O_CLOEXEC) != 0 && (flags & O_NOFOLLOW) != 0 && (flags & O_DIRECTORY) != 0);
	CHECK((flags & O_ACCMODE) == O_RDONLY);
	const char *real = mapped(path);
	THROUGH(CALL_OPEN, __real_open(real, flags));
}

/* The folder standing for /private/tmp is said to be root's, as the real one is. */
static void place(struct stat *info)
{
	if (info->st_ino == g_place_facts.st_ino && info->st_dev == g_place_facts.st_dev) info->st_uid = 0;
}

/* Falsifies one fact of a file. */
static void falsify(struct stat *info, char fact)
{
	switch (fact) {
	case 'i': ++info->st_ino; break;
	case 'd': ++info->st_dev; break;
	case 'u': ++info->st_uid; break;
	case 't': info->st_mode = (info->st_mode & ~(mode_t)S_IFMT) | S_IFIFO; break;
	case 'p': info->st_mode |= 0010; break;
	case 's': info->st_mode |= S_ISGID; break;
	case 'k': info->st_mode &= ~(mode_t)S_ISVTX; break;
	default: abort();
	}
}

/* A door whose real call describes a file. A failing one has written all the
 * same: what a failed call leaves behind is not to be believed. */
#define LOOK(name, real) do { \
	const Fault *fault = door(name); \
	int answer = (real); \
	if (answer == 0) place(info); \
	if (failing(fault)) return -1; \
	if (fault != NULL) falsify(info, fault->fact); \
	return answer; } while (0)

int __real_fstat(int descriptor, struct stat *info);
int __wrap_fstat(int descriptor, struct stat *info)
{
	LOOK(CALL_FSTAT, __real_fstat(descriptor, info));
}

int __real_lstat(const char *path, struct stat *info);
int __wrap_lstat(const char *path, struct stat *info)
{
	LOOK(CALL_LSTAT, __real_lstat(g_armed ? mapped(path) : path, info));
}

int __real_fstatat(int folder, const char *path, struct stat *info, int flags);
int __wrap_fstatat(int folder, const char *path, struct stat *info, int flags)
{
	LOOK(CALL_FSTATAT, __real_fstatat(folder, path, info, flags));
}

char *__real_mkdtemp(char *path);
char *__wrap_mkdtemp(char *path)
{
	CHECK(strcmp(path, TEMPLATE) == 0);
	if (failing(door(CALL_MKDTEMP))) return NULL;
	char real[PATH_MAX];
	CHECK(snprintf(real, sizeof(real), "%s", mapped(path)) < (int)sizeof(real));
	if (__real_mkdtemp(real) == NULL) return NULL;
	memcpy(path + strlen(path) - 6, real + strlen(real) - 6, 6);
	return path;
}

int __real_socket(int family, int type, int protocol);
int __wrap_socket(int family, int type, int protocol)
{
	CHECK(family == AF_UNIX && type == SOCK_STREAM && protocol == 0);
	THROUGH(CALL_SOCKET, __real_socket(family, type, protocol));
}

int __real_fcntl(int descriptor, int command, ...);
int __wrap_fcntl(int descriptor, int command, ...)
{
	int value = 0;
	if (command != F_GETFL && command != F_GETFD) {
		va_list rest;
		va_start(rest, command);
		value = va_arg(rest, int);
		va_end(rest);
	}
	const Fault *fault = door(CALL_FCNTL);
	if (failing(fault)) return -1;
	int answer = __real_fcntl(descriptor, command, value);
	/* A socket with no flag at all: no error either. */
	return fault != NULL ? 0 : answer;
}

/* What Linux calls an address of this family. */
struct linux_address {
	unsigned short family;
	char path[108];
};

/* Reaches the socket named in a folder by a path that always fits. */
static struct linux_address short_address(const char *folder, const char *name, int *held)
{
	struct linux_address address = {AF_UNIX, ""};
	*held = __real_open(folder, O_PATH | O_DIRECTORY | O_CLOEXEC);
	CHECK(*held >= 0);
	CHECK(snprintf(address.path, sizeof(address.path), "/proc/self/fd/%d/%s", *held, name) <
		(int)sizeof(address.path));
	return address;
}

int __real_bind(int descriptor, const struct sockaddr *address, socklen_t size);
int __wrap_bind(int descriptor, const struct sockaddr *address, socklen_t size)
{
	const struct sockaddr_un *given = (const struct sockaddr_un *)address;
	CHECK(given->sun_family == AF_UNIX);
	/* The length counts the end of the name, and is told twice alike. */
	CHECK(given->sun_len == size);
	CHECK(size == offsetof(struct sockaddr_un, sun_path) + strlen(given->sun_path) + 1);
	if (failing(door(CALL_BIND))) return -1;
	char folder[PATH_MAX];
	CHECK(snprintf(folder, sizeof(folder), "%s", mapped(given->sun_path)) < (int)sizeof(folder));
	char *name = strrchr(folder, '/');
	*name++ = '\0';
	int held;
	struct linux_address real = short_address(folder, name, &held);
	int answer = __real_bind(descriptor, (const struct sockaddr *)&real, sizeof(real));
	int error = errno;
	CHECK(__real_close(held) == 0);
	errno = error;
	return answer;
}

int __real_listen(int descriptor, int waiting);
int __wrap_listen(int descriptor, int waiting)
{
	/* One producer only is ever expected. */
	CHECK(waiting == 1);
	THROUGH(CALL_LISTEN, __real_listen(descriptor, waiting));
}

/* The time each reading of the clock gives; it stands still unless a test says so. */
static const struct timespec NOON = {5000, 700000000};
static struct timespec g_times[4];
static bool g_scripted;
int __real_clock_gettime(clockid_t clock, struct timespec *now);
int __wrap_clock_gettime(clockid_t clock, struct timespec *now)
{
	if (!g_armed) return __real_clock_gettime(clock, now);
	CHECK(clock == CLOCK_MONOTONIC);
	if (failing(door(CALL_CLOCK))) return -1;
	CHECK(g_calls[CALL_CLOCK] <= 4);
	*now = g_scripted ? g_times[g_calls[CALL_CLOCK] - 1] : NOON;
	return 0;
}

static int g_accepted;
int __real_accept(int descriptor, struct sockaddr *address, socklen_t *size);
int __wrap_accept(int descriptor, struct sockaddr *address, socklen_t *size)
{
	const Fault *fault = door(CALL_ACCEPT);
	if (failing(fault)) return -1;
	bool lowest = fault != NULL && fault->effect == LOWEST;
	if (lowest) only_the_lowest();
	int answer = __real_accept(descriptor, address, size);
	if (lowest) every_descriptor();
	if (answer >= 0) g_accepted = answer;
	return answer;
}

/* Who the producer is said to be. */
static const pid_t PRODUCER = 4321;
int getpeereid(int descriptor, uid_t *user, gid_t *group)
{
	const Fault *fault = door(CALL_PEER_USER);
	if (failing(fault)) return -1;
	CHECK(descriptor == g_accepted);
	*user = geteuid() + (fault != NULL && fault->fact == 'u' ? 1 : 0);
	*group = getegid() + (fault != NULL && fault->fact == 'g' ? 1 : 0);
	return 0;
}

int __wrap_getsockopt(int descriptor, int level, int option, void *value, socklen_t *size)
{
	const Fault *fault = door(CALL_PEER_PROCESS);
	CHECK(level == SOL_LOCAL && option == LOCAL_PEERPID && *size == sizeof(pid_t));
	if (failing(fault)) return -1;
	CHECK(descriptor == g_accepted);
	if (fault != NULL && fault->effect == NOTHING) return 0;
	*(pid_t *)value = PRODUCER + (fault != NULL && fault->fact == 'p' ? 1 : 0);
	if (fault != NULL && fault->fact == 's') *size = sizeof(pid_t) - 1;
	return 0;
}

/* What a caller hands over, which the check of the image must get untouched. */
static char g_owner[1];
#define OWNER ((ergopti_owned_program *)g_owner)
#define EXECUTABLE "/a/program"
enum { IMAGE_DESCRIPTOR = 41, DEVICE = 42, INODE = 43 };
static uint32_t g_budget;

int ergopti_owned_active_image_validate(ergopti_owned_program *owner, const char *executable,
	int alias, uint64_t device, uint64_t inode, uint32_t remaining, ergopti_listener_identity *identity)
{
	const Fault *fault = door(CALL_IMAGE);
	CHECK(owner == OWNER && strcmp(executable, EXECUTABLE) == 0);
	CHECK(alias == IMAGE_DESCRIPTOR && device == DEVICE && inode == INODE);
	g_budget = remaining;
	/* This one tells its error itself, and errno nothing. */
	if (failing(fault)) {
		errno = ENOTTY;
		return fault->error;
	}
	*identity = (ergopti_listener_identity){.pid = PRODUCER, .uid = geteuid(), .start_seconds = 1,
		.start_microseconds = 2, .device = device, .inode = inode};
	if (fault != NULL && fault->fact == 'p') ++identity->pid;
	if (fault != NULL && fault->fact == 'u') ++identity->uid;
	return 0;
}

ssize_t __real_read(int descriptor, void *bytes, size_t size);
ssize_t __wrap_read(int descriptor, void *bytes, size_t size)
{
	if (!g_armed) return __real_read(descriptor, bytes, size);
	if (failing(door(CALL_READ))) return -1;
	CHECK(descriptor == g_accepted);
	return __real_read(descriptor, bytes, size);
}

/* A descriptor is closed even when an error is reported: closing again would hit another file. */
int __wrap_close(int descriptor)
{
	const Fault *fault = door(CALL_CLOSE);
	int answer = __real_close(descriptor);
	if (answer != 0 && g_armed) g_closed_twice = true;
	return failing(fault) ? -1 : answer;
}

int __real_unlinkat(int folder, const char *path, int flags);
int __wrap_unlinkat(int folder, const char *path, int flags)
{
	THROUGH(CALL_UNLINKAT, __real_unlinkat(folder, path, flags));
}

int __real_rmdir(const char *path);
int __wrap_rmdir(const char *path)
{
	THROUGH(CALL_RMDIR, __real_rmdir(g_armed ? mapped(path) : path));
}

/* ============================= */
/* ======= 2/ The ground ======= */
/* ============================= */

static int open_descriptors(void)
{
	DIR *scan = opendir("/proc/self/fd");
	CHECK(scan != NULL);
	int count = 0;
	while (readdir(scan) != NULL) ++count;
	CHECK(closedir(scan) == 0);
	return count;
}

/* Which names stand in the place: 1 the folder, 2 the socket in it. The folder's path is kept. */
static char g_folder[PATH_MAX + 64];
static int names_left(void)
{
	DIR *scan = opendir(g_place);
	CHECK(scan != NULL);
	int folders = 0;
	for (struct dirent *entry; (entry = readdir(scan)) != NULL;) {
		if (entry->d_name[0] == '.') continue;
		CHECK(++folders == 1 && strncmp(entry->d_name, "ergopti-listener-", 17) == 0);
		snprintf(g_folder, sizeof(g_folder), "%s/%s", g_place, entry->d_name);
	}
	CHECK(closedir(scan) == 0);
	if (folders == 0) return 0;
	char notice[sizeof(g_folder) + 8];
	snprintf(notice, sizeof(notice), "%s/notice", g_folder);
	struct stat info;
	return lstat(notice, &info) == 0 ? 3 : 1;
}

/* Takes away what a channel in debt leaves on the ground, for the next world. */
static void sweep(void)
{
	int names = names_left();
	char notice[sizeof(g_folder) + 8];
	snprintf(notice, sizeof(notice), "%s/notice", g_folder);
	if (names == 3) CHECK(unlink(notice) == 0);
	if (names != 0) CHECK(rmdir(g_folder) == 0);
}

typedef struct World {
	Event *event;
	int client;
	int before;
} World;

/* A channel that keeps a debt is never freed: it stays here, where no leak is reported. */
static Event *g_kept[256];
static void keep(Event *event)
{
	static size_t count = 0;
	CHECK(count < sizeof(g_kept) / sizeof(g_kept[0]));
	g_kept[count++] = event;
}

/* The producer: connects to the channel and says something. */
static int produce(const char *text, size_t size)
{
	CHECK(names_left() == 3);
	int held;
	struct linux_address address = short_address(g_folder, "notice", &held);
	int client = __real_socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
	CHECK(client >= 0 && connect(client, (struct sockaddr *)&address, sizeof(address)) == 0);
	CHECK(__real_close(held) == 0);
	CHECK(write(client, text, size) == (ssize_t)size);
	return client;
}

/* ============================ */
/* ======= 3/ The steps ======= */
/* ============================ */

/* GREET: the producer connects and speaks. ENDS: it said everything. */
typedef enum Step { CREATE, GREET, ENDS, DESTROY } Step;
enum { BUDGET = 5000 };

static int receive_within(World *world, uint32_t budget)
{
	arm();
	int answer = ergopti_owned_listener_event_receive(world->event, OWNER, EXECUTABLE, IMAGE_DESCRIPTOR,
		DEVICE, INODE, budget, NONCE);
	g_armed = false;
	return answer;
}

static int receive(World *world)
{
	return receive_within(world, BUDGET);
}

static int create(World *world)
{
	arm();
	int answer = ergopti_owned_listener_event_create(&world->event);
	g_armed = false;
	return answer;
}

static bool destroy(World *world)
{
	arm();
	bool answer = ergopti_owned_listener_event_destroy(&world->event);
	g_armed = false;
	return answer;
}

static const char *path_of(const World *world)
{
	arm();
	const char *path = ergopti_owned_listener_event_path(world->event);
	g_armed = false;
	return path;
}

static int descriptor_of(const World *world)
{
	return ergopti_owned_listener_event_descriptor(world->event);
}

/* Runs one step under the armed faults: 0 when it did what it is for, or its error. */
static int step(World *world, Step which)
{
	switch (which) {
	case CREATE: return create(world);
	case GREET: return -receive(world);
	case ENDS: {
		int answer = receive(world);
		CHECK(answer == 1 || answer < 0);
		return answer == 1 ? 0 : -answer;
	}
	case DESTROY: return destroy(world) ? 0 : -1;
	}
	abort();
}

/* Brings a new world to just before a step. */
static void reach(World *world, Step wanted)
{
	*world = (World){NULL, -1, 0};
	forget_faults();
	world->before = open_descriptors();
	if (wanted == CREATE) return;
	CHECK(create(world) == 0);
	world->client = produce(LINE, sizeof(LINE) - 1);
	if (wanted == GREET) return;
	CHECK(receive(world) == 0);
	if (wanted == DESTROY) return;
	CHECK(shutdown(world->client, SHUT_WR) == 0);
}

static void drop_client(World *world)
{
	if (world->client >= 0) CHECK(__real_close(world->client) == 0);
	world->client = -1;
}

/* Ends a world whose channel owns nothing doubtful: nothing may be left of it. */
static void finish(World *world)
{
	forget_faults();
	drop_client(world);
	CHECK(destroy(world));
	CHECK(world->event == NULL && names_left() == 0);
	CHECK(open_descriptors() == world->before && !g_closed_twice);
}

/* Ends a world whose channel keeps a debt: it never says it is done, and touches nothing more. */
static void abandon(World *world, int names)
{
	forget_faults();
	drop_client(world);
	keep(world->event);
	for (int attempt = 0; attempt < 2; ++attempt) {
		CHECK(!destroy(world) && world->event != NULL);
		CHECK(g_calls[CALL_UNLINKAT] == 0 && g_calls[CALL_RMDIR] == 0);
		CHECK(path_of(world) == NULL && descriptor_of(world) == -1);
	}
	CHECK(names_left() == names && !g_closed_twice);
	sweep();
}

/* ================================================= */
/* ======= 4/ Every system call of every step ======= */
/* ================================================= */

/* What a failing call of a step answers, and what it leaves. */
typedef enum Answer {
	/* Its own error. */
	ITSELF,
	/* The name is no longer proved ours, whatever the reason. */
	UNPROVED
} Answer;
typedef struct Expected {
	Step step;
	Call call;
	int count;
	Answer answer;
	/* The calls whose failure stays a debt: bit 0 is the first one. */
	unsigned debts;
	/* What a debt leaves on the ground: 1 the folder, 3 the socket too. */
	int names;
} Expected;
static const Expected CALLS[] = {
	{CREATE, CALL_OPEN, 2, ITSELF, 1u << 1, 1},
	/* A folder that was not made, or a socket that was not bound, is no debt: the launcher waits
	 * for a debt without an end. */
	{CREATE, CALL_MKDTEMP, 1, ITSELF, 0, 0},
	{CREATE, CALL_SOCKET, 1, ITSELF, 0, 0}, {CREATE, CALL_FCNTL, 3, ITSELF, 0, 0},
	{CREATE, CALL_BIND, 1, ITSELF, 0, 0}, {CREATE, CALL_LISTEN, 1, ITSELF, 0, 0},
	{GREET, CALL_CLOCK, 2, ITSELF, 0, 0}, {GREET, CALL_ACCEPT, 1, ITSELF, 0, 0},
	{GREET, CALL_FCNTL, 3, ITSELF, 0, 0}, {GREET, CALL_FSTAT, 4, UNPROVED, 0, 0},
	{GREET, CALL_LSTAT, 4, UNPROVED, 0, 0}, {GREET, CALL_FSTATAT, 2, UNPROVED, 0, 0},
	{GREET, CALL_PEER_USER, 1, ITSELF, 0, 0}, {GREET, CALL_PEER_PROCESS, 2, ITSELF, 0, 0},
	{GREET, CALL_IMAGE, 1, ITSELF, 0, 0}, {GREET, CALL_READ, 1, ITSELF, 0, 0},
	{ENDS, CALL_CLOCK, 4, ITSELF, 0, 0}, {ENDS, CALL_FSTAT, 6, UNPROVED, 0, 0},
	{ENDS, CALL_LSTAT, 6, UNPROVED, 0, 0}, {ENDS, CALL_FSTATAT, 3, UNPROVED, 0, 0},
	{ENDS, CALL_PEER_USER, 2, ITSELF, 0, 0}, {ENDS, CALL_PEER_PROCESS, 4, ITSELF, 0, 0},
	{ENDS, CALL_IMAGE, 2, ITSELF, 0, 0}, {ENDS, CALL_READ, 1, ITSELF, 0, 0},
};

static void a_failing_call(const Expected *row, int at, int error, int said)
{
	World world;
	reach(&world, row->step);
	g_faults[0] = (Fault){row->call, at, FAILS, error, 0};
	CHECK(step(&world, row->step) == said);
	CHECK(world.event != NULL);
	if ((row->debts & 1u << (at - 1)) != 0) abandon(&world, row->names);
	else finish(&world);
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
		finish(&whole);
		for (int at = 1; at <= row->count; ++at) {
			if (row->answer == UNPROVED) {
				a_failing_call(row, at, EIO, ESTALE);
				continue;
			}
			a_failing_call(row, at, ENOSPC, ENOSPC);
			/* The first of the error numbers is one like the others. */
			a_failing_call(row, at, EPERM, EPERM);
			/* A failure that gives no reason is one all the same; the image tells its own. */
			if (row->call != CALL_IMAGE) a_failing_call(row, at, 0, EIO);
		}
	}
	/* The looks of the creation: before a folder or a socket is known, then after. */
	static const Expected LOOKED[] = {
		{CREATE, CALL_FSTAT, 6, ITSELF, 1u << 1, 1}, {CREATE, CALL_FSTATAT, 2, ITSELF, 1, 3},
		{CREATE, CALL_LSTAT, 4, UNPROVED, 0, 0}
	};
	for (int at = 1; at <= 6; ++at) a_failing_call(&LOOKED[0], at, ENOSPC, at <= 2 ? ENOSPC : ESTALE);
	for (int at = 1; at <= 2; ++at) a_failing_call(&LOOKED[1], at, ENOSPC, at == 1 ? ENOSPC : ESTALE);
	for (int at = 1; at <= 4; ++at) a_failing_call(&LOOKED[2], at, ENOSPC, ESTALE);
}

/* A channel that could not even be remembered leaves nothing. */
static void no_memory(void)
{
	World world;
	reach(&world, CREATE);
	g_faults[0] = (Fault){CALL_CALLOC, 1, FAILS, EIO, 0};
	CHECK(create(&world) == ENOMEM);
	CHECK(world.event == NULL && g_calls[CALL_OPEN] == 0 && names_left() == 0);
	CHECK(open_descriptors() == world.before);
}

/* The producer is not ready yet: that is no refusal, and the next call goes on. */
static void a_producer_not_ready(void)
{
	static const int WAITING[] = {EINTR, EAGAIN, EWOULDBLOCK};
	for (size_t index = 0; index < sizeof(WAITING) / sizeof(WAITING[0]); ++index) {
		World world;
		reach(&world, GREET);
		g_faults[0] = (Fault){CALL_ACCEPT, 1, FAILS, WAITING[index], 0};
		CHECK(receive(&world) == 0);
		CHECK(g_calls[CALL_READ] == 0);
		g_faults[0] = (Fault){CALL_READ, 1, FAILS, WAITING[index], 0};
		CHECK(receive(&world) == 0);
		CHECK(g_calls[CALL_ACCEPT] == 1);
		forget_faults();
		CHECK(receive(&world) == 0 && g_calls[CALL_ACCEPT] == 0 && g_calls[CALL_READ] == 1);
		CHECK(shutdown(world.client, SHUT_WR) == 0 && receive(&world) == 1);
		finish(&world);
	}
	/* Nobody came: the real socket does not wait. */
	World world;
	reach(&world, CREATE);
	CHECK(create(&world) == 0);
	CHECK(receive(&world) == 0 && receive(&world) == 0);
	world.client = produce(LINE, 7);
	CHECK(receive(&world) == 0);
	/* Nothing more was said: the real connection does not wait either. */
	CHECK(receive(&world) == 0 && g_calls[CALL_READ] == 1);
	CHECK(write(world.client, LINE + 7, sizeof(LINE) - 8) == (ssize_t)sizeof(LINE) - 8);
	CHECK(receive(&world) == 0);
	CHECK(shutdown(world.client, SHUT_WR) == 0 && receive(&world) == 1);
	finish(&world);
}

/* Which false facts of which look refuse a step: the letters are those of falsify(). */
typedef struct Look {
	Call call;
	int at;
	const char *refused;
} Look;
/* One proof of the folder and of the socket in it; the next one starts after these. */
static const Look PROOF[] = {
	{CALL_FSTAT, 1, "tid"}, {CALL_LSTAT, 1, "id"}, {CALL_FSTAT, 2, "tupsid"}, {CALL_LSTAT, 2, "tid"},
	{CALL_FSTATAT, 1, "tuid"}
};

/* One false fact, or the same one told by two looks. */
static void a_false_fact(Step which, Fault first, Fault second, int error, int debt)
{
	World world;
	reach(&world, which);
	g_faults[0] = first;
	g_faults[1] = second;
	CHECK(step(&world, which) == error);
	/* Nobody is let in through a socket no longer proved ours. */
	if (which == GREET) CHECK(g_calls[CALL_ACCEPT] == (first.at > (first.call == CALL_FSTATAT ? 1 : 2) ? 1 : 0));
	if (which == CREATE) CHECK(g_calls[CALL_LISTEN] == 0);
	if (which == DESTROY) CHECK(world.event != NULL);
	if (debt != 0) abandon(&world, debt);
	else finish(&world);
}

static void a_false_proof(Step which, int folders, int sockets)
{
	for (size_t index = 0; index < sizeof(PROOF) / sizeof(PROOF[0]); ++index)
		for (const char *fact = PROOF[index].refused; *fact; ++fact) {
			const Look *look = &PROOF[index];
			int at = look->at + (look->call == CALL_FSTATAT ? sockets : 2 * folders);
			a_false_fact(which, (Fault){look->call, at, LIES, 0, *fact}, (Fault){0},
				which == DESTROY ? -1 : ESTALE, 0);
		}
	/* The descriptor and its name agree with each other, but no longer with what was made. */
	for (int file = 1; file <= 2; ++file)
		for (const char *fact = "id"; *fact; ++fact)
			a_false_fact(which, (Fault){CALL_FSTAT, 2 * folders + file, LIES, 0, *fact},
				(Fault){CALL_LSTAT, 2 * folders + file, LIES, 0, *fact}, which == DESTROY ? -1 : ESTALE, 0);
}

static void every_false_fact(void)
{
	/* The place must be root's folder, where nobody renames what others made. */
	for (const char *fact = "tuk"; *fact; ++fact)
		a_false_fact(CREATE, (Fault){CALL_FSTAT, 1, LIES, 0, *fact}, (Fault){0}, EPERM, 0);
	/* The creation proves its folder alone, then the socket with it. */
	for (int file = 1; file <= 2; ++file)
		for (const char *fact = file == 1 ? "tid" : "tupsid"; *fact; ++fact)
			a_false_fact(CREATE, (Fault){CALL_FSTAT, 2 + file, LIES, 0, *fact}, (Fault){0}, ESTALE, 0);
	for (const char *fact = "tid"; *fact; ++fact)
		a_false_fact(CREATE, (Fault){CALL_LSTAT, 2, LIES, 0, *fact}, (Fault){0}, ESTALE, 0);
	for (size_t index = 0; index < sizeof(PROOF) / sizeof(PROOF[0]); ++index)
		for (const char *fact = PROOF[index].refused; *fact; ++fact) {
			const Look *look = &PROOF[index];
			int after = look->call == CALL_FSTAT ? 4 : look->call == CALL_LSTAT ? 2 : 1;
			a_false_fact(CREATE, (Fault){look->call, look->at + after, LIES, 0, *fact}, (Fault){0}, ESTALE, 0);
		}
	for (int proof = 0; proof < 2; ++proof) a_false_proof(GREET, proof, proof);
	for (int proof = 0; proof < 3; ++proof) a_false_proof(ENDS, proof, proof);
	a_false_proof(DESTROY, 0, 0);
	/* The folder is proved again, alone, before it goes. */
	for (size_t index = 0; index < 4; ++index)
		for (const char *fact = PROOF[index].refused; *fact; ++fact)
			a_false_fact(DESTROY, (Fault){PROOF[index].call, PROOF[index].at + 2, LIES, 0, *fact}, (Fault){0},
				-1, 0);
}

/* The producer must be the program that was started, for our user and group, at both looks. */
static void every_false_producer(void)
{
	static const struct { Call call; int at; char fact; int error; } FACTS[] = {
		{CALL_PEER_USER, 1, 'u', EPERM}, {CALL_PEER_USER, 1, 'g', EPERM},
		{CALL_PEER_PROCESS, 1, 's', EPERM}, {CALL_PEER_PROCESS, 1, 'p', ESTALE},
		{CALL_IMAGE, 1, 'p', ESTALE}, {CALL_IMAGE, 1, 'u', ESTALE},
		{CALL_PEER_PROCESS, 2, 'p', ESTALE}, {CALL_PEER_PROCESS, 2, 's', ESTALE}
	};
	for (size_t index = 0; index < sizeof(FACTS) / sizeof(FACTS[0]); ++index)
		for (int look = 0; look < 3; ++look) {
			/* A greeting looks once, the end twice. */
			int after = look == 2 ? (FACTS[index].call == CALL_PEER_PROCESS ? 2 : 1) : 0;
			World world;
			reach(&world, look == 0 ? GREET : ENDS);
			g_faults[0] = (Fault){FACTS[index].call, FACTS[index].at + after, LIES, 0, FACTS[index].fact};
			CHECK(receive(&world) == -FACTS[index].error);
			if (look < 2) CHECK(g_calls[CALL_READ] == 0);
			finish(&world);
		}
	/* A second answer that names nobody does not repeat the first. */
	World world;
	reach(&world, GREET);
	g_faults[0] = (Fault){CALL_PEER_PROCESS, 2, NOTHING, 0, 0};
	CHECK(receive(&world) == -ESTALE);
	finish(&world);
}

/* Number 0 is a descriptor like the others. */
static void the_lowest_descriptor(void)
{
	static const struct { Step step; Call call; int at; } CASES[] = {
		{CREATE, CALL_OPEN, 1}, {CREATE, CALL_OPEN, 2}, {CREATE, CALL_SOCKET, 1}, {GREET, CALL_ACCEPT, 1}
	};
	for (size_t index = 0; index < sizeof(CASES) / sizeof(CASES[0]); ++index) {
		World world;
		reach(&world, CASES[index].step);
		g_faults[0] = (Fault){CASES[index].call, CASES[index].at, LOWEST, 0, 0};
		CHECK(step(&world, CASES[index].step) == 0);
		forget_faults();
		if (CASES[index].step == GREET) {
			CHECK(descriptor_of(&world) == STDIN_FILENO);
			CHECK(shutdown(world.client, SHUT_WR) == 0 && receive(&world) == 1);
		} else CHECK(path_of(&world) != NULL);
		drop_client(&world);
		CHECK(destroy(&world) && names_left() == 0);
		errno = 0;
		CHECK(__real_fcntl(STDIN_FILENO, F_GETFD, 0) == -1 && errno == EBADF);
		CHECK(__real_open("/dev/null", O_RDONLY) == STDIN_FILENO);
		CHECK(open_descriptors() == world.before && !g_closed_twice);
	}
	/* A socket without any flag set is not one whose flags could not be read. */
	World world;
	reach(&world, CREATE);
	g_faults[0] = (Fault){CALL_FCNTL, 1, LIES, 0, 0};
	CHECK(create(&world) == 0);
	finish(&world);
}

/* ============================ */
/* ======= 5/ The time ======= */
/* ============================ */

static struct timespec at_time(int64_t seconds, int64_t nanoseconds)
{
	int64_t total = NOON.tv_nsec + nanoseconds;
	int64_t carried = total / 1000000000;
	return (struct timespec){NOON.tv_sec + seconds + carried, total - carried * 1000000000};
}

/* What is left of a time budget is given on, each started millisecond being spent. */
static void the_time_left(void)
{
	static const struct {
		int64_t seconds, nanoseconds;
		uint32_t budget, left;
	} CASES[] = {
		{0, 0, 5, 5}, {0, 1, 5, 4}, {0, 1000000, 5, 4}, {0, 1000001, 5, 3}, {0, 4000000, 5, 1},
		{0, 4000001, 5, 0}, {0, 5000000, 5, 0}, {1, 0, 5, 0}, {0, 0, 1, 1}, {0, 1, 1, 0},
		{1, 0, 1500, 500}, {1, 299999999, 1500, 200}, {2, 0, 1500, 0},
		{4294966, 0, 4294967295u, 1295}, {4294967, 0, 4294967295u, 295}, {4294968, 0, 4294967295u, 0},
		/* A clock that goes back tells nothing. */
		{0, -1, 5, 0}, {-1, 0, 5, 0}, {0, -999999, 5, 0}
	};
	for (size_t index = 0; index < sizeof(CASES) / sizeof(CASES[0]); ++index) {
		World world;
		reach(&world, GREET);
		g_scripted = true;
		g_times[0] = NOON;
		g_times[1] = at_time(CASES[index].seconds, CASES[index].nanoseconds);
		int answer = receive_within(&world, CASES[index].budget);
		g_scripted = false;
		ROW("time %zu, left %u", index, g_budget);
		if (CASES[index].left == 0) CHECK(answer == -ETIMEDOUT && g_calls[CALL_IMAGE] == 0);
		else CHECK(answer == 0 && g_budget == CASES[index].left);
		finish(&world);
	}
}

/* The whole end must fit in the budget: whichever reading is late, it refuses. */
static void every_late_reading(void)
{
	for (int late = 1; late <= 3; ++late) {
		World world;
		reach(&world, ENDS);
		g_scripted = true;
		for (int reading = 0; reading < 4; ++reading) g_times[reading] = at_time(reading >= late ? 3600 : 0, 0);
		CHECK(receive(&world) == -ETIMEDOUT);
		CHECK(g_calls[CALL_CLOCK] == late + 1 && g_calls[CALL_CLOSE] == 0);
		g_scripted = false;
		finish(&world);
	}
	/* The second look at the producer gets what is left then, not what was left before. */
	World world;
	reach(&world, ENDS);
	g_scripted = true;
	for (int reading = 0; reading < 4; ++reading) g_times[reading] = at_time(reading, 0);
	CHECK(receive(&world) == 1 && g_budget == BUDGET - 2000);
	g_scripted = false;
	finish(&world);
}

/* ============================ */
/* ======= 6/ The line ======= */
/* ============================ */

/* Says something in pieces, each received by a call of its own, then the end. */
static int said(const char *text, size_t size, size_t piece, bool ends)
{
	World world;
	reach(&world, CREATE);
	CHECK(create(&world) == 0);
	int answer = 0;
	for (size_t sent = 0; sent < size && answer == 0; sent += piece) {
		size_t now = size - sent < piece ? size - sent : piece;
		if (sent == 0) world.client = produce(text, now);
		else CHECK(write(world.client, text + sent, now) == (ssize_t)now);
		answer = receive(&world);
	}
	if (ends) {
		CHECK(answer == 0 && shutdown(world.client, SHUT_WR) == 0);
		answer = receive(&world);
	}
	finish(&world);
	return answer;
}

/* One exact line is taken, however it was cut; anything else is refused. */
static void the_exact_line(void)
{
	enum { SIZE = sizeof(LINE) - 1 };
	for (size_t piece = 1; piece <= SIZE; piece += 5) {
		ROW("pieces of %zu", piece);
		CHECK(said(LINE, SIZE, piece, true) == 1);
	}
	for (size_t at = 0; at < SIZE; ++at) {
		char wrong[] = LINE;
		wrong[at] ^= 1;
		CHECK(said(wrong, SIZE, SIZE, true) == -EPROTO);
	}
	CHECK(said(LINE, SIZE - 1, SIZE, true) == -EPROTO);
	CHECK(said(LINE "\n", SIZE + 1, SIZE + 1, true) == -EPROTO);
	CHECK(said("\n", 1, 1, true) == -EPROTO);
	/* A producer that says nothing. */
	World world;
	reach(&world, CREATE);
	CHECK(create(&world) == 0);
	world.client = produce("", 0);
	CHECK(shutdown(world.client, SHUT_WR) == 0 && receive(&world) == -EPROTO);
	CHECK(receive(&world) == -EPROTO);
	finish(&world);
	/* 64 bytes are kept; one more is refused as soon as it comes. */
	char filled[65];
	memset(filled, 'x', sizeof(filled));
	CHECK(said(filled, 64, 64, true) == -EPROTO);
	CHECK(said(filled, 64, 32, true) == -EPROTO);
	CHECK(said(filled, 65, 32, false) == -EOVERFLOW);
	CHECK(said(filled, 65, 64, false) == -EOVERFLOW);
}

/* ============================= */
/* ======= 7/ The whole ======= */
/* ============================= */

static bool ready(int descriptor)
{
	return (__real_fcntl(descriptor, F_GETFL, 0) & O_NONBLOCK) != 0 &&
		(__real_fcntl(descriptor, F_GETFD, 0) & FD_CLOEXEC) != 0;
}

static void a_whole_life(void)
{
	World world;
	reach(&world, CREATE);
	CHECK(create(&world) == 0);
	CHECK(names_left() == 3);
	const char *path = path_of(&world);
	CHECK(path != NULL);
	/* Its folder is the only one that was made. */
	char expected[PATH_MAX];
	snprintf(expected, sizeof(expected), "%s%s/notice", PLACE, g_folder + strlen(g_place));
	CHECK(strcmp(path, expected) == 0);
	struct stat folder, listener;
	CHECK(lstat(g_folder, &folder) == 0 && (folder.st_mode & 07777) == 0700);
	int listening = descriptor_of(&world);
	CHECK(fstat(listening, &listener) == 0 && S_ISSOCK(listener.st_mode) && ready(listening));

	world.client = produce(LINE, sizeof(LINE) - 1);
	CHECK(receive(&world) == 0);
	CHECK(descriptor_of(&world) == g_accepted && g_accepted != listening && ready(g_accepted));
	CHECK(path_of(&world) != NULL);
	CHECK(shutdown(world.client, SHUT_WR) == 0 && receive(&world) == 1);
	/* The producer sees the connection end, and nothing more is taken. */
	char byte;
	CHECK(__real_read(world.client, &byte, 1) == 0);
	CHECK(descriptor_of(&world) == -1);
	CHECK(receive(&world) == -EINVAL && g_calls[CALL_CLOCK] == 0);
	CHECK(path_of(&world) != NULL);
	finish(&world);
}

static void a_wrong_request(void)
{
	World world;
	reach(&world, CREATE);
	g_faults[0] = (Fault){CALL_GETSID, 1, LIES, 0, 0};
	CHECK(create(&world) == EINVAL && world.event == NULL);
	forget_faults();
	CHECK(ergopti_owned_listener_event_create(NULL) == EINVAL);
	CHECK(!ergopti_owned_listener_event_destroy(NULL) && !destroy(&world));
	CHECK(ergopti_owned_listener_event_path(NULL) == NULL);
	CHECK(ergopti_owned_listener_event_descriptor(NULL) == -1);
	/* What a channel that opened nothing says of itself. */
	g_faults[0] = (Fault){CALL_OPEN, 1, FAILS, ENOENT, 0};
	CHECK(create(&world) == ENOENT);
	CHECK(descriptor_of(&world) == -1 && path_of(&world) == NULL);
	finish(&world);

	CHECK(create(&world) == 0);
	Event *first = world.event;
	CHECK(create(&world) == EINVAL && world.event == first && names_left() == 3);
#define ASK(event, owner, budget, nonce) \
	ergopti_owned_listener_event_receive(event, owner, EXECUTABLE, IMAGE_DESCRIPTOR, DEVICE, INODE, budget, nonce)
	arm();
	CHECK(ASK(NULL, OWNER, BUDGET, NONCE) == -EINVAL);
	CHECK(ASK(first, NULL, BUDGET, NONCE) == -EINVAL);
	CHECK(ASK(first, OWNER, 0, NONCE) == -EINVAL);
	CHECK(ASK(first, OWNER, BUDGET, NULL) == -EINVAL);
	CHECK(ASK(first, OWNER, BUDGET, "") == -EINVAL);
	CHECK(ASK(first, OWNER, BUDGET, NONCE "0") == -EINVAL);
	char nonce[] = NONCE;
	nonce[31] = '\0';
	CHECK(ASK(first, OWNER, BUDGET, nonce) == -EINVAL);
	/* Every neighbor of the allowed characters, first and last. */
	for (const char *wrong = "/:`gAF"; *wrong; ++wrong)
		for (int at = 0; at < 32; at += 31) {
			strcpy(nonce, NONCE);
			nonce[at] = *wrong;
			ROW("nonce %s", nonce);
			CHECK(ASK(first, OWNER, BUDGET, nonce) == -EINVAL);
		}
	CHECK(g_calls[CALL_CLOCK] == 0 && g_calls[CALL_ACCEPT] == 0);
	g_armed = false;
	finish(&world);
}

/* ================================ */
/* ======= 8/ The retirement ======= */
/* ================================ */

/* Whatever stops a retirement, the next one goes on from there. */
static void every_stopped_retirement(void)
{
	static const struct { Call call; int count; } STOPS[] = {
		{CALL_FSTAT, 4}, {CALL_LSTAT, 4}, {CALL_FSTATAT, 1}, {CALL_UNLINKAT, 1}, {CALL_RMDIR, 1}
	};
	World whole;
	reach(&whole, DESTROY);
	CHECK(destroy(&whole));
	for (size_t index = 0; index < sizeof(STOPS) / sizeof(STOPS[0]); ++index)
		CHECK(g_calls[STOPS[index].call] == STOPS[index].count);
	CHECK(g_calls[CALL_CLOSE] == 4);
	drop_client(&whole);
	for (size_t index = 0; index < sizeof(STOPS) / sizeof(STOPS[0]); ++index)
		for (int at = 1; at <= STOPS[index].count; ++at) {
			World world;
			reach(&world, DESTROY);
			g_faults[0] = (Fault){STOPS[index].call, at, FAILS, EIO, 0};
			CHECK(!destroy(&world) && world.event != NULL);
			forget_faults();
			bool socket_gone = STOPS[index].call == CALL_RMDIR || (STOPS[index].call != CALL_FSTATAT && at > 2);
			CHECK(names_left() == (socket_gone ? 1 : 3));
			/* Its descriptors are closed: it no longer offers its socket. */
			CHECK(path_of(&world) == NULL && descriptor_of(&world) == -1);
			CHECK(receive(&world) == -ESTALE && g_calls[CALL_PEER_USER] == 0);
			finish(&world);
		}
}

/* A closing that failed stays a debt: nothing is taken away after it, and nobody is told it ended. */
static void every_failed_closing(void)
{
	static const int LEFT[] = {3, 3, 0, 0};
	for (int at = 1; at <= 4; ++at) {
		World world;
		reach(&world, DESTROY);
		g_faults[0] = (Fault){CALL_CLOSE, at, FAILS, ENOSPC, 0};
		CHECK(!destroy(&world) && world.event != NULL);
		drop_client(&world);
		CHECK(open_descriptors() == world.before + (at <= 2 ? 2 : 0));
		CHECK(receive(&world) == -EINVAL);
		abandon(&world, LEFT[at - 1]);
	}
	/* The connection of the producer, once everything was said. */
	World world;
	reach(&world, ENDS);
	g_faults[0] = (Fault){CALL_CLOSE, 1, FAILS, ENOSPC, 0};
	CHECK(receive(&world) == -EIO);
	forget_faults();
	CHECK(path_of(&world) == NULL && descriptor_of(&world) == -1);
	CHECK(receive(&world) == -EINVAL);
	abandon(&world, 3);
}

/* What others put in place of the socket or beside it is never taken away. */
static void names_replaced(void)
{
	World world;
	reach(&world, DESTROY);
	CHECK(names_left() == 3);
	char notice[sizeof(g_folder) + 8], aside[sizeof(g_folder) + 8];
	snprintf(notice, sizeof(notice), "%s/notice", g_folder);
	snprintf(aside, sizeof(aside), "%s/aside", g_folder);
	CHECK(rename(notice, aside) == 0);
	int foreign = open(notice, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0600);
	CHECK(foreign >= 0 && close(foreign) == 0);
	CHECK(path_of(&world) == NULL);
	CHECK(!destroy(&world) && names_left() == 3);
	CHECK(unlink(notice) == 0 && rename(aside, notice) == 0);

	/* A stranger's file beside it: the socket goes, the folder waits. */
	foreign = open(aside, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0600);
	CHECK(foreign >= 0 && close(foreign) == 0);
	CHECK(!destroy(&world) && names_left() == 1);
	CHECK(!destroy(&world) && g_calls[CALL_UNLINKAT] == 0 && g_calls[CALL_RMDIR] == 1);
	CHECK(unlink(aside) == 0);
	finish(&world);
}

static const CCase tests[] = {
		{"a whole life", a_whole_life},
		{"every failing call", every_failing_call},
		{"no memory", no_memory},
		{"a producer not ready", a_producer_not_ready},
		{"every false fact", every_false_fact},
		{"every false producer", every_false_producer},
		{"the lowest descriptor", the_lowest_descriptor},
		{"the time left", the_time_left},
		{"every late reading", every_late_reading},
		{"the exact line", the_exact_line},
		{"a wrong request", a_wrong_request},
		{"every stopped retirement", every_stopped_retirement},
		{"every failed closing", every_failed_closing},
		{"names replaced", names_replaced}
	};

/* The scratch folder comes before the case's name. */
int main(int argc, char **argv)
{
	CHECK(argc == 3);
	CHECK(snprintf(g_place, sizeof(g_place), "%s/tmp", argv[1]) < (int)sizeof(g_place));
	CHECK(mkdir(g_place, 0700) == 0 && chmod(g_place, 01777) == 0);
	CHECK(__real_lstat(g_place, &g_place_facts) == 0);
	/* The channel belongs to a program that leads its own session. */
	if (__real_getsid(0) != getpid()) CHECK(setsid() == getpid());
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
