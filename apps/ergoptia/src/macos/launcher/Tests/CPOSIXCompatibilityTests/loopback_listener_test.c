// apps/ergoptia/src/macos/launcher/Tests/CPOSIXCompatibilityTests/loopback_listener_test.c
/*
 * MODULE: Loopback Listener Identity Tests
 * DESCRIPTION:
 * Before the launcher talks to its local model server it asks macOS which
 * process holds the other end of the connection and which image it runs. This
 * program answers for macOS: one honest machine, on which every entry point
 * agrees, then the same machine where one call fails, lies about one fact or
 * takes too long, each in turn.
 *
 * FEATURES & RATIONALE:
 * 1. The tables say what the module promises: which false fact of which look
 *    refuses, with which error. A check that disappears makes its row wrong.
 * 2. The machine is honest about sizes: it fills what it is given room for and
 *    no more. A call that succeeds leaves an errno of its own, as POSIX allows,
 *    so an answer read from a stale errno shows.
 * 3. No kernel of macOS answers here: what a real one says stays on the list of
 *    hardware checks.
 */
#include "LoopbackListenerCompatibility.h"
#include "c_cases.h"
#include <arpa/inet.h>
#include <libproc.h>
#include <limits.h>
#include <mach/vm_prot.h>
#include <netinet/in.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <sys/proc.h>
#include <sys/proc_info.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

/* ============================ */
/* ======= 1/ The doors ======= */
/* ============================ */

typedef enum Call {
	CALL_NONE, CALL_CLOCK, CALL_BSD, CALL_SESSION, CALL_PATH, CALL_LSTAT, CALL_REALPATH, CALL_REGION,
	CALL_SOCKOPT, CALL_SOCKNAME, CALL_PEERNAME, CALL_LISTFDS, CALL_SOCKET, CALL_PIDS, CALL_CALLOC, CALL_COUNT
} Call;
static const char *const CALL_NAMES[CALL_COUNT] = {
	"none", "clock", "process facts", "session", "process path", "lstat", "realpath", "region",
	"socket type", "own address", "peer address", "descriptors", "socket facts", "processes", "calloc"
};

typedef enum Effect { FAILS, FAILS_SILENTLY, TAKES_TOO_LONG, LIES } Effect;

typedef struct Fault {
	Call call;
	int at;
	Effect effect;
	/* The false fact, or how many nanoseconds a slow call takes. */
	char fact;
	int64_t delay;
} Fault;

#define SECOND 1000000000LL
#define MILLISECOND 1000000LL
#define HOUR (3600 * SECOND)
/* A fault of every call of its kind, where the others strike one. */
enum { EVERY = -1 };
/* The errno of a call that fails, and the one a success leaves behind. */
enum { FAILURE = ENXIO, NOISE = EDOM };
enum { USER = 501, REAL_USER = 502, SOCKET = 9 };
enum { LISTENER = 4242, TWIN = 4243, HELPER = 4244, STRANGER = 77 };
/* SRUN of sys/proc.h. */
enum { RUNNING = 2 };
static const uint64_t DEVICE = 0xF1000004u, INODE = 0x1234567890u;
static const uint64_t BIRTH = 101, BIRTH_MICROSECONDS = 202;
static const char REQUESTED[] = "/var/models/server", PHYSICAL[] = "/private/var/models/server";
static const char ELSEWHERE[] = "/usr/bin/other";
enum { PAGE = 4096, LARGEST_TABLE = 70000 };

/* Everything one machine answers from. */
typedef struct Machine {
	Fault faults[2];
	int calls[CALL_COUNT];
	/* The calls made once the time was up, the clock excepted. */
	int after_late;
	bool late;
	int64_t now;
	uid_t user, real_user;
	uint32_t status;
	/* Its processes; a size of -2 is the honest one. */
	pid_t listener;
	int process_count, processes_said;
	/* Its memory: the image is mapped and executable in this region. */
	int image_region, region_count;
	/* The descriptors of the listener: the accepted connection is this one. */
	int accepted, descriptor_count, descriptors_said;
} Machine;
static Machine g_machine;
static pid_t g_processes[LARGEST_TABLE];

/* The honest machine: a kernel process, a stranger, the listener, a stranger. */
static void begin(void)
{
	g_machine = (Machine){.now = 7 * SECOND + SECOND / 4, .user = USER, .real_user = REAL_USER,
		.status = RUNNING, .listener = LISTENER, .process_count = 4, .processes_said = -2,
		.image_region = 2, .region_count = 4, .accepted = 2, .descriptor_count = 4, .descriptors_said = -2};
	const pid_t processes[] = {0, STRANGER, LISTENER, STRANGER + 1};
	memcpy(g_processes, processes, sizeof(processes));
	snprintf(case_row, sizeof(case_row), "honest machine");
}

static void arm(Fault fault)
{
	g_machine.faults[g_machine.faults[0].call != CALL_NONE] = fault;
	size_t length = strlen(case_row);
	snprintf(case_row + length, sizeof(case_row) - length, ", %s number %d, effect %d, fact %c",
		CALL_NAMES[fault.call], fault.at, (int)fault.effect, fault.fact ? fault.fact : '-');
}

/* Counts a call; returns the fault that strikes it, or NULL. */
static const Fault *door(Call call)
{
	int place = ++g_machine.calls[call];
	if (g_machine.late && call != CALL_CLOCK) ++g_machine.after_late;
	for (size_t index = 0; index < 2; ++index) {
		const Fault *fault = &g_machine.faults[index];
		if (fault->call != call || (fault->at != EVERY && fault->at != place)) continue;
		if (fault->effect != TAKES_TOO_LONG) return fault;
		g_machine.now += fault->delay;
		g_machine.late = true;
	}
	return NULL;
}

static bool fails(const Fault *fault)
{
	if (fault == NULL || fault->effect == LIES) return false;
	if (fault->effect == FAILS) errno = FAILURE;
	return true;
}

static char lie(const Fault *fault)
{
	return fault != NULL ? fault->fact : '\0';
}

int __wrap_clock_gettime(clockid_t clock, struct timespec *now)
{
	CHECK(clock == CLOCK_MONOTONIC);
	if (fails(door(CALL_CLOCK))) return -1;
	now->tv_sec = g_machine.now / SECOND;
	now->tv_nsec = g_machine.now % SECOND;
	errno = NOISE;
	return 0;
}

uid_t __wrap_geteuid(void) { return g_machine.user; }
uid_t __wrap_getuid(void) { return g_machine.real_user; }

pid_t __wrap_getsid(pid_t pid)
{
	CHECK(pid == g_machine.listener);
	const Fault *fault = door(CALL_SESSION);
	if (fails(fault)) return -1;
	return lie(fault) ? pid : getpid();
}

void *__real_calloc(size_t count, size_t size);
void *__wrap_calloc(size_t count, size_t size)
{
	if (fails(door(CALL_CALLOC))) return NULL;
	void *memory = __real_calloc(count, size);
	errno = NOISE;
	return memory;
}

/* ================================ */
/* ======= 2/ The processes ======= */
/* ================================ */

/* Which processes run the image: the listener, its twin, and a helper without the connection. */
static bool runs_image(pid_t pid)
{
	return pid == g_machine.listener || pid == TWIN || pid == HELPER;
}

