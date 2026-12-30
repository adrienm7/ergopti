/* apps/ergoptia/src/macos/launcher/Tests/CPOSIXCompatibilityTests/report_socket_test.c
 *
 * MODULE: Report Channel Identity Tests
 * DESCRIPTION:
 * The virtual keyboard's daemon reports to the application over a socket. Both
 * ends first ask the kernel who they are: which socket object a descriptor
 * holds, which signed image this process runs, which process is at the other
 * end. Each question is asked twice; every answer in turn fails, comes short or
 * changes between the two, and the module must refuse and give nothing.
 *
 * FEATURES & RATIONALE:
 * 1. Linux has none of these calls, so the test is the kernel: it answers what
 *    a table says. What a real macOS answers stays on the list of hardware checks.
 * 2. A question put to the wrong process, or about the wrong thing, fails here.
 */
#include "OwnedVHDReportSocketIdentity.h"
#include "c_cases.h"
#include <libproc.h>
#include <stdbool.h>
#include <sys/proc_info.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

/* ============================= */
/* ======= 1/ The kernel ======= */
/* ============================= */

typedef enum Call {
	CALL_NONE, CALL_FSTAT, CALL_SOCKET_FACTS, CALL_PROCESS, CALL_SIGNATURE, CALL_PEER_USER,
	CALL_PEER_PROCESS, CALL_COUNT
} Call;

/* What one question gets instead of its answer: a failure, a size, or one false fact. */
typedef enum Effect { FAILS, SIZED, LIES } Effect;
typedef struct Fault {
	Call call;
	/* The question it answers; 0 is every one. */
	int at;
	Effect effect;
	int error;
	/* The size told, for SIZED. */
	int size;
	char fact;
} Fault;

static Fault g_fault;
static int g_calls[CALL_COUNT];

static const Fault *asked(Call call)
{
	int number = ++g_calls[call];
	return g_fault.call == call && (g_fault.at == 0 || g_fault.at == number) ? &g_fault : NULL;
}

static bool lies(const Fault *fault, char fact)
{
	return fault != NULL && fault->effect == LIES && fault->fact == fact;
}

/* Sets what the kernel answers next; an older error says nothing about it. */
static void kernel(Fault fault)
{
	g_fault = fault;
	memset(g_calls, 0, sizeof(g_calls));
	ROW("call %d number %d, effect %d, error %d, size %d, fact %c", (int)fault.call, fault.at,
		(int)fault.effect, fault.error, fault.size, fault.fact ? fault.fact : '-');
	errno = ENOTTY;
}

/* Answers a question about a process or a socket: the size written, or a failure. */
static int sized(const Fault *fault, int size)
{
	if (fault == NULL || fault->effect == LIES) return size;
	errno = fault->error;
	return fault->effect == FAILS ? -1 : fault->size;
}

static int g_descriptor;
int __wrap_fstat(int descriptor, struct stat *info)
{
	const Fault *fault = asked(CALL_FSTAT);
	CHECK(descriptor == g_descriptor);
	if (fault != NULL && fault->effect == FAILS) {
		errno = fault->error;
		return -1;
	}
	*info = (struct stat){.st_mode = S_IFSOCK | 0666, .st_dev = 31, .st_ino = 32};
	if (lies(fault, 't')) info->st_mode = S_IFREG | 0666;
	if (lies(fault, 'd')) ++info->st_dev;
	if (lies(fault, 'i')) ++info->st_ino;
	return 0;
}

enum { COOKIE = 33 };
int proc_pidfdinfo(int process, int descriptor, int flavor, void *buffer, int size)
{
	const Fault *fault = asked(CALL_SOCKET_FACTS);
	CHECK(process == getpid() && descriptor == g_descriptor && flavor == PROC_PIDFDSOCKETINFO);
	CHECK(size == sizeof(struct socket_fdinfo));
	struct socket_fdinfo info = {.psi = {.soi_so = COOKIE, .soi_type = SOCK_STREAM, .soi_family = AF_UNIX}};
	if (lies(fault, 'c')) ++info.psi.soi_so;
	if (lies(fault, '0')) info.psi.soi_so = 0;
	if (lies(fault, 'y')) info.psi.soi_type = SOCK_DGRAM;
	if (lies(fault, 'f')) info.psi.soi_family = AF_INET;
	memcpy(buffer, &info, sizeof(info));
	return sized(fault, sizeof(info));
}

