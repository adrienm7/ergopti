// apps/ergoptia/src/windows/tests/unit/platform/native/pac_worker_test.c

/*
 * MODULE: Proxy Script Worker Tests
 * DESCRIPTION:
 * ergopti_network_pac.c is the program that runs a company's proxy script: it
 * reads one request from its standard input and writes one frame to its standard
 * output. Its main() runs here on streams, a clock, a memory and a network
 * library the test holds, with the interpreter replaced by a chosen receipt.
 *
 * FEATURES & RATIONALE:
 * 1. Every length of the request is tried at, below and above its limit, every
 *    byte of it is missing once, and every call of the program fails once.
 * 2. The script, the address and the answer are private: a block given back
 *    without having been erased, or never given back, is a failure.
 * 3. The frame is compared byte by byte with what the Windows driver reads.
 */
#define WIN32_LEAN_AND_MEAN
#include <winsock2.h>
#include <windows.h>
#include <fcntl.h>
#include <io.h>
#include <limits.h>
#include <stdarg.h>
#include <stdint.h>
#include "c_cases.h"
#include "ergopti_network_pac_platform.h"

#define NOW 0x0102030405060708ull
#define SCRIPT_LIMIT 1048576u
#define TEXT_LIMIT 65536u
#define FRAME 44

/* ======================================== */
/* ======= 1/ What stands around it ======= */
/* ======================================== */

/* A block the program holds: what it asked for, then bytes it must not touch. */
#define GUARD 16
typedef struct Block { unsigned char *bytes; size_t size; } Block;

static struct {
	/* The request, and where its reading stands. */
	unsigned char request[1400000];
	size_t sent, read;
	int broken_input;
	/* What was written. */
	unsigned char written[200000];
	size_t length, room;
	int flushes, flush_fails;
	/* The binary mode of each stream. */
	int modes[2], mode_answers[2];
	/* The clock: each reading, the last one repeated. */
	uint64_t clock[2];
	int readings;
	/* The memory. */
	Block blocks[8];
	int asked, given_back, refused_block;
	/* The network library. */
	int start_error, cleanup_fails, starts, cleanups;
	WORD version_asked, version_given;
	/* The interpreter. */
	ergopti_pac_receipt receipt;
	int runs;
	const char *answer;
	uint64_t deadline;
	const char *script, *url, *host;
	size_t script_bytes, url_bytes, host_bytes;
} world;

static size_t fake_fread(void *into, size_t size, size_t count, FILE *stream)
{
	size_t left = world.sent - world.read, bytes = size * count;
	CHECK(stream == stdin && world.modes[0] == 1);
	if (bytes > left) bytes = left;
	memcpy(into, world.request + world.read, bytes);
	world.read += bytes;
	return bytes / size;
}

static int fake_fgetc(FILE *stream)
{
	CHECK(stream == stdin);
	return world.read < world.sent ? world.request[world.read++] : EOF;
}

static int fake_ferror(FILE *stream)
{
	CHECK(stream == stdin);
	return world.broken_input;
}

static size_t fake_fwrite(const void *from, size_t size, size_t count, FILE *stream)
{
	size_t bytes = size * count;
	CHECK(stream == stdout && world.modes[1] == 1);
	if (bytes > world.room - world.length) bytes = world.room - world.length;
	memcpy(world.written + world.length, from, bytes);
	world.length += bytes;
	return bytes / size;
}

static int fake_fflush(FILE *stream)
{
	CHECK(stream == stdout);
	world.flushes++;
	return world.flush_fails ? EOF : 0;
}

static int fake_printf(const char *format, ...)
{
	va_list rest;
	int length;
	va_start(rest, format);
	length = vsnprintf((char *)world.written + world.length, sizeof(world.written) - world.length, format, rest);
	va_end(rest);
	world.length += (size_t)length;
	return length;
}

static int fake_setmode(int descriptor, int mode)
{
	CHECK(descriptor == 0 || descriptor == 1);
	CHECK(mode == _O_BINARY);
	world.modes[descriptor]++;
	return world.mode_answers[descriptor];
}

static ULONGLONG fake_tick(void)
{
	return world.clock[world.readings++ == 0 ? 0 : 1];
}

static void *fake_malloc(size_t bytes)
{
	Block *block = &world.blocks[world.asked];
	CHECK(world.asked < 8);
	if (++world.asked == world.refused_block) return NULL;
	block->size = bytes;
	block->bytes = malloc(bytes + GUARD);
	CHECK(block->bytes != NULL);
	memset(block->bytes, 0x5a, bytes + GUARD);
	return block->bytes;
}