int proc_listallpids(void *buffer, int size)
{
	const Fault *fault = door(CALL_PIDS);
	/* A failure is announced by 0 or by a negative count: both are none. */
	if (lie(fault) == '-') { errno = FAILURE; return -1; }
	if (lie(fault) == '_') return -1;
	if (lie(fault) == '0') { errno = FAILURE; return 0; }
	if (fails(fault)) return 0;
	if (buffer == NULL) {
		CHECK(size == 0);
		if (g_machine.processes_said != -2) return g_machine.processes_said;
		errno = NOISE;
		return g_machine.process_count;
	}
	int room = size / (int)sizeof(pid_t);
	int count = g_machine.process_count < room ? g_machine.process_count : room;
	memcpy(buffer, g_processes, (size_t)count * sizeof(pid_t));
	if (count < room) errno = NOISE;
	return count;
}

int proc_pidpath(int pid, void *buffer, uint32_t size)
{
	CHECK(pid > 0 && size == PROC_PIDPATHINFO_MAXSIZE);
	const Fault *fault = door(CALL_PATH);
	if (fails(fault)) return 0;
	const char *path = runs_image(pid) ? PHYSICAL : ELSEWHERE;
	switch (lie(fault)) {
	case '\0': break;
	/* No length, a length without room for the end, and no end at all. */
	case 'z': memcpy(buffer, PHYSICAL, sizeof(PHYSICAL)); return 0;
	case 'f': memcpy(buffer, PHYSICAL, sizeof(PHYSICAL)); return (int)size;
	case 'n': memset(buffer, 'a', size); return 10;
	case '/': path = "/"; break;
	case 'o': path = ELSEWHERE; break;
	default: abort();
	}
	memcpy(buffer, path, strlen(path) + 1);
	errno = NOISE;
	return (int)strlen(path);
}

static int process_facts(int pid, uint64_t argument, struct proc_bsdinfo *info)
{
	/* Dead processes are asked for too: they are refused by name. */
	CHECK(argument == 1);
	const Fault *fault = door(CALL_BSD);
	if (fails(fault)) return 0;
	char fact = lie(fault);
	/* The launcher and the process change user together. */
	if (fact == 'U') g_machine.user = 777;
	if (fact == 'R') g_machine.real_user = 778;
	*info = (struct proc_bsdinfo){.pbi_status = g_machine.status, .pbi_pid = (uint32_t)pid,
		.pbi_ppid = (uint32_t)getpid(), .pbi_uid = g_machine.user, .pbi_ruid = g_machine.real_user,
		.pbi_pgid = (uint32_t)pid, .pbi_start_tvsec = BIRTH, .pbi_start_tvusec = BIRTH_MICROSECONDS};
	switch (fact) {
	case '\0': case 'U': case 'R': break;
	case 'p': ++info->pbi_pid; break;
	case 'z': info->pbi_status = SZOMB; break;
	case 'u': ++info->pbi_uid; break;
	case 'r': ++info->pbi_ruid; break;
	case 'm': info->pbi_start_tvusec = 1000000; break;
	case 'S': ++info->pbi_start_tvsec; break;
	case 'M': ++info->pbi_start_tvusec; break;
	case 'T': info->pbi_status = g_machine.status == SSTOP ? RUNNING : SSTOP; break;
	case 'P': ++info->pbi_ppid; break;
	case 'G': ++info->pbi_pgid; break;
	/* One byte short, without a reason. */
	case 's': return (int)sizeof(*info) - 1;
	default: abort();
	}
	errno = NOISE;
	return (int)sizeof(*info);
}

/* Regions follow one another from 0: the image read only, another program, then the image itself. */
static int region_facts(uint64_t address, struct proc_regionwithpathinfo *info)
{
	const Fault *fault = door(CALL_REGION);
	if (fails(fault)) return 0;
	uint64_t index = address / PAGE;
	if (index >= (uint64_t)g_machine.region_count) { errno = EINVAL; return 0; }
	*info = (struct proc_regionwithpathinfo){
		.prp_prinfo = {.pri_protection = 1 | VM_PROT_EXECUTE, .pri_address = index * PAGE, .pri_size = PAGE}};
	struct vinfo_stat *mapped = &info->prp_vip.vip_vi.vi_stat;
	*mapped = (struct vinfo_stat){.vst_dev = (uint32_t)DEVICE, .vst_mode = S_IFREG | 0755,
		.vst_ino = INODE, .vst_uid = g_machine.user};
	if (index != (uint64_t)g_machine.image_region) {
		if (index % 2 == 0) info->prp_prinfo.pri_protection = 1;
		else ++mapped->vst_ino;
	}
	switch (lie(fault)) {
	case '\0': break;
	case 'x': info->prp_prinfo.pri_protection = 1; break;
	case 't': mapped->vst_mode = S_IFIFO | 0755; break;
	case 'u': ++mapped->vst_uid; break;
	case 'd': ++mapped->vst_dev; break;
	case 'i': ++mapped->vst_ino; break;
	case 's': return (int)sizeof(*info) - 1;
	/* An empty region ahead, one that ends where the walk stands, one before it, and one past the last address. */
	case '0': info->prp_prinfo.pri_address = address + PAGE; info->prp_prinfo.pri_size = 0; break;
	case 'b': info->prp_prinfo.pri_address = address - PAGE; break;
	case 'B': info->prp_prinfo.pri_address = 0; info->prp_prinfo.pri_size = PAGE; break;
	case 'w': info->prp_prinfo.pri_address = -(uint64_t)PAGE; info->prp_prinfo.pri_size = 2 * PAGE; break;
	default: abort();
	}
	errno = NOISE;
	return (int)sizeof(*info);
}

/* ============================ */
/* ======= 3/ The files ======= */
/* ============================ */

int __wrap_lstat(const char *path, struct stat *info)
{
	/* Only the known process may be looked at under a name of its own. */
	CHECK(strcmp(path, REQUESTED) == 0 || strcmp(path, PHYSICAL) == 0 || strcmp(path, "/") == 0);
	const Fault *fault = door(CALL_LSTAT);
	if (fails(fault)) return -1;
	*info = (struct stat){.st_dev = DEVICE, .st_ino = INODE, .st_mode = S_IFREG | 0755, .st_uid = g_machine.user};
	switch (lie(fault)) {
	case '\0': break;
	case 't': info->st_mode = S_IFLNK | 0755; break;
	case 'u': ++info->st_uid; break;
	case 'd': ++info->st_dev; break;
	case 'i': ++info->st_ino; break;
	default: abort();
	}
	errno = NOISE;
	return 0;
}

char *__wrap_realpath(const char *path, char *resolved)
{
	CHECK((strcmp(path, REQUESTED) == 0 || strcmp(path, PHYSICAL) == 0) && resolved == NULL);
	const Fault *fault = door(CALL_REALPATH);
	if (fails(fault)) return NULL;
	char *canonical = strdup(lie(fault) ? ELSEWHERE : PHYSICAL);
	errno = NOISE;
	return canonical;
}

/* ================================== */
/* ======= 4/ The connections ======= */
/* ================================== */

static const struct sockaddr_in OWN = {.sin_family = AF_INET, .sin_port = 0xC1A2, .sin_addr = {0x0100007F}};
static const struct sockaddr_in PEER = {.sin_family = AF_INET, .sin_port = 0xAA2C, .sin_addr = {0x0100007F}};

int __wrap_getsockopt(int descriptor, int level, int option, void *value, socklen_t *size)
{
	CHECK(descriptor == SOCKET && level == SOL_SOCKET && option == SO_TYPE && *size == sizeof(int));
	const Fault *fault = door(CALL_SOCKOPT);
	if (fails(fault)) return -1;
	*(int *)value = lie(fault) == 't' ? SOCK_DGRAM : SOCK_STREAM;
	if (lie(fault) == 'l') --*size;
	errno = NOISE;
	return 0;
}