/* Which process the questions are about, and whether one that ended is looked for too. */
static pid_t g_process;
static uint64_t g_ended_too;
enum { SECONDS = 1700000000, MICROSECONDS = 999999 };
int proc_pidinfo(int process, int flavor, uint64_t argument, void *buffer, int size)
{
	const Fault *fault = asked(CALL_PROCESS);
	CHECK(process == g_process && flavor == PROC_PIDTBSDINFO && argument == g_ended_too);
	CHECK(size == sizeof(struct proc_bsdinfo));
	struct proc_bsdinfo info = {.pbi_status = 2, .pbi_pid = (uint32_t)process, .pbi_uid = getuid(),
		.pbi_ruid = getuid(), .pbi_start_tvsec = SECONDS, .pbi_start_tvusec = MICROSECONDS};
	if (lies(fault, 'p')) ++info.pbi_pid;
	if (lies(fault, 'z')) info.pbi_status = SZOMB;
	if (lies(fault, 'u')) ++info.pbi_uid;
	if (lies(fault, 'r')) ++info.pbi_ruid;
	if (lies(fault, 's')) ++info.pbi_start_tvsec;
	if (lies(fault, 'm')) --info.pbi_start_tvusec;
	if (lies(fault, 'M')) ++info.pbi_start_tvusec;
	memcpy(buffer, &info, sizeof(info));
	return sized(fault, sizeof(info));
}

/* xnu's own values: the module declares them itself, for the public headers do not. */
enum { STATUS_QUESTION = 0, HASH_QUESTION = 5, HASH_SIZE = 20 };
static const uint32_t VALID = 0x00000001, KILLED = 0x01000000;
int csops(pid_t process, unsigned int question, void *buffer, size_t size)
{
	const Fault *fault = asked(CALL_SIGNATURE);
	/* Process 0 is the one asking. */
	CHECK(process == 0);
	if (fault != NULL && fault->effect == FAILS) {
		errno = fault->error;
		return -1;
	}
	/* A capture asks four things: its status, its digest twice, its status again. */
	int number = (g_calls[CALL_SIGNATURE] - 1) % 4 + 1;
	CHECK(question == (number == 1 || number == 4 ? STATUS_QUESTION : HASH_QUESTION));
	if (question == STATUS_QUESTION) {
		CHECK(size == sizeof(uint32_t));
		uint32_t status = VALID | 0x00000200;
		if (lies(fault, 'v')) status &= ~VALID;
		if (lies(fault, 'k')) status |= KILLED;
		memcpy(buffer, &status, sizeof(status));
		return 0;
	}
	CHECK(size == HASH_SIZE);
	for (int index = 0; index < HASH_SIZE; ++index) ((uint8_t *)buffer)[index] = (uint8_t)(100 + index);
	if (lies(fault, 'a')) ++((uint8_t *)buffer)[0];
	if (lies(fault, 'h')) ++((uint8_t *)buffer)[HASH_SIZE - 1];
	return 0;
}

int getpeereid(int descriptor, uid_t *user, gid_t *group)
{
	const Fault *fault = asked(CALL_PEER_USER);
	CHECK(descriptor == g_descriptor);
	if (fault != NULL && fault->effect == FAILS) {
		errno = fault->error;
		return -1;
	}
	*user = getuid() + (lies(fault, 'u') ? 1 : 0);
	*group = getgid() + (lies(fault, 'g') ? 1 : 0);
	return 0;
}

int __wrap_getsockopt(int descriptor, int level, int option, void *value, socklen_t *size)
{
	const Fault *fault = asked(CALL_PEER_PROCESS);
	CHECK(descriptor == g_descriptor && level == SOL_LOCAL && option == LOCAL_PEERPID);
	CHECK(*size == sizeof(pid_t));
	if (fault != NULL && fault->effect == FAILS) {
		errno = fault->error;
		return -1;
	}
	*(pid_t *)value = g_process + (lies(fault, 'p') ? 1 : 0);
	if (fault != NULL && fault->effect == SIZED) *size = (socklen_t)fault->size;
	return 0;
}