static void *fake_calloc(size_t count, size_t size)
{
	void *bytes = fake_malloc(count * size);
	if (bytes != NULL) memset(bytes, 0, count * size);
	return bytes;
}

static void fake_free(void *bytes)
{
	size_t index;
	int which = 0;
	while (which < world.asked && world.blocks[which].bytes != bytes) which++;
	CHECK(bytes != NULL && which < world.asked);
	for (index = 0; index < world.blocks[which].size; index++) CHECK(world.blocks[which].bytes[index] == 0);
	for (index = 0; index < GUARD; index++) CHECK(world.blocks[which].bytes[world.blocks[which].size + index] == 0x5a);
	world.blocks[which].bytes = NULL;
	world.given_back++;
	free(bytes);
}

static void fake_erase(void *bytes, size_t length)
{
	memset(bytes, 0, length);
}

static int WSAAPI fake_startup(WORD version, WSADATA *data)
{
	world.starts++;
	world.version_asked = version;
	if (world.start_error == 0) data->wVersion = world.version_given;
	return world.start_error;
}

static int WSAAPI fake_cleanup(void)
{
	world.cleanups++;
	return world.cleanup_fails ? SOCKET_ERROR : 0;
}

static int WSAAPI fake_last_error(void)
{
	return WSANOTINITIALISED;
}

/* The platform and the interpreter are other files: here they only say what they are given. */
static uint64_t marked_tick(void *owner)
{
	(void)owner;
	return 0;
}
static const ergopti_pac_limits *owned_limits;

ergopti_pac_platform ergopti_windows_pac_platform(ergopti_windows_pac_owner *owner)
{
	ergopti_pac_platform platform = {owner, marked_tick, NULL, NULL, NULL};
	owned_limits = owner->limits;
	return platform;
}

static const char *expected_helpers;
static size_t expected_helper_bytes;

ergopti_pac_receipt ergopti_pac_execute(const ergopti_pac_platform *platform,
	const ergopti_pac_limits *limits, const char *helpers, size_t helper_bytes,
	const char *script, size_t script_bytes, const char *url, size_t url_bytes,
	const char *host, size_t host_bytes, char *output, size_t output_capacity)
{
	world.runs++;
	world.deadline = limits->deadline_tick;
	CHECK(world.starts == 1 && world.cleanups == 0);
	CHECK(platform->tick == marked_tick && owned_limits == limits);
	CHECK(limits->max_heap_bytes == 67108864u && limits->max_script_bytes == SCRIPT_LIMIT);
	CHECK(limits->max_input_bytes == TEXT_LIMIT && limits->max_output_bytes == TEXT_LIMIT);
	CHECK(limits->max_native_queries == 128);
	CHECK(helpers == expected_helpers && helper_bytes == expected_helper_bytes);
	CHECK(output_capacity == TEXT_LIMIT + 1);
	CHECK(script_bytes == world.script_bytes && memcmp(script, world.script, script_bytes) == 0 && script[script_bytes] == 0);
	CHECK(url_bytes == world.url_bytes && memcmp(url, world.url, url_bytes) == 0 && url[url_bytes] == 0);
	CHECK(host_bytes == world.host_bytes && memcmp(host, world.host, host_bytes) == 0 && host[host_bytes] == 0);
	if (world.answer != NULL) memcpy(output, world.answer, strlen(world.answer));
	return world.receipt;
}

#define main worker_main
#undef SecureZeroMemory
#define SecureZeroMemory fake_erase
#define fread fake_fread
#define fgetc fake_fgetc
#undef ferror
#define ferror fake_ferror
#define fwrite fake_fwrite
#define fflush fake_fflush
#define printf fake_printf
#define _setmode fake_setmode
#define GetTickCount64 fake_tick
#define malloc fake_malloc
#define calloc fake_calloc
#define free fake_free
#define WSAStartup fake_startup
#define WSACleanup fake_cleanup
#define WSAGetLastError fake_last_error
#include "ergopti_network_pac.c"
#undef main
#undef fread
#undef fgetc
#undef ferror
#undef fwrite
#undef fflush
#undef printf
#undef malloc
#undef calloc
#undef free

/* ============================ */
/* ======= 2/ A request ======= */
/* ============================ */