static int address(Call call, const struct sockaddr_in *honest, struct sockaddr *given, socklen_t *size)
{
	CHECK(*size == sizeof(*honest));
	const Fault *fault = door(call);
	if (fails(fault)) return -1;
	struct sockaddr_in answer = *honest;
	switch (lie(fault)) {
	case '\0': break;
	case 'f': answer.sin_family = AF_INET6; break;
	case 'a': answer.sin_addr.s_addr = 0x0200007F; break;
	case 'p': ++answer.sin_port; break;
	case '0': answer.sin_port = 0; break;
	case 'l': --*size; break;
	default: abort();
	}
	memcpy(given, &answer, sizeof(answer));
	errno = NOISE;
	return 0;
}
int __wrap_getsockname(int descriptor, struct sockaddr *given, socklen_t *size)
{
	CHECK(descriptor == SOCKET);
	return address(CALL_SOCKNAME, &OWN, given, size);
}
int __wrap_getpeername(int descriptor, struct sockaddr *given, socklen_t *size)
{
	CHECK(descriptor == SOCKET);
	return address(CALL_PEERNAME, &PEER, given, size);
}

/* The first descriptor of a process is a file, the others are connections. */
static uint32_t descriptor_type(int descriptor)
{
	return descriptor == 0 && g_machine.accepted != 0 ? 1 : PROX_FDTYPE_SOCKET;
}

static int descriptor_table(uint64_t argument, struct proc_fdinfo *table, int size)
{
	CHECK(argument == 0);
	const Fault *fault = door(CALL_LISTFDS);
	if (fails(fault)) return 0;
	if (table == NULL) {
		CHECK(size == 0);
		if (g_machine.descriptors_said != -2) return g_machine.descriptors_said;
		errno = NOISE;
		return g_machine.descriptor_count * (int)sizeof(*table);
	}
	int room = size / (int)sizeof(*table);
	int count = g_machine.descriptor_count < room ? g_machine.descriptor_count : room;
	for (int index = 0; index < count; ++index)
		table[index] = (struct proc_fdinfo){.proc_fd = index, .proc_fdtype = descriptor_type(index)};
	errno = NOISE;
	return count * (int)sizeof(*table) + (lie(fault) == '+' ? 1 : 0);
}

int proc_pidfdinfo(int pid, int descriptor, int flavor, void *buffer, int size)
{
	CHECK(runs_image(pid) && flavor == PROC_PIDFDSOCKETINFO && size == sizeof(struct socket_fdinfo));
	const Fault *fault = door(CALL_SOCKET);
	if (fails(fault)) return 0;
	if (descriptor_type(descriptor) != PROX_FDTYPE_SOCKET) { errno = EBADF; return 0; }
	struct socket_fdinfo *info = buffer;
	/* The process sees the connection from the other side. */
	*info = (struct socket_fdinfo){.psi = {.soi_kind = SOCKINFO_TCP, .soi_type = SOCK_STREAM,
		.soi_protocol = IPPROTO_TCP, .soi_family = AF_INET, .soi_proto = {.pri_tcp = {
		.tcpsi_state = TSI_S_ESTABLISHED, .tcpsi_ini = {.insi_vflag = INI_IPV4,
		.insi_lport = PEER.sin_port, .insi_fport = OWN.sin_port,
		.insi_laddr = {.ina_46 = {PEER.sin_addr}}, .insi_faddr = {.ina_46 = {OWN.sin_addr}}}}}}};
	struct socket_info *socket = &info->psi;
	struct tcp_sockinfo *tcp = &socket->soi_proto.pri_tcp;
	/* Another client of the same server. */
	if (descriptor != g_machine.accepted || pid == HELPER) tcp->tcpsi_ini.insi_fport += 7;
	switch (lie(fault)) {
	case '\0': break;
	case 'k': ++socket->soi_kind; break;
	case 't': socket->soi_type = SOCK_DGRAM; break;
	case 'c': socket->soi_protocol = IPPROTO_UDP; break;
	case 'f': socket->soi_family = AF_INET6; break;
	case 'e': ++tcp->tcpsi_state; break;
	case 'v': tcp->tcpsi_ini.insi_vflag = 2; break;
	case 'l': ++tcp->tcpsi_ini.insi_lport; break;
	case 'r': ++tcp->tcpsi_ini.insi_fport; break;
	case 'L': ++tcp->tcpsi_ini.insi_laddr.ina_46.i46a_addr4.s_addr; break;
	case 'R': ++tcp->tcpsi_ini.insi_faddr.ina_46.i46a_addr4.s_addr; break;
	case 's': return size - 1;
	default: abort();
	}
	errno = NOISE;
	return size;
}

int proc_pidinfo(int pid, int flavor, uint64_t argument, void *buffer, int size)
{
	CHECK(runs_image(pid));
	switch (flavor) {
	case PROC_PIDTBSDINFO:
		CHECK(size == sizeof(struct proc_bsdinfo));
		return process_facts(pid, argument, buffer);
	case PROC_PIDREGIONPATHINFO:
		CHECK(size == sizeof(struct proc_regionwithpathinfo));
		return region_facts(argument, buffer);
	case PROC_PIDLISTFDS: return descriptor_table(argument, buffer, size);
	default: abort();
	}
}

/* =================================== */
/* ======= 5/ The entry points ======= */
/* =================================== */

/* The three that check an identity known already, as bits of a row. */
typedef enum Entry { SUSPENDED = 1, ACTIVE = 2, VALIDATE = 4 } Entry;
enum { IMAGE = SUSPENDED | ACTIVE, ALL = SUSPENDED | ACTIVE | VALIDATE };
static const Entry ENTRIES[] = {SUSPENDED, ACTIVE, VALIDATE};
enum { ENTRY_COUNT = 3, BUDGET = 1000 };

static ergopti_listener_identity known(void)
{
	return (ergopti_listener_identity){.pid = g_machine.listener, .uid = USER, .start_seconds = BIRTH,
		.start_microseconds = BIRTH_MICROSECONDS, .device = DEVICE, .inode = INODE};
}

static bool same(const ergopti_listener_identity *a, const ergopti_listener_identity *b)
{
	return a->pid == b->pid && a->uid == b->uid && a->start_seconds == b->start_seconds &&
		a->start_microseconds == b->start_microseconds && a->device == b->device && a->inode == b->inode;
}

static const ergopti_listener_identity JUNK = {-7, 7, 7, 7, 7, 7};

static int call(Entry entry, const char *executable, const ergopti_listener_identity *expected,
	uint32_t budget, ergopti_listener_identity *identity)
{
	errno = NOISE;
	switch (entry) {
	case SUSPENDED: return ergopti_suspended_image_validate(executable, expected, budget, identity);
	case ACTIVE: return ergopti_active_image_validate(executable, expected, budget, identity);
	case VALIDATE: return ergopti_listener_validate(SOCKET, executable, expected, budget, identity);
	default: abort();
	}
}

/* A new honest machine for one entry: a suspended image is stopped, the others run. */
static void prepare(Entry entry)
{
	begin();
	if (entry == SUSPENDED) g_machine.status = SSTOP;
	size_t length = strlen(case_row);
	snprintf(case_row + length, sizeof(case_row) - length, " for entry %d", (int)entry);
}

/* Runs one entry: a success gives the whole identity, a refusal gives none. */
static int verdict(Entry entry, uint32_t budget)
{
	const ergopti_listener_identity expected = known(), none = {0};
	ergopti_listener_identity identity = JUNK;
	int error = call(entry, REQUESTED, &expected, budget, &identity);
	if (error == 0) CHECK(same(&identity, &expected));
	else CHECK(same(&identity, entry == VALIDATE ? &JUNK : &none));
	return error;
}