/* ============================ */
/* ======= 2/ The tables ======= */
/* ============================ */

/* One question of a request, and what the request says when its answer is a wrong one. */
typedef struct Refusal {
	Fault fault;
	int answer;
} Refusal;

/* A request giving something: its answer, and whether what it gives is still blank. */
typedef struct Request {
	int (*ask)(void);
	bool (*blank)(void);
} Request;

/* Each refusal gives nothing: the receiver was full of something else before. */
static void every_refusal(const Request *request, const Refusal *refusals, size_t count)
{
	for (size_t index = 0; index < count; ++index) {
		kernel(refusals[index].fault);
		CHECK(request->ask() == refusals[index].answer);
		CHECK(request->blank());
	}
}
#define EVERY_REFUSAL(request, table) every_refusal(request, table, sizeof(table) / sizeof((table)[0]))

static bool zeroes(const void *bytes, size_t size)
{
	for (size_t index = 0; index < size; ++index)
		if (((const uint8_t *)bytes)[index] != 0) return false;
	return true;
}

/* An answer about a process or a socket that is not the whole one. A failure has an error,
 * and none means the thing asked about is gone; so does a part of an answer, whatever errno. */
#define NOT_WHOLE(call, at, whole) \
	{{call, at, FAILS, EACCES, 0, 0}, EACCES}, {{call, at, FAILS, 0, 0, 0}, ESTALE}, \
	{{call, at, SIZED, EACCES, 0, 0}, EACCES}, {{call, at, SIZED, 0, 0, 0}, ESTALE}, \
	{{call, at, SIZED, EACCES, 1, 0}, ESTALE}, {{call, at, SIZED, EACCES, (int)(whole) - 1, 0}, ESTALE}, \
	{{call, at, SIZED, EACCES, (int)(whole) + 1, 0}, ESTALE}

/* ================================= */
/* ======= 3/ The own socket ======= */
/* ================================= */

static struct ergopti_vhd_report_socket_identity g_socket;
static int capture_socket(void)
{
	memset(&g_socket, 0x55, sizeof(g_socket));
	return ergopti_vhd_report_socket_capture(g_descriptor, &g_socket);
}
static bool socket_is_blank(void)
{
	return zeroes(&g_socket, sizeof(g_socket));
}
static const Request SOCKET = {capture_socket, socket_is_blank};

static const Refusal SOCKET_REFUSALS[] = {
	{{CALL_FSTAT, 1, FAILS, EIO, 0, 0}, EIO}, {{CALL_FSTAT, 2, FAILS, EIO, 0, 0}, EIO},
	{{CALL_FSTAT, 1, LIES, 0, 0, 't'}, ENOTSOCK}, {{CALL_FSTAT, 2, LIES, 0, 0, 't'}, ESTALE},
	{{CALL_FSTAT, 2, LIES, 0, 0, 'd'}, ESTALE}, {{CALL_FSTAT, 2, LIES, 0, 0, 'i'}, ESTALE},
	NOT_WHOLE(CALL_SOCKET_FACTS, 1, sizeof(struct socket_fdinfo)),
	NOT_WHOLE(CALL_SOCKET_FACTS, 2, sizeof(struct socket_fdinfo)),
	/* No socket object at all, twice; or another one the second time. */
	{{CALL_SOCKET_FACTS, 0, LIES, 0, 0, '0'}, ESTALE}, {{CALL_SOCKET_FACTS, 2, LIES, 0, 0, 'c'}, ESTALE},
	{{CALL_SOCKET_FACTS, 1, LIES, 0, 0, 'f'}, ESTALE}, {{CALL_SOCKET_FACTS, 2, LIES, 0, 0, 'f'}, ESTALE},
	{{CALL_SOCKET_FACTS, 1, LIES, 0, 0, 'y'}, ESTALE}, {{CALL_SOCKET_FACTS, 2, LIES, 0, 0, 'y'}, ESTALE}
};