static void put(size_t at, uint64_t value, int bytes)
{
	int index;
	for (index = 0; index < bytes; index++) world.request[at + index] = (unsigned char)(value >> (8 * index));
}

/* Writes a request; its texts are those the interpreter must be given. */
static void ask(const char *script, size_t script_bytes, const char *url, size_t url_bytes, const char *host, size_t host_bytes)
{
	memcpy(world.request, "ERGOPAC1", 8);
	put(8, NOW + 10000, 8);
	put(16, script_bytes, 4);
	put(20, url_bytes, 4);
	put(24, host_bytes, 4);
	memcpy(world.request + 28, script, script_bytes);
	memcpy(world.request + 28 + script_bytes, url, url_bytes);
	memcpy(world.request + 28 + script_bytes + url_bytes, host, host_bytes);
	world.sent = 28 + script_bytes + url_bytes + host_bytes;
	world.script = script; world.script_bytes = script_bytes;
	world.url = url; world.url_bytes = url_bytes;
	world.host = host; world.host_bytes = host_bytes;
}

static const char ANSWER[] = "PROXY a.invalid:1";

/* A new world where everything works: the script answers ANSWER. */
static void begin(void)
{
	memset(&world, 0, sizeof(world));
	world.room = sizeof(world.written);
	world.mode_answers[0] = world.mode_answers[1] = _O_TEXT;
	world.clock[0] = world.clock[1] = NOW;
	world.version_given = 0x0202;
	world.answer = ANSWER;
	world.receipt = (ergopti_pac_receipt){ERGOPTI_PAC_OK, 0, ERGOPTI_PAC_ERROR_NONE, sizeof(ANSWER) - 1, 4096, 0, 3};
	expected_helpers = (const char *)ergopti_pac_helpers;
	expected_helper_bytes = sizeof(ergopti_pac_helpers);
	ask("script", 6, "url", 3, "host", 4);
}

/* What an earlier call leaves on the stack is not zero. */
static void __attribute__((noinline)) dirty_stack(void)
{
	volatile unsigned char left[65536];
	size_t index;
	for (index = 0; index < sizeof(left); index++) left[index] = 0xcc;
}

/* Runs the program without an argument; whatever happens, its private texts are erased and given back. */
static int run(void)
{
	char name[] = "ergopti_network_pac";
	char *arguments[] = {name, NULL, NULL};
	int status, held = 0, index;
	dirty_stack();
	status = worker_main(1, arguments);
	for (index = 0; index < world.asked; index++) held += world.blocks[index].bytes != NULL;
	CHECK(held == 0);
	CHECK(world.cleanups == (world.starts == 1 && world.start_error == 0 ? 1 : 0));
	return status;
}

/* A request refused before it reaches anything: no answer, no network, no script. */
static void refused(void)
{
	CHECK(run() == 2);
	CHECK(world.length == 0 && world.starts == 0 && world.runs == 0);
}

/* Refused by its header alone: nothing was kept of it. */
static void refused_at_once(void)
{
	refused();
	CHECK(world.asked == 0 && world.read <= 28);
}

static uint64_t field(size_t at, int bytes)
{
	uint64_t value = 0;
	int index;
	for (index = 0; index < bytes; index++) value |= (uint64_t)world.written[at + index] << (8 * index);
	return value;
}

/* The frame of a refusal: its reason, and no answer behind it. */
static void framed(uint32_t status, uint32_t error, uint32_t domain)
{
	CHECK(world.length == FRAME && memcmp(world.written, "ERGOPAC3", 8) == 0);
	CHECK(field(8, 4) == status && field(12, 4) == error && field(16, 4) == 0 && field(40, 4) == domain);
	CHECK(world.flushes == 1);
}

static void answered(void)
{
	CHECK(run() == 0);
	CHECK(world.runs == 1 && world.asked == 4 && world.read == world.sent);
	CHECK(world.length == FRAME + sizeof(ANSWER) - 1);
	CHECK(field(8, 4) == 0 && field(16, 4) == sizeof(ANSWER) - 1);
	CHECK(memcmp(world.written + FRAME, ANSWER, sizeof(ANSWER) - 1) == 0);
}

/* ================================ */
/* ======= 3/ The arguments ======= */
/* ================================ */