/* Runs the search, without and with its diagnostic: both answer alike. */
static int discover(ergopti_listener_diagnostic *diagnostic)
{
	Machine before = g_machine;
	const ergopti_listener_identity expected = known();
	ergopti_listener_identity identity = JUNK, again = JUNK;
	errno = NOISE;
	int error = ergopti_listener_discover(SOCKET, REQUESTED, DEVICE, INODE, BUDGET, &identity);
	Machine after = g_machine;
	g_machine = before;
	*diagnostic = (ergopti_listener_diagnostic){7, 7, 7};
	errno = NOISE;
	CHECK(ergopti_listener_discover_diagnostic(SOCKET, REQUESTED, DEVICE, INODE, BUDGET, &again,
		diagnostic) == error);
	CHECK(memcmp(after.calls, g_machine.calls, sizeof(after.calls)) == 0);
	CHECK(same(&identity, &again));
	/* A refusal names nobody: not even the one of two listeners that was read first. */
	CHECK(same(&identity, error == 0 ? &expected : &JUNK));
	return error;
}

static int found(void)
{
	ergopti_listener_diagnostic diagnostic;
	return discover(&diagnostic);
}

/* ================================================= */
/* ======= 6/ Every call of a known identity ======= */
/* ================================================= */

/* One kind of call of an entry: how many there are, and what a failure of each answers. */
typedef struct Failing {
	int entries;
	Call call;
	int count;
	int first;
	int later;
} Failing;
static const Failing FAILING[] = {
	/* Without a clock there is no start; later, a time nobody can tell is up. */
	{ALL, CALL_CLOCK, 7, FAILURE, ETIMEDOUT},
	{ALL, CALL_BSD, 2, FAILURE, FAILURE}, {ALL, CALL_PATH, 2, FAILURE, FAILURE},
	{ALL, CALL_LSTAT, 4, FAILURE, FAILURE}, {ALL, CALL_REALPATH, 2, FAILURE, FAILURE},
	{ALL, CALL_REGION, 3, FAILURE, FAILURE},
	{IMAGE, CALL_SESSION, 2, ESTALE, ESTALE}, {VALIDATE, CALL_SESSION, 0, 0, 0},
	{IMAGE, CALL_SOCKOPT, 0, 0, 0}, {IMAGE, CALL_LISTFDS, 0, 0, 0}, {ALL, CALL_PIDS, 0, 0, 0},
	{VALIDATE, CALL_SOCKOPT, 2, EINVAL, EINVAL}, {VALIDATE, CALL_SOCKNAME, 2, FAILURE, FAILURE},
	{VALIDATE, CALL_PEERNAME, 2, FAILURE, FAILURE}, {VALIDATE, CALL_LISTFDS, 2, FAILURE, EIO},
	{VALIDATE, CALL_CALLOC, 1, ENOMEM, ENOMEM},
	/* Another connection may end meanwhile; without this one there is no witness. A file is not asked. */
	{VALIDATE, CALL_SOCKET, 2, 0, ENOENT}
};

static void every_failing_call(void)
{
	for (size_t index = 0; index < sizeof(FAILING) / sizeof(FAILING[0]); ++index)
		for (size_t which = 0; which < ENTRY_COUNT; ++which) {
			const Failing *row = &FAILING[index];
			Entry entry = ENTRIES[which];
			if ((row->entries & entry) == 0) continue;
			prepare(entry);
			CHECK(verdict(entry, BUDGET) == 0);
			CHECK(g_machine.calls[row->call] == row->count);
			for (int at = 1; at <= row->count; ++at) {
				prepare(entry);
				arm((Fault){row->call, at, FAILS});
				CHECK(verdict(entry, BUDGET) == (at == 1 ? row->first : row->later));
			}
		}
}

/* A call that fails without a reason is still a failure, and no older errno is its reason. */
static void every_silent_failure(void)
{
	static const struct { int entries; Call call; int count; int error; } rows[] = {
		{ALL, CALL_BSD, 2, EIO}, {ALL, CALL_PATH, 2, EIO}, {ALL, CALL_REALPATH, 2, EIO},
		{ALL, CALL_REGION, 3, ENOENT}, {VALIDATE, CALL_LISTFDS, 1, EOVERFLOW}
	};
	for (size_t index = 0; index < sizeof(rows) / sizeof(rows[0]); ++index)
		for (size_t which = 0; which < ENTRY_COUNT; ++which)
			for (int at = 1; at <= rows[index].count; ++at) {
				Entry entry = ENTRIES[which];
				if ((rows[index].entries & entry) == 0) continue;
				prepare(entry);
				arm((Fault){rows[index].call, at, FAILS_SILENTLY});
				CHECK(verdict(entry, BUDGET) == rows[index].error);
			}
}

/* Which false fact of which look refuses: the letters are those of each answer above. */
typedef struct Look {
	int entries;
	Call call;
	int at;
	const char *facts;
	int error;
} Look;
static const Look LOOKS[] = {
	/* A dead process, or one of somebody else, is none of ours; another birth is another process. */
	{ALL, CALL_BSD, 1, "pzurm", EPERM}, {ALL, CALL_BSD, 2, "pzurm", EPERM},
	{ALL, CALL_BSD, 1, "SM", ESTALE}, {ALL, CALL_BSD, 2, "SMUR", ESTALE},
	{ALL, CALL_BSD, 1, "s", EIO}, {ALL, CALL_BSD, 2, "s", EIO},
	/* A fact false from the start is no better: another process under the same number, a file of somebody else. */
	{ALL, CALL_BSD, EVERY, "pzurm", EPERM}, {ALL, CALL_BSD, EVERY, "SM", ESTALE},
	{IMAGE, CALL_BSD, EVERY, "TPG", ESTALE}, {ALL, CALL_LSTAT, EVERY, "tudi", ESTALE},
	/* The caller vouched for a user: the one it had. */
	{VALIDATE, CALL_BSD, 1, "U", ESTALE},
	/* An image is ours while we are its parent, it leads its group, and it is stopped or not as told. */
	{IMAGE, CALL_BSD, 1, "TPG", ESTALE}, {IMAGE, CALL_BSD, 2, "TPG", ESTALE},
	{VALIDATE, CALL_BSD, 1, "PG", 0}, {VALIDATE, CALL_BSD, 2, "PG", 0},
	{IMAGE, CALL_SESSION, 1, "o", ESTALE}, {IMAGE, CALL_SESSION, 2, "o", ESTALE},
	{ALL, CALL_PATH, 1, "zfn", EIO}, {ALL, CALL_PATH, 2, "zfn", EIO},
	{ALL, CALL_PATH, 1, "/o", ENOENT}, {ALL, CALL_PATH, 2, "/o", ENOENT},
	{ALL, CALL_LSTAT, 1, "tudi", ESTALE}, {ALL, CALL_LSTAT, 2, "tudi", ESTALE},
	{ALL, CALL_LSTAT, 3, "tudi", ESTALE}, {ALL, CALL_LSTAT, 4, "tudi", ESTALE},
	{ALL, CALL_REALPATH, 1, "o", ENOENT}, {ALL, CALL_REALPATH, 2, "o", ENOENT},
	/* The memory ends without the executable image: the kernel's own reason. */
	{ALL, CALL_REGION, 3, "xtudi", EINVAL}, {ALL, CALL_REGION, 3, "s", ENOENT},
	/* A walk that does not go forward is stopped, even if the image would come next. */
	{ALL, CALL_REGION, 1, "0w", EOVERFLOW}, {ALL, CALL_REGION, 2, "0bB", EOVERFLOW},
	{VALIDATE, CALL_SOCKOPT, 1, "tl", EINVAL}, {VALIDATE, CALL_SOCKOPT, 2, "tl", EINVAL},
	{VALIDATE, CALL_SOCKNAME, 1, "fa0l", EINVAL}, {VALIDATE, CALL_SOCKNAME, 2, "fa0l", EINVAL},
	{VALIDATE, CALL_PEERNAME, 1, "fa0l", EINVAL}, {VALIDATE, CALL_PEERNAME, 2, "fa0l", EINVAL},
	/* The process holds no such connection, or the connection became another. */
	{VALIDATE, CALL_SOCKNAME, 1, "p", ENOENT}, {VALIDATE, CALL_SOCKNAME, 2, "p", ESTALE},
	{VALIDATE, CALL_PEERNAME, 1, "p", ENOENT}, {VALIDATE, CALL_PEERNAME, 2, "p", ESTALE},
	{VALIDATE, CALL_LISTFDS, 2, "+", EIO},
	{VALIDATE, CALL_SOCKET, 2, "ktcfevlrLRs", ENOENT}
};