static void the_socket_held(void)
{
	/* Number 0 is a descriptor like the others. */
	for (g_descriptor = 0; g_descriptor < 9; g_descriptor += 8) {
		kernel((Fault){0});
		CHECK(capture_socket() == 0);
		CHECK(g_socket.cookie == COOKIE && g_socket.device == 31 && g_socket.inode == 32);
		CHECK(g_calls[CALL_FSTAT] == 2 && g_calls[CALL_SOCKET_FACTS] == 2);
	}
	EVERY_REFUSAL(&SOCKET, SOCKET_REFUSALS);
	kernel((Fault){0});
	CHECK(ergopti_vhd_report_socket_capture(-1, &g_socket) == EINVAL);
	CHECK(ergopti_vhd_report_socket_capture(g_descriptor, NULL) == EINVAL);
	CHECK(g_calls[CALL_FSTAT] == 0);
}

static void the_socket_known(void)
{
	g_descriptor = 8;
	kernel((Fault){0});
	CHECK(capture_socket() == 0);
	const struct ergopti_vhd_report_socket_identity known = g_socket;
	CHECK(ergopti_vhd_report_socket_matches(g_descriptor, &known) == 0);
	/* Each fact alone makes it another socket. */
	static const Fault OTHERS[] = {
		{CALL_SOCKET_FACTS, 0, LIES, 0, 0, 'c'}, {CALL_FSTAT, 0, LIES, 0, 0, 'd'}, {CALL_FSTAT, 0, LIES, 0, 0, 'i'}
	};
	for (size_t index = 0; index < sizeof(OTHERS) / sizeof(OTHERS[0]); ++index) {
		kernel(OTHERS[index]);
		CHECK(ergopti_vhd_report_socket_matches(g_descriptor, &known) == ESTALE);
	}
	kernel((Fault){CALL_FSTAT, 1, FAILS, EIO, 0, 0});
	CHECK(ergopti_vhd_report_socket_matches(g_descriptor, &known) == EIO);
	/* An identity that was never captured is nobody's. */
	kernel((Fault){0});
	struct ergopti_vhd_report_socket_identity never = known;
	never.cookie = 0;
	CHECK(ergopti_vhd_report_socket_matches(g_descriptor, &never) == EINVAL);
	CHECK(ergopti_vhd_report_socket_matches(g_descriptor, NULL) == EINVAL);
	CHECK(g_calls[CALL_FSTAT] == 0);
}

/* ================================ */
/* ======= 4/ The own image ======= */
/* ================================ */

static struct ergopti_vhd_report_self_image g_image;
static int capture_image(void)
{
	memset(&g_image, 0x55, sizeof(g_image));
	return ergopti_vhd_report_self_image_capture(&g_image);
}
static bool image_is_blank(void)
{
	return zeroes(&g_image, sizeof(g_image));
}
static const Request IMAGE = {capture_image, image_is_blank};