static void the_identity(void)
{
	char name[] = "worker", identity[] = "--identity", other[] = "--other";
	char *arguments[] = {name, identity, NULL, NULL};
	static const char SAID[] = "{\"schema_version\":1,\"duktape_version\":20700,\"source_fingerprint\":\"";
	begin();
	CHECK(worker_main(2, arguments) == 0);
	CHECK(world.flushes == 1 && world.read == 0);
	CHECK(world.length == sizeof(SAID) - 1 + 64 + 3);
	CHECK(memcmp(world.written, SAID, sizeof(SAID) - 1) == 0);
	CHECK(memcmp(world.written + sizeof(SAID) - 1 + 64, "\"}\n", 3) == 0);
	begin();
	world.flush_fails = 1;
	CHECK(worker_main(2, arguments) == 2);
	/* Any other argument could hold a private address: the program takes none. */
	begin();
	arguments[1] = other;
	CHECK(worker_main(2, arguments) == 2 && world.length == 0 && world.read == 0);
	begin();
	arguments[1] = identity;
	arguments[2] = other;
	CHECK(worker_main(3, arguments) == 2 && world.length == 0 && world.read == 0);
}

static void the_binary_streams(void)
{
	int stream;
	for (stream = 0; stream < 2; stream++) {
		ROW("stream %d", stream);
		begin();
		world.mode_answers[stream] = -1;
		CHECK(run() == 2 && world.read == 0 && world.length == 0);
	}
	ROW("a stream whose old mode is zero");
	begin();
	world.mode_answers[0] = world.mode_answers[1] = 0;
	answered();
	CHECK(world.modes[0] == 1 && world.modes[1] == 1);
}

/* ============================= */
/* ======= 4/ The bounds ======= */
/* ============================= */

static void a_whole_request(void)
{
	begin();
	answered();
	CHECK(world.version_asked == 0x0202);
	CHECK(world.flushes == 1);
}

/* The script, the address and the host are passed on whole, whatever their bytes. */
static void lengths_of_several_bytes(void)
{
	static char script[0x010203], url[0x0102], host[0x0304];
	size_t index;
	for (index = 0; index < sizeof(script); index++) script[index] = (char)(index * 7 + 1);
	for (index = 0; index < sizeof(url); index++) url[index] = (char)(index * 5 + 2);
	for (index = 0; index < sizeof(host); index++) host[index] = (char)(index * 3 + 3);
	begin();
	ask(script, sizeof(script), url, sizeof(url), host, sizeof(host));
	answered();
	CHECK(world.blocks[0].size == sizeof(script) + 1 && world.blocks[1].size == sizeof(url) + 1);
	CHECK(world.blocks[2].size == sizeof(host) + 1 && world.blocks[3].size == TEXT_LIMIT + 1);
}

static void each_length_at_its_limit(void)
{
	static char widest[SCRIPT_LIMIT + 1];
	static const struct { size_t script, url, host; int admitted; } rows[] = {
		{1, 1, 1, 1}, {SCRIPT_LIMIT, 3, 4, 1}, {6, TEXT_LIMIT, 4, 1}, {6, 3, TEXT_LIMIT, 1},
		{0, 3, 4, 0}, {6, 0, 4, 0}, {6, 3, 0, 0},
		{SCRIPT_LIMIT + 1, 3, 4, 0}, {6, TEXT_LIMIT + 1, 4, 0}, {6, 3, TEXT_LIMIT + 1, 0}
	};
	size_t row;
	memset(widest, 'w', sizeof(widest));
	for (row = 0; row < sizeof(rows) / sizeof(rows[0]); row++) {
		ROW("length %d", (int)row);
		begin();
		ask(widest, rows[row].script, widest, rows[row].url, widest, rows[row].host);
		if (rows[row].admitted) answered();
		else refused_at_once();
	}
	/* A length is not cut to what the program can count. */
	for (row = 16; row <= 24; row += 4) {
		ROW("largest length at %d", (int)row);
		begin();
		put(row, 0xffffffffu, 4);
		refused_at_once();
	}
}

/* A request cut anywhere is no request, and one byte more than announced is another one. */
static void every_cut_request(void)
{
	size_t sent, whole = 28 + 6 + 3 + 4;
	for (sent = 0; sent < whole; sent++) {
		ROW("cut after %d bytes", (int)sent);
		begin();
		world.sent = sent;
		if (sent < 28) refused_at_once();
		else refused();
	}
	ROW("one byte too many");
	begin();
	world.request[world.sent++] = 0;
	refused();
	ROW("a stream that breaks");
	begin();
	world.broken_input = 1;
	refused();
}