static void every_false_fact(void)
{
	for (size_t index = 0; index < sizeof(LOOKS) / sizeof(LOOKS[0]); ++index)
		for (size_t which = 0; which < ENTRY_COUNT; ++which)
			for (const char *fact = LOOKS[index].facts; *fact; ++fact) {
				Entry entry = ENTRIES[which];
				if ((LOOKS[index].entries & entry) == 0) continue;
				prepare(entry);
				arm((Fault){LOOKS[index].call, LOOKS[index].at, LIES, *fact});
				CHECK(verdict(entry, BUDGET) == LOOKS[index].error);
			}
}

/* What a call that outlasts the time answers, and how many calls follow it before the clock is read. */
typedef struct Slow {
	int entries;
	Call call;
	int at;
	int error;
	int after;
} Slow;
static const Slow SLOW[] = {
	{IMAGE, CALL_BSD, 1, ETIMEDOUT, 1}, {IMAGE, CALL_SESSION, 1, ETIMEDOUT, 0},
	{VALIDATE, CALL_BSD, 1, ETIMEDOUT, 4},
	{ALL, CALL_PATH, 1, ETIMEDOUT, 3}, {ALL, CALL_LSTAT, 1, ETIMEDOUT, 2},
	{ALL, CALL_REALPATH, 1, ETIMEDOUT, 1}, {ALL, CALL_LSTAT, 2, ETIMEDOUT, 0},
	{ALL, CALL_REGION, 1, ETIMEDOUT, 0}, {ALL, CALL_REGION, 2, ETIMEDOUT, 0},
	{IMAGE, CALL_REGION, 3, ETIMEDOUT, 0}, {IMAGE, CALL_BSD, 2, ETIMEDOUT, 5},
	{IMAGE, CALL_PATH, 2, ETIMEDOUT, 4}, {IMAGE, CALL_LSTAT, 3, ETIMEDOUT, 3},
	{IMAGE, CALL_REALPATH, 2, ETIMEDOUT, 2}, {IMAGE, CALL_LSTAT, 4, ETIMEDOUT, 1},
	{IMAGE, CALL_SESSION, 2, ETIMEDOUT, 0},
	{VALIDATE, CALL_REGION, 3, ETIMEDOUT, 6}, {VALIDATE, CALL_SOCKOPT, 1, ETIMEDOUT, 5},
	{VALIDATE, CALL_SOCKNAME, 1, ETIMEDOUT, 4}, {VALIDATE, CALL_PEERNAME, 1, ETIMEDOUT, 3},
	{VALIDATE, CALL_LISTFDS, 1, ETIMEDOUT, 2}, {VALIDATE, CALL_CALLOC, 1, ETIMEDOUT, 1},
	{VALIDATE, CALL_LISTFDS, 2, ETIMEDOUT, 0}, {VALIDATE, CALL_SOCKET, 1, ETIMEDOUT, 0}
};

static void every_slow_call(void)
{
	for (size_t index = 0; index < sizeof(SLOW) / sizeof(SLOW[0]); ++index)
		for (size_t which = 0; which < ENTRY_COUNT; ++which) {
			Entry entry = ENTRIES[which];
			if ((SLOW[index].entries & entry) == 0) continue;
			prepare(entry);
			arm((Fault){SLOW[index].call, SLOW[index].at, TAKES_TOO_LONG, 0, HOUR});
			CHECK(verdict(entry, BUDGET) == SLOW[index].error);
			CHECK(g_machine.after_late == SLOW[index].after);
		}
}

/* The time is up when that many whole milliseconds went by, or when it runs backward. */
static void the_budget(void)
{
	static const struct { uint32_t budget; int64_t delay; int error; } rows[] = {
		{1, 0, 0}, {1, MILLISECOND - 1, 0}, {1, MILLISECOND, ETIMEDOUT}, {1, -1, ETIMEDOUT},
		{1000, SECOND - 1, 0}, {1000, SECOND, ETIMEDOUT}, {1000, -2 * SECOND, ETIMEDOUT},
		{1001, SECOND + MILLISECOND - 1, 0}, {1001, SECOND + MILLISECOND, ETIMEDOUT},
		{UINT32_MAX, HOUR, 0}
	};
	for (size_t index = 0; index < sizeof(rows) / sizeof(rows[0]); ++index)
		for (size_t which = 0; which < 2; ++which) {
			prepare(ENTRIES[which]);
			arm((Fault){CALL_SESSION, 2, TAKES_TOO_LONG, 0, rows[index].delay});
			ROW("budget %zu of entry %zu", index, which);
			CHECK(verdict(ENTRIES[which], rows[index].budget) == rows[index].error);
		}
}

/* ================================ */
/* ======= 7/ What is asked ======= */
/* ================================ */

static void refused_requests(void)
{
	for (size_t which = 0; which < ENTRY_COUNT; ++which) {
		Entry entry = ENTRIES[which];
		enum { NO_EXPECTED, NO_PATH, EMPTY, RELATIVE, SLASH_SECOND, PID_ZERO, PID_NEGATIVE, OTHER_USER,
			MICROSECONDS, NO_TIME, REQUESTS };
		for (int request = 0; request < REQUESTS; ++request) {
			prepare(entry);
			ROW("request %d of entry %d", request, (int)entry);
			ergopti_listener_identity expected = known(), identity = JUNK, none = {0};
			const char *path = REQUESTED;
			if (request == NO_PATH) path = NULL;
			if (request == EMPTY) path = "";
			if (request == RELATIVE) path = "models/server";
			if (request == SLASH_SECOND) path = "./server";
			if (request == PID_ZERO) expected.pid = 0;
			if (request == PID_NEGATIVE) expected.pid = -1;
			if (request == OTHER_USER) ++expected.uid;
			if (request == MICROSECONDS) expected.start_microseconds = 1000000;
			CHECK(call(entry, path, request == NO_EXPECTED ? NULL : &expected,
				request == NO_TIME ? 0 : BUDGET, &identity) == EINVAL);
			CHECK(same(&identity, entry == VALIDATE ? &JUNK : &none));
			/* A request that means nothing asks the machine nothing. */
			for (int asked = 0; asked < CALL_COUNT; ++asked) CHECK(g_machine.calls[asked] == 0);
		}
		prepare(entry);
		ergopti_listener_identity expected = known();
		CHECK(call(entry, REQUESTED, &expected, BUDGET, NULL) == EINVAL);
		CHECK(g_machine.calls[CALL_CLOCK] == 0);
		/* The first process there can be. */
		prepare(entry);
		g_machine.listener = 1;
		CHECK(verdict(entry, BUDGET) == 0);
	}
}