static const Refusal IMAGE_REFUSALS[] = {
	NOT_WHOLE(CALL_PROCESS, 1, sizeof(struct proc_bsdinfo)),
	NOT_WHOLE(CALL_PROCESS, 2, sizeof(struct proc_bsdinfo)),
	{{CALL_SIGNATURE, 1, FAILS, EIO, 0, 0}, EIO}, {{CALL_SIGNATURE, 2, FAILS, EIO, 0, 0}, EIO},
	{{CALL_SIGNATURE, 3, FAILS, EIO, 0, 0}, EIO}, {{CALL_SIGNATURE, 4, FAILS, EIO, 0, 0}, EIO},
	/* The kernel must hold the signature for valid, before and after. */
	{{CALL_SIGNATURE, 1, LIES, 0, 0, 'v'}, EPERM}, {{CALL_SIGNATURE, 1, LIES, 0, 0, 'k'}, EPERM},
	{{CALL_SIGNATURE, 4, LIES, 0, 0, 'v'}, EPERM}, {{CALL_SIGNATURE, 4, LIES, 0, 0, 'k'}, EPERM},
	{{CALL_SIGNATURE, 3, LIES, 0, 0, 'a'}, ESTALE}, {{CALL_SIGNATURE, 3, LIES, 0, 0, 'h'}, ESTALE},
	{{CALL_PROCESS, 1, LIES, 0, 0, 'p'}, ESTALE}, {{CALL_PROCESS, 2, LIES, 0, 0, 'p'}, ESTALE},
	{{CALL_PROCESS, 1, LIES, 0, 0, 'z'}, ESTALE}, {{CALL_PROCESS, 2, LIES, 0, 0, 'z'}, ESTALE},
	{{CALL_PROCESS, 1, LIES, 0, 0, 'u'}, ESTALE}, {{CALL_PROCESS, 2, LIES, 0, 0, 'u'}, ESTALE},
	{{CALL_PROCESS, 1, LIES, 0, 0, 'r'}, ESTALE}, {{CALL_PROCESS, 2, LIES, 0, 0, 'r'}, ESTALE},
	{{CALL_PROCESS, 2, LIES, 0, 0, 's'}, ESTALE}, {{CALL_PROCESS, 2, LIES, 0, 0, 'm'}, ESTALE},
	/* A second has no millionth microsecond. */
	{{CALL_PROCESS, 0, LIES, 0, 0, 'M'}, ESTALE}
};

static void the_image_run(void)
{
	g_process = getpid();
	kernel((Fault){0});
	CHECK(capture_image() == 0);
	CHECK(g_image.pid == getpid() && g_image.seconds == SECONDS && g_image.microseconds == MICROSECONDS);
	for (int index = 0; index < HASH_SIZE; ++index) CHECK(g_image.cdhash[index] == 100 + index);
	CHECK(g_calls[CALL_PROCESS] == 2 && g_calls[CALL_SIGNATURE] == 4);
	EVERY_REFUSAL(&IMAGE, IMAGE_REFUSALS);
	kernel((Fault){0});
	CHECK(ergopti_vhd_report_self_image_capture(NULL) == EINVAL && g_calls[CALL_PROCESS] == 0);
}

static void the_image_known(void)
{
	g_process = getpid();
	kernel((Fault){0});
	CHECK(capture_image() == 0);
	const struct ergopti_vhd_report_self_image known = g_image;
	CHECK(ergopti_vhd_report_self_image_matches(&known) == 0);
	static const Fault OTHERS[] = {{CALL_PROCESS, 0, LIES, 0, 0, 's'}, {CALL_PROCESS, 0, LIES, 0, 0, 'm'},
		{CALL_SIGNATURE, 0, LIES, 0, 0, 'a'}, {CALL_SIGNATURE, 0, LIES, 0, 0, 'h'}};
	for (size_t index = 0; index < sizeof(OTHERS) / sizeof(OTHERS[0]); ++index) {
		kernel(OTHERS[index]);
		CHECK(ergopti_vhd_report_self_image_matches(&known) == ESTALE);
	}
	kernel((Fault){CALL_SIGNATURE, 4, LIES, 0, 0, 'k'});
	CHECK(ergopti_vhd_report_self_image_matches(&known) == EPERM);
	/* The image of another process is not this one's to compare. */
	kernel((Fault){0});
	struct ergopti_vhd_report_self_image other = known;
	++other.pid;
	CHECK(ergopti_vhd_report_self_image_matches(&other) == EINVAL);
	CHECK(ergopti_vhd_report_self_image_matches(NULL) == EINVAL);
	CHECK(g_calls[CALL_PROCESS] == 0);
}

/* ================================ */
/* ======= 5/ The other end ======= */
/* ================================ */

static ergopti_vhd_report_peer_identity g_peer;
static int identify_peer(void)
{
	memset(&g_peer, 0x55, sizeof(g_peer));
	return ergopti_vhd_report_channel_peer(g_descriptor, &g_peer);
}
static bool peer_is_blank(void)
{
	return zeroes(&g_peer, sizeof(g_peer));
}
static const Request PEER = {identify_peer, peer_is_blank};