static void every_wrong_mark(void)
{
	size_t at;
	for (at = 0; at < 8; at++) {
		ROW("mark %d", (int)at);
		begin();
		world.request[at] ^= 1;
		refused_at_once();
	}
	ROW("no mark at all");
	begin();
	memset(world.request, 0, 8);
	refused_at_once();
}

/* The deadline is the driver's: not passed yet, and no further than one lookup may last. */
static void the_deadline_asked(void)
{
	static const struct { int64_t from_now; int admitted; } rows[] = {
		{-10001, 0}, {-1, 0}, {0, 0}, {1, 1}, {10000, 1}, {10001, 0}, {0x7000000000000000, 0}
	};
	size_t row;
	for (row = 0; row < sizeof(rows) / sizeof(rows[0]); row++) {
		ROW("deadline %d", (int)row);
		begin();
		put(8, NOW + (uint64_t)rows[row].from_now, 8);
		if (rows[row].admitted) {
			answered();
			CHECK(world.deadline == NOW + (uint64_t)rows[row].from_now);
		} else refused_at_once();
	}
	ROW("a deadline before any clock");
	begin();
	put(8, 0, 8);
	refused_at_once();
}

/* ============================= */
/* ======= 5/ The faults ======= */
/* ============================= */

static void every_refused_block(void)
{
	int block;
	for (block = 1; block <= 4; block++) {
		ROW("block %d", block);
		begin();
		world.refused_block = block;
		refused();
	}
	/* Without room for the script, what follows is not read as if it were the rest. */
	ROW("a script that was never sent");
	begin();
	world.refused_block = 1;
	memmove(world.request + 28, world.request + 28 + 6, 3 + 4);
	world.sent -= 6;
	refused();
}

static void a_network_library_that_fails(void)
{
	ROW("no library");
	begin();
	world.start_error = WSASYSNOTREADY;
	CHECK(run() == 0);
	framed(ERGOPTI_PAC_NATIVE_REFUSED, 10091, ERGOPTI_PAC_ERROR_WINSOCK);
	CHECK(field(20, 8) == 0 && field(28, 8) == 0 && field(36, 4) == 0 && world.runs == 0);
	ROW("another version");
	begin();
	world.version_given = 0x0102;
	CHECK(run() == 0);
	framed(ERGOPTI_PAC_NATIVE_REFUSED, 0, ERGOPTI_PAC_ERROR_NONE);
	CHECK(field(20, 8) == 0 && field(28, 8) == 0 && field(36, 4) == 0 && world.runs == 0);
	ROW("a library that does not close");
	begin();
	world.cleanup_fails = 1;
	CHECK(run() == 0);
	framed(ERGOPTI_PAC_NATIVE_REFUSED, WSANOTINITIALISED, ERGOPTI_PAC_ERROR_WINSOCK);
}

static void an_output_that_fails(void)
{
	size_t room;
	/* The frame alone, then the answer behind it, each cut before its last byte. */
	for (room = FRAME - 1; room < FRAME + sizeof(ANSWER) - 1; room++) {
		ROW("room for %d bytes", (int)room);
		begin();
		world.room = room;
		CHECK(run() == 2);
		CHECK(world.length == room && world.flushes == 0);
	}
	ROW("a flush that fails");
	begin();
	world.flush_fails = 1;
	CHECK(run() == 2);
}

/* ============================ */
/* ======= 6/ The frame ======= */
/* ============================ */

static void every_byte_of_the_frame(void)
{
	static const unsigned char expected[FRAME] = {
		'E', 'R', 'G', 'O', 'P', 'A', 'C', '3', 5, 0, 0, 0, 0x14, 0x13, 0x12, 0x11, 0, 0, 0, 0,
		0x28, 0x27, 0x26, 0x25, 0x24, 0x23, 0x22, 0x21, 0, 0, 0, 0, 0, 0, 0, 0,
		0x34, 0x33, 0x32, 0x31, 3, 0, 0, 0
	};
	begin();
	world.receipt = (ergopti_pac_receipt){ERGOPTI_PAC_NATIVE_REFUSED, 0x11121314, ERGOPTI_PAC_ERROR_POSIX, 0,
		0x2122232425262728ull, 0, 0x31323334};
	CHECK(run() == 0);
	CHECK(world.length == FRAME && memcmp(world.written, expected, FRAME) == 0);
}