/* An image far in a process's memory is found, up to the bound of the walk and not past it. */
static void the_longest_walk(void)
{
	static const struct { int region; int error; } rows[] = {{0, 0}, {8191, 0}, {8192, EOVERFLOW}};
	for (size_t index = 0; index < sizeof(rows) / sizeof(rows[0]); ++index)
		for (size_t which = 0; which < ENTRY_COUNT; ++which) {
			prepare(ENTRIES[which]);
			ROW("image in region %d of entry %zu", rows[index].region, which);
			g_machine.image_region = rows[index].region;
			g_machine.region_count = 8200;
			CHECK(verdict(ENTRIES[which], BUDGET) == rows[index].error);
		}
}

/* The table of descriptors: the size said first, how many there are then, which one is ours. */
static void the_descriptor_table(void)
{
	static const struct { int said; int count; int accepted; int error; } rows[] = {
		{-2, 4, 0, 0}, {-2, 4, 3, 0}, {-2, 4, -1, ENOENT}, {-2, 1, 0, 0},
		/* No size is no answer; any other is a hint, the table itself decides. */
		{0, 4, 2, EOVERFLOW}, {-1, 4, 2, EOVERFLOW}, {1, 4, 2, 0},
		{8192 * 8, 4, 2, 0}, {8193 * 8, 4, 2, EOVERFLOW},
		/* Fifteen more may open meanwhile. A table that fills the room may be cut short. */
		{4 * 8, 19, 18, 0}, {4 * 8, 20, 2, EIO}, {4 * 8, 40, 2, EIO}, {4 * 8, 0, 2, EIO}
	};
	for (size_t index = 0; index < sizeof(rows) / sizeof(rows[0]); ++index) {
		prepare(VALIDATE);
		ROW("descriptor table %zu", index);
		g_machine.descriptors_said = rows[index].said;
		g_machine.descriptor_count = rows[index].count;
		g_machine.accepted = rows[index].accepted;
		CHECK(verdict(VALIDATE, BUDGET) == rows[index].error);
	}
	/* Every connection was read: that ours is not there is known, however long the last took. */
	prepare(VALIDATE);
	g_machine.accepted = -1;
	arm((Fault){CALL_SOCKET, 3, TAKES_TOO_LONG, 0, HOUR});
	CHECK(verdict(VALIDATE, BUDGET) == ENOENT);
}

/* ============================= */
/* ======= 8/ The search ======= */
/* ============================= */

/* One fault of the search: its answer, and what the diagnostic says of the candidate. */
typedef struct Search {
	Call call;
	int at;
	char fact;
	int error;
	uint32_t matches;
	uint32_t stage;
	int32_t reason;
} Search;
static const Search SEARCHES[] = {
	/* Before any candidate: the connection itself, the clock, the list. */
	{CALL_SOCKOPT, 1, 0, EINVAL, 0, 0, 0}, {CALL_SOCKNAME, 1, 0, FAILURE, 0, 0, 0},
	{CALL_PEERNAME, 1, 0, FAILURE, 0, 0, 0}, {CALL_CLOCK, 1, 0, FAILURE, 0, 0, 0},
	{CALL_PIDS, 1, 0, EOVERFLOW, 0, 0, 0}, {CALL_CALLOC, 1, 0, ENOMEM, 0, 0, 0},
	{CALL_PIDS, 2, 0, EOVERFLOW, 0, 0, 0},
	{CALL_CLOCK, 2, 0, ETIMEDOUT, 0, 0, 0}, {CALL_CLOCK, 3, 0, ETIMEDOUT, 0, 0, 0},
	{CALL_CLOCK, 4, 0, ETIMEDOUT, 0, 0, 0},
	/* Processes that end meanwhile are not candidates. */
	{CALL_PATH, 1, 0, 0, 1, 0, 0}, {CALL_PATH, 5, 0, 0, 1, 0, 0},
	{CALL_PATH, 2, 0, ENOENT, 0, 0, 0}, {CALL_LSTAT, 2, 0, ENOENT, 0, 0, 0},
	{CALL_REALPATH, 2, 0, ENOENT, 0, 0, 0}, {CALL_LSTAT, 3, 'i', ENOENT, 0, 0, 0},
	/* The candidate, stage after stage. */
	{CALL_BSD, 1, 0, ENOENT, 1, 1, FAILURE}, {CALL_BSD, 1, 'z', ENOENT, 1, 1, EPERM},
	{CALL_PATH, 3, 0, ENOENT, 1, 3, FAILURE}, {CALL_LSTAT, 4, 'd', ENOENT, 1, 3, ESTALE},
	{CALL_CLOCK, 5, 0, ETIMEDOUT, 1, 4, ETIMEDOUT}, {CALL_REGION, 3, 'x', ENOENT, 1, 4, EINVAL},
	{CALL_SOCKOPT, 2, 0, ENOENT, 1, 5, EINVAL}, {CALL_SOCKNAME, 2, 0, ENOENT, 1, 5, FAILURE},
	{CALL_LISTFDS, 1, 0, ENOENT, 1, 6, FAILURE}, {CALL_CALLOC, 2, 0, ENOENT, 1, 6, ENOMEM},
	{CALL_CLOCK, 8, 0, ETIMEDOUT, 1, 6, ETIMEDOUT}, {CALL_SOCKET, 2, 'l', ENOENT, 1, 6, ENOENT},
	{CALL_BSD, 2, 0, ENOENT, 1, 7, FAILURE}, {CALL_BSD, 2, 'u', ENOENT, 1, 7, EPERM},
	{CALL_PATH, 4, 0, ENOENT, 1, 8, FAILURE}, {CALL_LSTAT, 7, 'i', ENOENT, 1, 8, ESTALE},
	{CALL_BSD, 2, 'S', ENOENT, 1, 9, ESTALE},
	{CALL_SOCKOPT, 3, 0, ENOENT, 1, 10, EINVAL}, {CALL_PEERNAME, 3, 0, ENOENT, 1, 10, FAILURE},
	{CALL_SOCKNAME, 3, 'p', ENOENT, 1, 11, ESTALE}, {CALL_PEERNAME, 3, 'p', ENOENT, 1, 11, ESTALE},
	/* The list was not read to its end: a second listener could stand there. */
	{CALL_CLOCK, 11, 0, ETIMEDOUT, 1, 0, 0}
};

static void every_stage_of_the_search(void)
{
	ergopti_listener_diagnostic diagnostic;
	begin();
	CHECK(discover(&diagnostic) == 0);
	CHECK(diagnostic.path_matches == 1 && diagnostic.candidate_stage == 0 && diagnostic.candidate_errno == 0);
	/* The kernel's own process, number 0, is never looked at. */
	CHECK(g_machine.calls[CALL_PATH] == 5 && g_machine.calls[CALL_CLOCK] == 11);
	for (size_t index = 0; index < sizeof(SEARCHES) / sizeof(SEARCHES[0]); ++index) {
		const Search *row = &SEARCHES[index];
		begin();
		arm((Fault){row->call, row->at, row->fact ? LIES : FAILS, row->fact});
		CHECK(discover(&diagnostic) == row->error);
		CHECK(diagnostic.path_matches == row->matches);
		CHECK(diagnostic.candidate_stage == row->stage && diagnostic.candidate_errno == row->reason);
	}
}