/* A process described by a part of its facts, or by none. */
#define NO_PROCESS(at) \
	{{CALL_PROCESS, at, FAILS, EACCES, 0, 0}, ESTALE}, {{CALL_PROCESS, at, SIZED, 0, 0, 0}, ESTALE}, \
	{{CALL_PROCESS, at, SIZED, 0, (int)sizeof(struct proc_bsdinfo) - 1, 0}, ESTALE}

static const Refusal PEER_REFUSALS[] = {
	{{CALL_PEER_USER, 1, FAILS, EIO, 0, 0}, EPERM}, {{CALL_PEER_PROCESS, 1, FAILS, EIO, 0, 0}, EPERM},
	{{CALL_PEER_PROCESS, 1, SIZED, 0, sizeof(pid_t) - 1, 0}, EPERM},
	NO_PROCESS(1),
	{{CALL_PROCESS, 1, LIES, 0, 0, 'p'}, ESTALE}, {{CALL_PROCESS, 1, LIES, 0, 0, 'z'}, ESTALE},
	{{CALL_PROCESS, 1, LIES, 0, 0, 'u'}, ESTALE}, {{CALL_PROCESS, 1, LIES, 0, 0, 'r'}, ESTALE},
	/* Whoever holds the other end must still be the same at the second look. */
	{{CALL_PEER_USER, 2, FAILS, EIO, 0, 0}, ESTALE}, {{CALL_PEER_PROCESS, 2, FAILS, EIO, 0, 0}, ESTALE},
	{{CALL_PEER_PROCESS, 2, SIZED, 0, sizeof(pid_t) - 1, 0}, ESTALE},
	{{CALL_PEER_PROCESS, 2, LIES, 0, 0, 'p'}, ESTALE},
	{{CALL_PEER_USER, 2, LIES, 0, 0, 'u'}, ESTALE}, {{CALL_PEER_USER, 2, LIES, 0, 0, 'g'}, ESTALE},
	NO_PROCESS(2),
	{{CALL_PROCESS, 2, LIES, 0, 0, 'p'}, ESTALE}, {{CALL_PROCESS, 2, LIES, 0, 0, 'z'}, ESTALE},
	{{CALL_PROCESS, 2, LIES, 0, 0, 'u'}, ESTALE}, {{CALL_PROCESS, 2, LIES, 0, 0, 'r'}, ESTALE},
	{{CALL_PROCESS, 2, LIES, 0, 0, 's'}, ESTALE}, {{CALL_PROCESS, 2, LIES, 0, 0, 'm'}, ESTALE}
};

static void the_other_end(void)
{
	/* One that ended is looked for too, to be refused as such. */
	g_ended_too = 1;
	/* The first process that is not the system's own is number 2. */
	for (g_process = 2; g_process < 5000; g_process += 4000) {
		g_descriptor = g_process == 2 ? 0 : 8;
		kernel((Fault){0});
		CHECK(identify_peer() == 0);
		CHECK(g_peer.pid == g_process && g_peer.uid == getuid());
		CHECK(g_peer.start_seconds == SECONDS && g_peer.start_microseconds == MICROSECONDS);
		CHECK(g_calls[CALL_PEER_USER] == 2 && g_calls[CALL_PEER_PROCESS] == 2 && g_calls[CALL_PROCESS] == 2);
	}
	EVERY_REFUSAL(&PEER, PEER_REFUSALS);
	for (g_process = -1; g_process <= 1; ++g_process) {
		kernel((Fault){0});
		ROW("process %d", (int)g_process);
		CHECK(identify_peer() == EPERM && peer_is_blank() && g_calls[CALL_PROCESS] == 0);
	}
	kernel((Fault){0});
	CHECK(ergopti_vhd_report_channel_peer(-1, &g_peer) == EINVAL);
	CHECK(ergopti_vhd_report_channel_peer(g_descriptor, NULL) == EINVAL);
	CHECK(g_calls[CALL_PEER_USER] == 0);
}

static const CCase tests[] = {
		{"the socket held", the_socket_held},
		{"the socket known", the_socket_known},
		{"the image run", the_image_run},
		{"the image known", the_image_known},
		{"the other end", the_other_end}
	};

RUN_CASES(tests)