/* Whatever the interpreter says beside a refusal, no answer leaves with it. */
static void every_refusal_of_the_script(void)
{
	uint32_t status;
	for (status = 1; status <= 6; status++) {
		ROW("status %d", (int)status);
		begin();
		world.receipt.status = (ergopti_pac_status)status;
		CHECK(run() == 0);
		framed(status, 0, 0);
		CHECK(field(20, 8) == 4096 && field(36, 4) == 3);
	}
}

static void the_length_of_the_answer(void)
{
	begin();
	world.receipt.output_bytes = 1;
	CHECK(run() == 0);
	CHECK(world.length == FRAME + 1 && world.written[FRAME] == 'P' && field(16, 4) == 1);
	begin();
	world.receipt.output_bytes = 0;
	CHECK(run() == 0);
	framed(ERGOPTI_PAC_OK, 0, 0);
}

/* Memory the interpreter kept, or a deadline passed meanwhile, refuses an answer already there. */
static void an_answer_refused_at_the_end(void)
{
	static const struct { uint64_t kept, late; int cleanup_fails; uint32_t status; } rows[] = {
		{1, 0, 0, ERGOPTI_PAC_MEMORY_REFUSED}, {0x2122232425262728ull, 0, 0, ERGOPTI_PAC_MEMORY_REFUSED},
		{0, 10000, 0, ERGOPTI_PAC_BUDGET_EXPIRED}, {0, 10001, 0, ERGOPTI_PAC_BUDGET_EXPIRED},
		{7, 10000, 0, ERGOPTI_PAC_BUDGET_EXPIRED}, {7, 0, 1, ERGOPTI_PAC_MEMORY_REFUSED}
	};
	size_t row;
	for (row = 0; row < sizeof(rows) / sizeof(rows[0]); row++) {
		ROW("end %d", (int)row);
		begin();
		world.receipt.retained_heap_bytes = rows[row].kept;
		world.clock[1] = NOW + rows[row].late;
		world.cleanup_fails = rows[row].cleanup_fails;
		CHECK(run() == 0);
		framed(rows[row].status, rows[row].cleanup_fails ? WSANOTINITIALISED : 0, rows[row].cleanup_fails ? 2 : 0);
		CHECK(field(28, 8) == rows[row].kept);
	}
	ROW("one tick before the deadline");
	begin();
	world.clock[1] = NOW + 9999;
	answered();
}

/* ============================ */
/* ======= 7/ The parts ======= */
/* ============================ */

static void numbers_of_a_frame(void)
{
	static const unsigned char bytes[] = {0x81, 0x92, 0xa3, 0xb4, 0xc5, 0xd6, 0xe7, 0xf8};
	unsigned char room[10];
	CHECK(read32(bytes) == 0xb4a39281u);
	CHECK(read64(bytes) == 0xf8e7d6c5b4a39281ull);
	memset(room, 0x5a, sizeof(room));
	write32(room, 0xb4a39281u);
	CHECK(memcmp(room, bytes, 4) == 0 && room[4] == 0x5a);
	memset(room, 0x5a, sizeof(room));
	write64(room, 0xf8e7d6c5b4a39281ull);
	CHECK(memcmp(room, bytes, 8) == 0 && room[8] == 0x5a);
}

static void texts_that_cannot_be(void)
{
	begin();
	world.modes[0] = 1;
	CHECK(read_owned_bytes(0) == NULL && read_owned_bytes(SIZE_MAX) == NULL);
	CHECK(world.asked == 0 && world.read == 0);
	release_owned_bytes(NULL, 5);
	CHECK(world.given_back == 0);
}

static const CCase tests[] = {
		{"the identity", the_identity},
		{"the binary streams", the_binary_streams},
		{"a whole request", a_whole_request},
		{"lengths of several bytes", lengths_of_several_bytes},
		{"each length at its limit", each_length_at_its_limit},
		{"every cut request", every_cut_request},
		{"every wrong mark", every_wrong_mark},
		{"the deadline asked", the_deadline_asked},
		{"every refused block", every_refused_block},
		{"a network library that fails", a_network_library_that_fails},
		{"an output that fails", an_output_that_fails},
		{"every byte of the frame", every_byte_of_the_frame},
		{"every refusal of the script", every_refusal_of_the_script},
		{"the length of the answer", the_length_of_the_answer},
		{"an answer refused at the end", an_answer_refused_at_the_end},
		{"numbers of a frame", numbers_of_a_frame},
		{"texts that cannot be", texts_that_cannot_be}
	};
RUN_CASES(tests)