/* Who runs on the machine, in the order of the list; 0 ends it. */
static void who_listens(void)
{
	static const struct { pid_t processes[6]; pid_t listener; int error; uint32_t matches; } rows[] = {
		{{LISTENER}, LISTENER, 0, 1}, {{STRANGER, LISTENER}, LISTENER, 0, 1},
		{{LISTENER, STRANGER}, LISTENER, 0, 1}, {{STRANGER}, LISTENER, ENOENT, 0},
		{{1}, 1, 0, 1}, {{-1, LISTENER}, LISTENER, 0, 1},
		/* The server's helper runs the same image without holding this connection. */
		{{HELPER, LISTENER}, LISTENER, 0, 2}, {{LISTENER, HELPER}, LISTENER, 0, 2},
		{{HELPER}, LISTENER, ENOENT, 1},
		/* Two processes sharing the connection: neither is the one. */
		{{LISTENER, TWIN}, LISTENER, EEXIST, 2}, {{LISTENER, TWIN, LISTENER}, LISTENER, EEXIST, 2},
		{{LISTENER, STRANGER, TWIN, HELPER}, LISTENER, EEXIST, 2}
	};
	for (size_t index = 0; index < sizeof(rows) / sizeof(rows[0]); ++index) {
		begin();
		ROW("processes %zu", index);
		g_machine.listener = rows[index].listener;
		memcpy(g_processes, rows[index].processes, sizeof(rows[index].processes));
		g_machine.process_count = 0;
		while (g_processes[g_machine.process_count] != 0) ++g_machine.process_count;
		ergopti_listener_diagnostic diagnostic;
		CHECK(discover(&diagnostic) == rows[index].error);
		CHECK(diagnostic.path_matches == rows[index].matches);
	}
}

static void a_slow_search(void)
{
	/* Nobody is looked at once the time is up. */
	begin();
	arm((Fault){CALL_PIDS, 2, TAKES_TOO_LONG, 0, HOUR});
	CHECK(found() == ETIMEDOUT);
	CHECK(g_machine.after_late == 0);
	/* Even when the listener would be refused for another reason. */
	begin();
	arm((Fault){CALL_PIDS, 2, TAKES_TOO_LONG, 0, HOUR});
	arm((Fault){CALL_BSD, 1, LIES, 'z'});
	CHECK(found() == ETIMEDOUT);
	/* Everybody was looked at: what was found is the answer, however long the last look took. */
	begin();
	g_machine.process_count = 3;
	arm((Fault){CALL_PEERNAME, 3, TAKES_TOO_LONG, 0, HOUR});
	CHECK(found() == 0);
	/* Two listeners are two, whatever remains to be read. */
	begin();
	const pid_t processes[] = {LISTENER, TWIN, STRANGER};
	memcpy(g_processes, processes, sizeof(processes));
	g_machine.process_count = 3;
	arm((Fault){CALL_PEERNAME, 5, TAKES_TOO_LONG, 0, HOUR});
	CHECK(found() == EEXIST);
	CHECK(g_machine.after_late == 0);
}

/* The list of processes: how many it says, how many there are then, and where the listener stands. */
typedef struct List {
	int said;
	int count;
	int listener;
	bool read;
} List;
static const List LISTS[] = {
	{0, 4, 2, false}, {-1, 4, 2, false}, {1, 1, 0, true},
	{65536, 4, 2, true}, {65537, 4, 2, false},
	/* Thirty-one more may start meanwhile. A list that fills the room may be cut short. */
	{4, 35, 34, true}, {4, 36, 2, false}, {4, 50, 2, false}, {4, 0, 2, false}
};

static void lay_out(const List *list)
{
	begin();
	ROW("a list saying %d, holding %d", list->said, list->count);
	g_machine.processes_said = list->said;
	g_machine.process_count = list->count;
	for (int index = 0; index < 60; ++index) g_processes[index] = STRANGER + index;
	g_processes[list->listener] = LISTENER;
}

static void the_process_list(void)
{
	for (size_t index = 0; index < sizeof(LISTS) / sizeof(LISTS[0]); ++index) {
		lay_out(&LISTS[index]);
		CHECK(found() == (LISTS[index].read ? 0 : EOVERFLOW));
	}
}

static void refused_searches(void)
{
	static const struct { const char *path; uint32_t budget; bool nowhere; } rows[] = {
		{NULL, BUDGET, false}, {"", BUDGET, false}, {"models/server", BUDGET, false},
		{"./server", BUDGET, false}, {REQUESTED, 0, false}, {REQUESTED, BUDGET, true}
	};
	for (size_t index = 0; index < sizeof(rows) / sizeof(rows[0]); ++index) {
		begin();
		ROW("search %zu", index);
		ergopti_listener_identity identity = JUNK;
		ergopti_listener_identity *given = rows[index].nowhere ? NULL : &identity;
		ergopti_listener_diagnostic diagnostic = {7, 7, 7};
		CHECK(ergopti_listener_discover(SOCKET, rows[index].path, DEVICE, INODE, rows[index].budget, given) == EINVAL);
		CHECK(ergopti_listener_discover_diagnostic(SOCKET, rows[index].path, DEVICE, INODE,
			rows[index].budget, given, &diagnostic) == EINVAL);
		CHECK(diagnostic.path_matches == 0 && diagnostic.candidate_stage == 0 && diagnostic.candidate_errno == 0);
		CHECK(same(&identity, &JUNK));
		for (int asked = 0; asked < CALL_COUNT; ++asked) CHECK(g_machine.calls[asked] == 0);
	}
	begin();
	ergopti_listener_identity identity = JUNK;
	CHECK(ergopti_listener_discover_diagnostic(SOCKET, REQUESTED, DEVICE, INODE, BUDGET, &identity, NULL) == EINVAL);
	CHECK(same(&identity, &JUNK));
}

/* ==================================== */
/* ======= 9/ The known process ======= */
/* ==================================== */

typedef ergopti_listener_peer_diagnostic Peer;

static bool alike(const Peer *a, const Peer *b)
{
	return a->listed == b->listed && a->pathreceived == b->pathreceived && a->pathmatches == b->pathmatches &&
		a->uidmatches == b->uidmatches && a->devicematches == b->devicematches &&
		a->inodematches == b->inodematches && a->list_errno == b->list_errno &&
		a->path_errno == b->path_errno && a->stat_errno == b->stat_errno &&
		a->canonical_errno == b->canonical_errno;
}

/* What the two looks at the known process say. */
static void known_peer(pid_t pid, const char *executable, Peer lexical, Peer physical)
{
	Peer given[2];
	memset(given, 0x5A, sizeof(given));
	errno = NOISE;
	ergopti_listener_known_peer_diagnostic(pid, executable, DEVICE, INODE, &given[0], &given[1]);
	CHECK(alike(&given[0], &lexical));
	CHECK(alike(&given[1], &physical));
}

/* Everything true under the physical name; the other name is only another spelling. */
static const Peer TRUTH = {.listed = 1, .pathreceived = 1, .pathmatches = 1, .uidmatches = 1,
	.devicematches = 1, .inodematches = 1};

static Peer truth_but(size_t field, int32_t value)
{
	Peer peer = TRUTH;
	memcpy((char *)&peer + field, &value, sizeof(value));
	return peer;
}
#define BUT(field, value) truth_but(offsetof(Peer, field), value)

static void a_known_process(void)
{
	begin();
	known_peer(LISTENER, REQUESTED, BUT(pathmatches, 0), TRUTH);
	/* It is listed first, last, or not at all. */
	begin();
	g_processes[0] = LISTENER;
	g_processes[2] = STRANGER;
	known_peer(LISTENER, REQUESTED, BUT(pathmatches, 0), TRUTH);
	begin();
	g_machine.process_count = 3;
	known_peer(LISTENER, REQUESTED, BUT(pathmatches, 0), TRUTH);
	begin();
	g_machine.process_count = 2;
	Peer unlisted = BUT(listed, 0), lexical = unlisted;
	lexical.pathmatches = 0;
	known_peer(LISTENER, REQUESTED, lexical, unlisted);
	/* One structure for both looks holds the last one, the physical. */
	begin();
	Peer both;
	memset(&both, 0x5A, sizeof(both));
	ergopti_listener_known_peer_diagnostic(LISTENER, REQUESTED, DEVICE, INODE, &both, &both);
	CHECK(alike(&both, &TRUTH));
	/* The first process there can be. */
	begin();
	g_machine.listener = g_processes[2] = 1;
	known_peer(1, REQUESTED, BUT(pathmatches, 0), TRUTH);
	/* The name it was asked under leads to another program. */
	begin();
	arm((Fault){CALL_REALPATH, 1, LIES, 'o'});
	known_peer(LISTENER, REQUESTED, BUT(pathmatches, 0), BUT(pathmatches, 0));
	/* The shortest path there can be was received like another. */
	begin();
	arm((Fault){CALL_PATH, 1, LIES, '/'});
	known_peer(LISTENER, REQUESTED, BUT(pathmatches, 0), BUT(pathmatches, 0));
}

static void a_known_process_refused(void)
{
	const Peer invalid = {.path_errno = EINVAL};
	const struct { pid_t pid; const char *path; } rows[] = {{0, REQUESTED}, {-1, REQUESTED}, {LISTENER, NULL}};
	for (size_t index = 0; index < sizeof(rows) / sizeof(rows[0]); ++index) {
		begin();
		ROW("known process %zu", index);
		known_peer(rows[index].pid, rows[index].path, invalid, invalid);
		for (int asked = 0; asked < CALL_COUNT; ++asked) CHECK(g_machine.calls[asked] == 0);
	}
	/* Without room for both answers there is none. */
	Peer given, junk;
	memset(&junk, 0x5A, sizeof(junk));
	begin();
	given = junk;
	ergopti_listener_known_peer_diagnostic(LISTENER, REQUESTED, DEVICE, INODE, NULL, &given);
	CHECK(alike(&given, &junk));
	ergopti_listener_known_peer_diagnostic(LISTENER, REQUESTED, DEVICE, INODE, &given, NULL);
	CHECK(alike(&given, &junk));
	CHECK(g_machine.calls[CALL_PIDS] == 0);
}

/* A list that cannot be read says why, and the process is looked at all the same. */
static void a_known_process_without_a_list(void)
{
	static const struct { Call call; int at; Effect effect; char fact; int error; } rows[] = {
		{CALL_PIDS, 1, LIES, '-', FAILURE}, {CALL_PIDS, 2, LIES, '-', FAILURE},
		{CALL_PIDS, 1, LIES, '_', EOVERFLOW}, {CALL_PIDS, 2, LIES, '_', EOVERFLOW},
		{CALL_PIDS, 1, LIES, '0', EOVERFLOW}, {CALL_PIDS, 2, LIES, '0', EOVERFLOW},
		{CALL_CALLOC, 1, FAILS, 0, ENOMEM}
	};
	for (size_t index = 0; index < sizeof(rows) / sizeof(rows[0]); ++index) {
		begin();
		arm((Fault){rows[index].call, rows[index].at, rows[index].effect, rows[index].fact});
		Peer physical = BUT(listed, 0);
		physical.list_errno = rows[index].error;
		Peer lexical = physical;
		lexical.pathmatches = 0;
		known_peer(LISTENER, REQUESTED, lexical, physical);
	}
	for (size_t index = 0; index < sizeof(LISTS) / sizeof(LISTS[0]); ++index) {
		lay_out(&LISTS[index]);
		Peer physical = BUT(listed, LISTS[index].read ? 1 : 0);
		physical.list_errno = LISTS[index].read ? 0 : EOVERFLOW;
		Peer lexical = physical;
		lexical.pathmatches = 0;
		known_peer(LISTENER, REQUESTED, lexical, physical);
	}
}

static void a_known_process_without_a_path(void)
{
	static const struct { Effect effect; char fact; int error; } rows[] = {
		{FAILS, 0, FAILURE}, {FAILS_SILENTLY, 0, EIO}, {LIES, 'z', EIO}, {LIES, 'f', EIO}, {LIES, 'n', EIO}
	};
	for (size_t index = 0; index < sizeof(rows) / sizeof(rows[0]); ++index) {
		begin();
		arm((Fault){CALL_PATH, 1, rows[index].effect, rows[index].fact});
		const Peer unknown = {.listed = 1, .path_errno = rows[index].error};
		known_peer(LISTENER, REQUESTED, unknown, unknown);
		CHECK(g_machine.calls[CALL_LSTAT] == 0 && g_machine.calls[CALL_REALPATH] == 0);
	}
}

static void a_known_process_with_a_false_file(void)
{
	static const struct { char fact; size_t field; int32_t value; } rows[] = {
		{'u', offsetof(Peer, uidmatches), 0}, {'d', offsetof(Peer, devicematches), 0},
		{'i', offsetof(Peer, inodematches), 0}, {'t', offsetof(Peer, stat_errno), ESTALE}
	};
	for (size_t index = 0; index < sizeof(rows) / sizeof(rows[0]); ++index) {
		begin();
		arm((Fault){CALL_LSTAT, 1, LIES, rows[index].fact});
		Peer physical = truth_but(rows[index].field, rows[index].value), lexical = physical;
		lexical.pathmatches = 0;
		known_peer(LISTENER, REQUESTED, lexical, physical);
	}
	begin();
	arm((Fault){CALL_LSTAT, 1, FAILS});
	const Peer absent = {.listed = 1, .pathreceived = 1, .stat_errno = FAILURE};
	Peer physical = absent;
	physical.pathmatches = 1;
	known_peer(LISTENER, REQUESTED, absent, physical);
}

/* The physical spelling is only compared under the name realpath() gives. */
static void a_known_process_without_a_physical_name(void)
{
	static const struct { Effect effect; int error; } rows[] = {{FAILS, FAILURE}, {FAILS_SILENTLY, EIO}};
	for (size_t index = 0; index < sizeof(rows) / sizeof(rows[0]); ++index) {
		begin();
		arm((Fault){CALL_REALPATH, 1, rows[index].effect});
		Peer physical = BUT(pathmatches, 0);
		physical.canonical_errno = rows[index].error;
		/* Asked under its physical name, the first look agrees where the second cannot tell. */
		known_peer(LISTENER, PHYSICAL, TRUTH, physical);
	}
	begin();
	known_peer(LISTENER, PHYSICAL, TRUTH, TRUTH);
}

static const CCase tests[] = {
		{"every failing call", every_failing_call},
		{"every silent failure", every_silent_failure},
		{"every false fact", every_false_fact},
		{"every slow call", every_slow_call},
		{"the budget", the_budget},
		{"refused requests", refused_requests},
		{"the longest walk", the_longest_walk},
		{"the descriptor table", the_descriptor_table},
		{"every stage of the search", every_stage_of_the_search},
		{"who listens", who_listens},
		{"a slow search", a_slow_search},
		{"the process list", the_process_list},
		{"refused searches", refused_searches},
		{"a known process", a_known_process},
		{"a known process refused", a_known_process_refused},
		{"a known process without a list", a_known_process_without_a_list},
		{"a known process without a path", a_known_process_without_a_path},
		{"a known process with a false file", a_known_process_with_a_false_file},
		{"a known process without a physical name", a_known_process_without_a_physical_name},
	};
RUN_CASES(tests)
