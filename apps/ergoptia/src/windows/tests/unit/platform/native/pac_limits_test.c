// apps/ergoptia/src/windows/tests/unit/platform/native/pac_limits_test.c

/*
 * MODULE: Bounds of the Proxy Script Runtime Tests
 * DESCRIPTION:
 * A company's proxy script comes from outside: pac_runtime.c runs it in a real
 * Duktape and promises that it never passes its bounds of memory, time, queries
 * and text, and that a refusal says which bound it was and publishes no answer.
 * Every bound is tried at, below and above its limit, and every service the
 * runtime asks (memory, clock, network ports) fails, lies or comes late.
 *
 * FEATURES & RATIONALE:
 * 1. The interpreter is the real one and the ports are the test's. The linker
 *    puts a door (--wrap) before the calls the runtime makes to the system and to
 *    the interpreter: the test meets the memory functions as the interpreter does.
 * 2. What the script itself can see of a refusal is read from its global « seen »
 *    just before its heap goes away: nothing else leaves a refused script.
 */
#define _GNU_SOURCE
#include "pac_runtime.h"
#include "c_cases.h"
#include "duktape.h"
#include <signal.h>
#include <sys/wait.h>
#include <unistd.h>

/* What the runtime keeps before each block, on a 64-bit host. */
#define HEADER ((size_t)16)
#define HEAP ((size_t)2097152)
#define WIDEST 64
#define LATE 1000
#define UNTOUCHED '#'

/* ================================== */
/* ======= 1/ Doors and ports ======= */
/* ================================== */

static struct {
	/* The clock, and what makes it late. */
	uint64_t now;
	int late_at_tick, ticks, late_in_port, late_entering_port, late_reading_answer, back_after_refusal;
	/* The answer of the next port calls. */
	int result, silent;
	const char *text;
	size_t fill;
	int32_t code;
	int domain;
	/* What the ports were given. */
	char asked[2000];
	int calls;
	size_t capacity, buffer;
	/* The memory of the system. */
	int refuse_memory;
	size_t memory_asked;
	/* The interpreter. */
	void (*visitor)(void *owner);
	int created, no_heap;
	duk_alloc_function allocate;
	duk_realloc_function resize;
	duk_free_function release;
	duk_fatal_function fatal;
	size_t tight;
	char seen[200];
} world;
static ergopti_pac_limits limits;
static ergopti_pac_platform platform;
static char output[WIDEST + 200];

void *__real_malloc(size_t bytes);
void *__wrap_malloc(size_t bytes)
{
	world.memory_asked = bytes;
	/* No machine has this much: the sanitizer would end the program instead of refusing. */
	if (world.refuse_memory || bytes > SIZE_MAX / 2) return NULL;
	return __real_malloc(bytes);
}

void *__real_realloc(void *block, size_t bytes);
void *__wrap_realloc(void *block, size_t bytes)
{
	world.memory_asked = bytes;
	if (world.refuse_memory || bytes > SIZE_MAX / 2) return NULL;
	return __real_realloc(block, bytes);
}

/* The same end and the same status, but what the build counted of the run (its coverage) is kept. */
void __wrap__Exit(int status)
{
	exit(status);
}

duk_context *__real_duk_create_heap(duk_alloc_function allocate, duk_realloc_function resize,
	duk_free_function release, void *owner, duk_fatal_function fatal);
duk_context *__wrap_duk_create_heap(duk_alloc_function allocate, duk_realloc_function resize,
	duk_free_function release, void *owner, duk_fatal_function fatal)
{
	world.created++;
	world.allocate = allocate; world.resize = resize; world.release = release;
	world.fatal = fatal;
	if (world.visitor != NULL) world.visitor(owner);
	if (world.no_heap) return NULL;
	duk_context *context = __real_duk_create_heap(allocate, resize, release, owner, fatal);
	/* The interpreter cannot refuse while it builds itself: memory gets short after that. */
	if (world.tight) limits.max_heap_bytes = world.tight;
	return context;
}

void __real_duk_destroy_heap(duk_context *context);
void __wrap_duk_destroy_heap(duk_context *context)
{
	/* A heap this full has no room left for the question. */
	if (world.tight) { __real_duk_destroy_heap(context); return; }
	duk_get_global_string(context, "seen");
	snprintf(world.seen, sizeof(world.seen), "%s", duk_is_string(context, -1) ? duk_get_string(context, -1) : "");
	__real_duk_destroy_heap(context);
}

/* The first thing a port does: time may have passed since the script called it. */
duk_int_t __real_duk_get_current_magic(duk_context *context);
duk_int_t __wrap_duk_get_current_magic(duk_context *context)
{
	if (world.late_entering_port) world.now = LATE;
	return __real_duk_get_current_magic(context);
}

/* The interpreter does not promise that a new buffer is empty. */
void *__real_duk_push_buffer_raw(duk_context *context, duk_size_t bytes, duk_small_uint_t flags);
void *__wrap_duk_push_buffer_raw(duk_context *context, duk_size_t bytes, duk_small_uint_t flags)
{
	void *buffer = __real_duk_push_buffer_raw(context, bytes, flags);
	world.buffer = bytes;
	memset(buffer, 'z', bytes);
	return buffer;
}

const char *__real_duk_get_lstring(duk_context *context, duk_idx_t index, duk_size_t *bytes);
const char *__wrap_duk_get_lstring(duk_context *context, duk_idx_t index, duk_size_t *bytes)
{
	if (world.late_reading_answer) world.now = LATE;
	return __real_duk_get_lstring(context, index, bytes);
}

static uint64_t tick(void *owner)
{
	uint64_t now;
	CHECK(owner == &world);
	if (++world.ticks == world.late_at_tick) world.now = LATE;
	now = world.now;
	if (now == LATE && world.back_after_refusal) world.now = 0;
	return now;
}

/* What each port does: it notes its question, then answers what the case chose. */
static int answer(char *text, size_t capacity, ergopti_pac_native_error *error)
{
	size_t index;
	CHECK(world.now < limits.deadline_tick);
	CHECK(error->code == 0 && error->domain == ERGOPTI_PAC_ERROR_NONE);
	for (index = 0; index < capacity; index++) CHECK(text[index] == 0);
	world.calls++;
	world.capacity = capacity;
	if (world.late_in_port) world.now = LATE;
	if (world.silent) return world.result;
	error->code = world.code;
	error->domain = (ergopti_pac_error_domain)world.domain;
	if (world.fill > 0) memset(text, 'f', world.fill);
	else if (world.text != NULL) strcpy(text, world.text);
	return world.result;
}

static void note(const char *port, const char *argument, int extended)
{
	size_t used = strlen(world.asked);
	snprintf(world.asked + used, sizeof(world.asked) - used, "%s(%s,%d) ", port, argument, extended);
}

static int dns(void *owner, const char *host, int extended, char *text, size_t capacity, ergopti_pac_native_error *error)
{
	CHECK(owner == &world);
	note("dns", host, extended);
	return answer(text, capacity, error);
}

static int local(void *owner, int extended, char *text, size_t capacity, ergopti_pac_native_error *error)
{
	CHECK(owner == &world);
	note("local", "", extended);
	return answer(text, capacity, error);
}

static int sort(void *owner, const char *addresses, char *text, size_t capacity, ergopti_pac_native_error *error)
{
	CHECK(owner == &world);
	note("sort", addresses, 0);
	return answer(text, capacity, error);
}

/* A new world, where everything works, in time. */
static void begin(void)
{
	memset(&world, 0, sizeof(world));
	world.result = 1;
	world.text = "192.0.2.9";
	platform = (ergopti_pac_platform){&world, tick, dns, local, sort};
	limits = (ergopti_pac_limits){100, HEAP, 4096, 40, WIDEST, 8};
	memset(output, UNTOUCHED, sizeof(output));
}

static const char *const NO_HELPERS = ";";
static const char *const URL = "https://a.invalid/";
static const char *const HOST = "a.invalid";

/* The sanitizer would give each call a clean stack of its own; the shipped program has none. */
const char *__asan_default_options(void)
{
	return "detect_stack_use_after_return=0";
}

/* What an earlier call leaves on the stack is not zero. */
static void __attribute__((noinline)) dirty_stack(void)
{
	volatile unsigned char left[16384];
	size_t index;
	for (index = 0; index < sizeof(left); index++) left[index] = 0xcc;
}

static ergopti_pac_receipt execute(const char *helpers, const char *script)
{
	size_t helper_bytes = strlen(helpers), script_bytes = strlen(script), url_bytes = strlen(URL), host_bytes = strlen(HOST);
	dirty_stack();
	return ergopti_pac_execute(&platform, &limits, helpers, helper_bytes, script, script_bytes,
		URL, url_bytes, HOST, host_bytes, output, limits.max_output_bytes + 1);
}

/* Runs a body of FindProxyForURL; whatever comes out, the heap is given back and stayed in its bound. */
static ergopti_pac_receipt run(const char *body)
{
	char script[1000];
	ergopti_pac_receipt receipt;
	CHECK(snprintf(script, sizeof(script), "var seen='';function FindProxyForURL(url,host){%s}", body) < (int)sizeof(script));
	receipt = execute(NO_HELPERS, script);
	CHECK(receipt.retained_heap_bytes == 0);
	CHECK(receipt.peak_heap_bytes <= limits.max_heap_bytes);
	return receipt;
}

static void admitted(ergopti_pac_receipt receipt, const char *text)
{
	CHECK(receipt.status == ERGOPTI_PAC_OK);
	CHECK(receipt.output_bytes == strlen(text));
	CHECK(strcmp(output, text) == 0);
	CHECK(output[strlen(text) + 1] == UNTOUCHED);
	CHECK(receipt.native_error == 0 && receipt.native_error_domain == ERGOPTI_PAC_ERROR_NONE);
}

static void refused(ergopti_pac_receipt receipt, ergopti_pac_status status)
{
	CHECK(receipt.status == status);
	CHECK(receipt.output_bytes == 0);
	CHECK(output[0] == 0);
}

/* A refusal before any answer: the caller's buffer holds nothing of one. */
static void refused_unwritten(ergopti_pac_receipt receipt, ergopti_pac_status status)
{
	size_t index;
	refused(receipt, status);
	for (index = 1; index < sizeof(output); index++) CHECK(output[index] == UNTOUCHED);
}

/* ================================ */
/* ======= 2/ What is given ======= */
/* ================================ */

typedef struct Given {
	const ergopti_pac_platform *platform;
	const ergopti_pac_limits *limits;
	const char *helpers, *script, *url, *host;
	size_t helper_bytes, script_bytes, url_bytes, host_bytes, capacity;
	char *output;
} Given;

/* Everything is right, each length at its smallest: the script holds in one character less. */
static Given given(void)
{
	static const char script[] = "FindProxyForURL=function(u,h){return 'D'}";
	begin();
	limits = (ergopti_pac_limits){100, HEAP, sizeof(script) - 1, 3, 1, 1};
	return (Given){&platform, &limits, ";", script, "u", "h", 1, sizeof(script) - 1, 1, 1, 2, output};
}

static ergopti_pac_receipt give(const Given *g)
{
	dirty_stack();
	return ergopti_pac_execute(g->platform, g->limits, g->helpers, g->helper_bytes, g->script, g->script_bytes,
		g->url, g->url_bytes, g->host, g->host_bytes, g->output, g->capacity);
}

static void invalid(const Given *g)
{
	ergopti_pac_receipt receipt = give(g);
	CHECK(receipt.status == ERGOPTI_PAC_INVALID_INPUT);
	CHECK(receipt.output_bytes == 0 && receipt.native_queries == 0 && receipt.native_error == 0);
	CHECK(receipt.native_error_domain == ERGOPTI_PAC_ERROR_NONE);
	CHECK(receipt.peak_heap_bytes == 0 && receipt.retained_heap_bytes == 0);
	/* Nothing was started for it. */
	CHECK(world.created == 0 && world.calls == 0 && world.ticks == 0);
	CHECK(output[0] == (g->output != NULL && g->capacity > 0 ? 0 : UNTOUCHED));
	CHECK(output[1] == UNTOUCHED);
}

static void one_wrong_thing(void)
{
	Given g;
	int row;
	for (row = 0; row < 27; row++) {
		ROW("wrong thing %d", row);
		g = given();
		switch (row) {
		case 0: g.platform = NULL; break;
		case 1: g.limits = NULL; break;
		case 2: platform.tick = NULL; break;
		case 3: platform.dns = NULL; break;
		case 4: platform.local_addresses = NULL; break;
		case 5: platform.sort_addresses = NULL; break;
		case 6: g.helpers = NULL; break;
		case 7: g.script = NULL; break;
		case 8: g.url = NULL; break;
		case 9: g.host = NULL; break;
		case 10: g.output = NULL; break;
		case 11: limits.max_heap_bytes = 0; break;
		case 12: limits.max_native_queries = 0; break;
		case 13: limits.max_output_bytes = 0; break;
		case 14: limits.max_output_bytes = SIZE_MAX; g.capacity = SIZE_MAX; break;
		case 15: g.capacity = 1; break;
		case 16: g.capacity = 0; break;
		case 17: g.helper_bytes = 0; break;
		case 18: g.helper_bytes = limits.max_script_bytes + 1; break;
		case 19: g.script_bytes = 0; break;
		case 20: limits.max_script_bytes = g.script_bytes - 1; break;
		case 21: g.url_bytes = 0; break;
		case 22: g.url = "abcd"; g.url_bytes = 4; break;
		case 23: g.host_bytes = 0; break;
		case 24: g.host = "abcd"; g.host_bytes = 4; break;
		case 25: g.url = "a\0b"; g.url_bytes = 3; break;
		case 26: g.host = "a\0b"; g.host_bytes = 3; break;
		}
		invalid(&g);
	}
}

static void everything_at_its_limit(void)
{
	Given g = given();
	static char helpers[100];
	ROW("smallest lengths");
	admitted(give(&g), "D");
	ROW("largest lengths");
	g = given();
	memset(helpers, ' ', sizeof(helpers));
	g.helpers = helpers; g.helper_bytes = limits.max_script_bytes;
	g.url = "a\1b"; g.url_bytes = 3;
	g.host = "a\1b"; g.host_bytes = 3;
	admitted(give(&g), "D");
	ROW("a script of one character");
	g = given();
	g.script = ";"; g.script_bytes = 1;
	refused(give(&g), ERGOPTI_PAC_SCRIPT_REFUSED);
	ROW("a heap of one byte");
	g = given();
	limits.max_heap_bytes = 1;
	refused(give(&g), ERGOPTI_PAC_MEMORY_REFUSED);
	CHECK(world.created == 1);
}

/* ===================================== */
/* ======= 3/ Helpers and script ======= */
/* ===================================== */

static void what_the_script_is_given(void)
{
	begin();
	admitted(run("return arguments.length+' '+url+' '+host;"), "2 https://a.invalid/ a.invalid");
	CHECK(world.calls == 0);
	begin();
	admitted(execute("function given(){return 'by a helper';}", "function FindProxyForURL(){return given();}"), "by a helper");
}

/* A script that fails is refused even where it left an answer. */
static void a_failing_script(void)
{
	static const struct { const char *helpers, *script; ergopti_pac_status status; } rows[] = {
		{"function (", "function FindProxyForURL(){return 'DIRECT';}", ERGOPTI_PAC_SCRIPT_REFUSED},
		{"throw 1;", "function FindProxyForURL(){return 'DIRECT';}", ERGOPTI_PAC_SCRIPT_REFUSED},
		{";", "function FindProxyForURL(){return 'DIRECT';} throw 1;", ERGOPTI_PAC_SCRIPT_REFUSED},
		{";", "function FindProxyForURL(){return 'DIRECT';", ERGOPTI_PAC_SCRIPT_REFUSED},
		{";", "function FindProxyForURL(){throw 'DIRECT';}", ERGOPTI_PAC_SCRIPT_REFUSED},
		{";", "function findproxyforurl(){return 'DIRECT';}", ERGOPTI_PAC_SCRIPT_REFUSED},
		{";", "function FindProxyForURL(){return 1;}", ERGOPTI_PAC_OUTPUT_REFUSED},
		{";", "function FindProxyForURL(){return null;}", ERGOPTI_PAC_OUTPUT_REFUSED},
		{";", "function FindProxyForURL(){}", ERGOPTI_PAC_OUTPUT_REFUSED},
		{";", "function FindProxyForURL(){return new String('DIRECT');}", ERGOPTI_PAC_OUTPUT_REFUSED},
		{";", "function FindProxyForURL(){return '';}", ERGOPTI_PAC_OUTPUT_REFUSED},
		{";", "function FindProxyForURL(){return '\\x00';}", ERGOPTI_PAC_OUTPUT_REFUSED},
		{";", "function FindProxyForURL(){return 'DIRECT\\x00';}", ERGOPTI_PAC_OUTPUT_REFUSED}
	};
	size_t row;
	for (row = 0; row < sizeof(rows) / sizeof(rows[0]); row++) {
		ergopti_pac_receipt receipt;
		ROW("failing script %d", (int)row);
		begin();
		receipt = execute(rows[row].helpers, rows[row].script);
		refused_unwritten(receipt, rows[row].status);
		CHECK(receipt.retained_heap_bytes == 0);
		CHECK(receipt.native_queries == 0 && receipt.native_error == 0);
	}
}

static void the_length_of_an_answer(void)
{
	char widest[WIDEST + 1];
	memset(widest, 'x', WIDEST);
	widest[WIDEST] = 0;
	begin();
	admitted(run("return new Array(65).join('x');"), widest);
	begin();
	refused_unwritten(run("return new Array(66).join('x');"), ERGOPTI_PAC_OUTPUT_REFUSED);
	begin();
	admitted(run("return '\\x01';"), "\1");
}

/* ============================ */
/* ======= 4/ The ports ======= */
/* ============================ */

static void each_port_and_its_arguments(void)
{
	static const struct { const char *call, *asked; } rows[] = {
		{"__ergoptiDns('b.invalid',true)", "dns(b.invalid,1) "},
		{"__ergoptiDns('b.invalid',false)", "dns(b.invalid,0) "},
		{"__ergoptiDns('b',true,'more','and more')", "dns(b,1) "},
		{"__ergoptiDns('\\x01',false)", "dns(\1,0) "},
		{"__ergoptiDns('0123456789012345678901234567890123456789',false)", "dns(0123456789012345678901234567890123456789,0) "},
		{"__ergoptiLocalAddresses(true)", "local(,1) "},
		{"__ergoptiLocalAddresses(false)", "local(,0) "},
		{"__ergoptiSortAddresses('::1;192.0.2.1')", "sort(::1;192.0.2.1,0) "},
		{"__ergoptiSortAddresses('::1',true)", "sort(::1,0) "}
	};
	char body[200];
	size_t row;
	for (row = 0; row < sizeof(rows) / sizeof(rows[0]); row++) {
		ergopti_pac_receipt receipt;
		ROW("port %d", (int)row);
		begin();
		snprintf(body, sizeof(body), "var a=%s;return typeof a+' '+a;", rows[row].call);
		receipt = run(body);
		admitted(receipt, "string 192.0.2.9");
		CHECK(strcmp(world.asked, rows[row].asked) == 0);
		CHECK(receipt.native_queries == 1);
		/* The port is told the whole of its buffer, and no more. */
		CHECK(world.capacity == WIDEST + 1 && world.buffer == WIDEST + 1);
	}
}

/* What a script passes wrongly reaches no port; it may catch that error and go on. */
static void refused_arguments(void)
{
	static const char *const calls[] = {
		"__ergoptiDns('',true)", "__ergoptiDns('b\\x00c',true)", "__ergoptiDns('\\x00',true)",
		"__ergoptiDns('01234567890123456789012345678901234567890',true)",
		"__ergoptiSortAddresses('')", "__ergoptiSortAddresses('01234567890123456789012345678901234567890')"
	};
	static const char *const types[] = {
		"__ergoptiDns()", "__ergoptiDns(1,true)", "__ergoptiDns('b')", "__ergoptiDns('b',1)", "__ergoptiDns({},true)",
		"__ergoptiLocalAddresses()", "__ergoptiLocalAddresses('b')", "__ergoptiLocalAddresses(1)",
		"__ergoptiSortAddresses()", "__ergoptiSortAddresses(true)"
	};
	char body[300];
	size_t row;
	for (row = 0; row < sizeof(calls) / sizeof(calls[0]) + sizeof(types) / sizeof(types[0]); row++) {
		size_t named = sizeof(calls) / sizeof(calls[0]);
		ergopti_pac_receipt receipt;
		ROW("argument %d", (int)row);
		begin();
		snprintf(body, sizeof(body), "try{%s;}catch(e){seen=e.message;return ''+(e instanceof TypeError);}return 'none';",
			row < named ? calls[row] : types[row - named]);
		receipt = run(body);
		admitted(receipt, "true");
		CHECK(world.calls == 0);
		CHECK(receipt.native_queries == 1);
		if (row < named) CHECK(strcmp(world.seen, "PAC native argument refused.") == 0);
	}
}

static void the_number_of_queries(void)
{
	ergopti_pac_receipt receipt;
	begin();
	limits.max_native_queries = 3;
	receipt = run("var i;for(i=0;i<3;i++)__ergoptiDns('b',true);return 'three';");
	admitted(receipt, "three");
	CHECK(world.calls == 3 && receipt.native_queries == 3);
	begin();
	limits.max_native_queries = 3;
	receipt = run("var i;for(i=0;i<9;i++)try{__ergoptiDns('b',true);}catch(e){seen+=i+e.message;}return 'nine';");
	refused(receipt, ERGOPTI_PAC_NATIVE_REFUSED);
	CHECK(world.calls == 3 && receipt.native_queries == 3);
	CHECK(strncmp(world.seen, "3PAC native query bound refused.4PAC", 36) == 0);
}

/* What a port answers, and what the script then holds. */
static void each_answer_of_a_port(void)
{
	static const char HELD[] = "var a;try{a=%s;seen='value '+(a===null?'null':a);}catch(e){seen=e.message;}return 'DIRECT';";
	static const struct { int result; const char *text; size_t fill; const char *seen; ergopti_pac_status status; } rows[] = {
		{1, "a", 0, "value a", ERGOPTI_PAC_OK},
		{7, "::1", 0, "value ::1", ERGOPTI_PAC_OK},
		{0, NULL, 0, "value null", ERGOPTI_PAC_OK},
		{0, "not said", 0, "value null", ERGOPTI_PAC_OK},
		{1, NULL, 0, "PAC native output refused.", ERGOPTI_PAC_NATIVE_REFUSED},
		{1, "", 0, "PAC native output refused.", ERGOPTI_PAC_NATIVE_REFUSED},
		{1, NULL, WIDEST, "value ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff", ERGOPTI_PAC_OK},
		{1, NULL, WIDEST + 1, "PAC native output refused.", ERGOPTI_PAC_NATIVE_REFUSED},
		{-1, "not said", 0, "PAC native observation refused.", ERGOPTI_PAC_NATIVE_REFUSED},
		{-7, NULL, 0, "PAC native observation refused.", ERGOPTI_PAC_NATIVE_REFUSED}
	};
	static const char *const calls[] = {"__ergoptiDns('b',true)", "__ergoptiLocalAddresses(true)", "__ergoptiSortAddresses('b')"};
	char body[300];
	size_t row, port;
	for (row = 0; row < sizeof(rows) / sizeof(rows[0]); row++)
		for (port = 0; port < 3; port++) {
			ergopti_pac_receipt receipt;
			ROW("answer %d of port %d", (int)row, (int)port);
			begin();
			world.result = rows[row].result;
			world.text = rows[row].text;
			world.fill = rows[row].fill;
			snprintf(body, sizeof(body), HELD, calls[port]);
			receipt = run(body);
			CHECK(strcmp(world.seen, rows[row].seen) == 0);
			CHECK(receipt.native_queries == 1 && receipt.native_error == 0);
			if (rows[row].status == ERGOPTI_PAC_OK) admitted(receipt, "DIRECT");
			else refused(receipt, rows[row].status);
		}
}

/* The error of a port is told with the system it comes from, when it names a known one. */
static void each_error_of_a_port(void)
{
	static const struct { int32_t code; int domain, told; } rows[] = {
		{11002, ERGOPTI_PAC_ERROR_WINSOCK, 2}, {5, ERGOPTI_PAC_ERROR_WIN32, 1}, {-3, ERGOPTI_PAC_ERROR_POSIX, 3},
		{1, ERGOPTI_PAC_ERROR_WIN32, 1}, {5, ERGOPTI_PAC_ERROR_NONE, 0}, {5, 4, 0}, {5, 5, 0},
		{0, ERGOPTI_PAC_ERROR_WIN32, 0}, {0, ERGOPTI_PAC_ERROR_WINSOCK, 0}, {0, ERGOPTI_PAC_ERROR_POSIX, 0}
	};
	size_t row;
	ergopti_pac_receipt receipt;
	for (row = 0; row < sizeof(rows) / sizeof(rows[0]); row++) {
		ROW("error %d", (int)row);
		begin();
		world.result = -1;
		world.code = rows[row].code;
		world.domain = rows[row].domain;
		receipt = run("try{__ergoptiDns('b',true);}catch(e){}return 'DIRECT';");
		refused(receipt, ERGOPTI_PAC_NATIVE_REFUSED);
		CHECK(receipt.native_error == rows[row].code);
		CHECK((int)receipt.native_error_domain == rows[row].told);
	}
	ROW("a port that does not say why");
	begin();
	world.result = -1;
	world.silent = 1;
	receipt = run("return __ergoptiDns('b',true);");
	refused_unwritten(receipt, ERGOPTI_PAC_NATIVE_REFUSED);
	CHECK(receipt.native_error == 0 && receipt.native_error_domain == ERGOPTI_PAC_ERROR_NONE);
}

/* ============================ */
/* ======= 5/ The clock ======= */
/* ============================ */

static void the_deadline_itself(void)
{
	begin();
	world.now = 99;
	admitted(run("return 'DIRECT';"), "DIRECT");
	for (int late = 0; late < 2; late++) {
		ROW("late by %d", late);
		begin();
		world.now = 100 + (uint64_t)late;
		refused_unwritten(run("return 'DIRECT';"), ERGOPTI_PAC_BUDGET_EXPIRED);
		CHECK(world.created == 0);
	}
}

/* The clock passes the deadline at each of its readings in turn: a late answer is no answer. */
static void every_late_reading(void)
{
	static const char body[] = "var i,a='';for(i=0;i<3;i++)a=__ergoptiDns('b',true);return a;";
	int readings, at;
	begin();
	admitted(run(body), "192.0.2.9");
	readings = world.ticks;
	/* The start, both ends of each query, and the answer. */
	CHECK(readings >= 8);
	for (at = 1; at <= readings; at++) {
		ROW("late at reading %d", at);
		begin();
		world.late_at_tick = at;
		refused_unwritten(run(body), ERGOPTI_PAC_BUDGET_EXPIRED);
		CHECK(world.ticks >= at);
	}
}

static void time_passes_at_each_step(void)
{
	ergopti_pac_receipt receipt;
	ROW("before a port");
	begin();
	world.late_entering_port = 1;
	refused_unwritten(run("return __ergoptiDns('b',true);"), ERGOPTI_PAC_BUDGET_EXPIRED);
	CHECK(world.calls == 0);
	ROW("in a port that answers");
	begin();
	world.late_in_port = 1;
	receipt = run("seen=__ergoptiDns('b',true);return seen;");
	refused_unwritten(receipt, ERGOPTI_PAC_BUDGET_EXPIRED);
	CHECK(world.calls == 1 && receipt.native_queries == 1 && world.seen[0] == 0);
	ROW("in a port that fails");
	begin();
	world.late_in_port = 1;
	world.result = -1; world.code = 5; world.domain = ERGOPTI_PAC_ERROR_WIN32;
	receipt = run("return __ergoptiDns('b',true);");
	refused_unwritten(receipt, ERGOPTI_PAC_BUDGET_EXPIRED);
	/* The error came too late to be the reason. */
	CHECK(receipt.native_error == 0 && receipt.native_error_domain == ERGOPTI_PAC_ERROR_NONE);
	ROW("while the answer is read");
	begin();
	world.late_reading_answer = 1;
	refused_unwritten(run("return 'DIRECT';"), ERGOPTI_PAC_BUDGET_EXPIRED);
	ROW("in a script without an end");
	begin();
	world.late_at_tick = 5;
	refused_unwritten(run("while(true){}"), ERGOPTI_PAC_BUDGET_EXPIRED);
}

/* A deadline once passed stays passed, even for a clock that goes back; the script is told why. */
static void a_clock_that_goes_back(void)
{
	ROW("before a port");
	begin();
	world.back_after_refusal = 1;
	world.late_entering_port = 1;
	refused(run("try{__ergoptiDns('b',true);}catch(e){seen=e.message;}return 'DIRECT';"), ERGOPTI_PAC_BUDGET_EXPIRED);
	CHECK(strcmp(world.seen, "PAC budget expired.") == 0 && world.calls == 0);
	ROW("in a port");
	begin();
	world.back_after_refusal = 1;
	world.late_in_port = 1;
	refused(run("try{__ergoptiDns('b',true);}catch(e){seen=e.message;}return 'DIRECT';"), ERGOPTI_PAC_BUDGET_EXPIRED);
	CHECK(strcmp(world.seen, "PAC budget expired.") == 0 && world.calls == 1);
}

static void *guarded_owner;
static void keep_owner(void *owner)
{
	guarded_owner = owner;
	CHECK(ergopti_pac_should_interrupt(owner) == 0);
	world.now = 99;
	CHECK(ergopti_pac_should_interrupt(owner) == 0);
	world.now = 100;
	CHECK(ergopti_pac_should_interrupt(owner) == 1);
	world.now = 0;
	CHECK(ergopti_pac_should_interrupt(owner) == 0);
}

/* The interpreter asks the same guard; without an owner there is no time at all. */
static void the_guard_of_the_interpreter(void)
{
	CHECK(ergopti_pac_should_interrupt(NULL) == 1);
	begin();
	world.visitor = keep_owner;
	refused(run("return 'DIRECT';"), ERGOPTI_PAC_BUDGET_EXPIRED);
	CHECK(guarded_owner != NULL);
}

/* ============================= */
/* ======= 6/ The memory ======= */
/* ============================= */

static void *fresh(void *owner, size_t bytes)
{
	void *block = world.allocate(owner, bytes);
	CHECK(block != NULL && (uintptr_t)block % 16 == 0);
	memset(block, 0x5a, bytes);
	return block;
}

static void *grown(void *owner, void *block, size_t from, size_t bytes)
{
	unsigned char *moved = world.resize(owner, block, bytes);
	size_t index;
	CHECK(moved != NULL && (uintptr_t)moved % 16 == 0);
	for (index = 0; index < from && index < bytes; index++) CHECK(moved[index] == 0x5a);
	memset(moved, 0x5a, bytes);
	return moved;
}

/* Runs only a visit of the memory functions: no heap is made of them. */
static ergopti_pac_receipt visit(void (*visitor)(void *owner), size_t heap)
{
	ergopti_pac_receipt receipt;
	begin();
	limits.max_heap_bytes = heap;
	world.visitor = visitor;
	world.no_heap = 1;
	receipt = execute(NO_HELPERS, ";");
	refused_unwritten(receipt, ERGOPTI_PAC_MEMORY_REFUSED);
	return receipt;
}

static void takes_and_gives(void *owner)
{
	void *first = fresh(owner, 100), *second, *third;
	world.release(owner, first);
	first = fresh(owner, 10);
	second = fresh(owner, 20);
	CHECK(world.allocate(owner, 0) == NULL);
	third = world.resize(owner, NULL, 0);
	CHECK(third == NULL);
	world.release(owner, NULL);
	CHECK(world.resize(owner, second, 0) == NULL);
	second = world.resize(owner, NULL, 1);
	CHECK(second != NULL);
	second = grown(owner, memset(second, 0x5a, 1), 1, 1);
	world.release(owner, second);
	world.release(owner, first);
}

/* Leaves one block behind, so that the receipt has something to count. */
static void *left;
static void leaves_one(void *owner)
{
	left = fresh(owner, 30);
	left = grown(owner, left, 30, 50);
	left = grown(owner, left, 50, 40);
}

static void grows_to_the_peak(void *owner)
{
	void *first = fresh(owner, 8), *second = fresh(owner, 8);
	first = grown(owner, first, 8, 200);
	first = grown(owner, first, 200, 8);
	second = grown(owner, second, 8, 100);
	world.release(owner, first);
	world.release(owner, second);
}

static void the_count_of_memory(void)
{
	ergopti_pac_receipt receipt;
	ROW("taken and given back");
	receipt = visit(takes_and_gives, HEAP);
	CHECK(receipt.retained_heap_bytes == 0);
	CHECK(receipt.peak_heap_bytes == 100 + HEADER);
	ROW("a peak reached by growing");
	receipt = visit(grows_to_the_peak, HEAP);
	CHECK(receipt.retained_heap_bytes == 0);
	CHECK(receipt.peak_heap_bytes == 200 + 8 + 2 * HEADER);
	ROW("one block left");
	receipt = visit(leaves_one, HEAP);
	CHECK(receipt.retained_heap_bytes == 40 + HEADER);
	CHECK(receipt.peak_heap_bytes == 50 + HEADER);
	free((char *)left - HEADER);
}

/* A bound of 200: two blocks and their headers fill it to the byte. */
static void fills_the_bound(void *owner)
{
	void *first = fresh(owner, 84), *second = fresh(owner, 83);
	second = grown(owner, second, 83, 84);
	first = grown(owner, first, 84, 84);
	world.release(owner, second);
	second = fresh(owner, 84);
	world.release(owner, first);
	second = grown(owner, second, 84, 184);
	world.release(owner, second);
}

static void one_block_too_many(void *owner)
{
	void *first = fresh(owner, 84);
	world.memory_asked = 0;
	CHECK(world.allocate(owner, 85) == NULL);
	CHECK(world.memory_asked == 0);
	world.release(owner, first);
}

static void grows_too_much(void *owner)
{
	void *first = fresh(owner, 84), *second = fresh(owner, 84);
	world.memory_asked = 0;
	CHECK(world.resize(owner, second, 85) == NULL);
	CHECK(world.memory_asked == 0);
	/* The block that could not grow is still there, and still counted. */
	second = grown(owner, second, 84, 84);
	world.release(owner, first);
	world.release(owner, second);
}

static void one_too_large_to_count(void *owner)
{
	world.memory_asked = 0;
	CHECK(world.allocate(owner, SIZE_MAX - 15) == NULL);
	CHECK(world.allocate(owner, SIZE_MAX) == NULL);
	CHECK(world.memory_asked == 0);
}

static void grows_too_large_to_count(void *owner)
{
	void *block = fresh(owner, 8);
	world.memory_asked = 0;
	CHECK(world.resize(owner, block, SIZE_MAX - 15) == NULL);
	CHECK(world.resize(owner, block, SIZE_MAX) == NULL);
	CHECK(world.memory_asked == 0);
	world.release(owner, block);
}

static void the_system_gives_none(void *owner)
{
	world.refuse_memory = 1;
	CHECK(world.allocate(owner, 8) == NULL);
	world.refuse_memory = 0;
}

static void the_system_grows_none(void *owner)
{
	void *block = fresh(owner, 8);
	world.refuse_memory = 1;
	CHECK(world.resize(owner, block, 90) == NULL);
	world.refuse_memory = 0;
	block = grown(owner, block, 8, 16);
	world.release(owner, block);
}

/* Without a bound of its own, the largest size that can be counted is asked to the system. */
static void the_largest_that_counts(void *owner)
{
	void *block;
	world.memory_asked = 0;
	CHECK(world.allocate(owner, SIZE_MAX - 16) == NULL);
	CHECK(world.memory_asked == SIZE_MAX);
	block = fresh(owner, 8);
	world.memory_asked = 0;
	CHECK(world.resize(owner, block, SIZE_MAX - 16) == NULL);
	CHECK(world.memory_asked == SIZE_MAX);
	world.release(owner, block);
}

static void the_bound_of_memory(void)
{
	static const struct { void (*visitor)(void *owner); size_t heap, peak; } rows[] = {
		{fills_the_bound, 200, 200}, {one_block_too_many, 200, 100}, {grows_too_much, 200, 200},
		{one_too_large_to_count, SIZE_MAX, 0}, {grows_too_large_to_count, SIZE_MAX, 24},
		{the_system_gives_none, HEAP, 0}, {the_system_grows_none, HEAP, 32}, {the_largest_that_counts, SIZE_MAX, 24}
	};
	size_t row;
	for (row = 0; row < sizeof(rows) / sizeof(rows[0]); row++) {
		ergopti_pac_receipt receipt = visit(rows[row].visitor, rows[row].heap);
		ROW("bound of memory %d", (int)row);
		CHECK(receipt.retained_heap_bytes == 0);
		CHECK(receipt.peak_heap_bytes == rows[row].peak);
	}
}

/* Memory once refused refuses the answer, even where the interpreter went on without it. */
static void every_refusal_of_memory_counts(void)
{
	static void (*const refusals[])(void *owner) = {
		one_block_too_many, grows_too_much, one_too_large_to_count, grows_too_large_to_count,
		the_system_gives_none, the_system_grows_none
	};
	size_t row;
	begin();
	world.visitor = takes_and_gives;
	admitted(run("return 'DIRECT';"), "DIRECT");
	for (row = 2; row < sizeof(refusals) / sizeof(refusals[0]); row++) {
		ROW("refusal of memory %d", (int)row);
		begin();
		world.visitor = refusals[row];
		refused(run("return 'DIRECT';"), ERGOPTI_PAC_MEMORY_REFUSED);
	}
}

static void refused_block(void *owner)
{
	CHECK(world.allocate(owner, HEAP - HEADER + 1) == NULL);
}

static void refused_growth(void *owner)
{
	void *block = fresh(owner, 8);
	CHECK(world.resize(owner, block, HEAP - HEADER + 1) == NULL);
	world.release(owner, block);
}

static void a_script_that_takes_too_much(void)
{
	begin();
	world.visitor = refused_block;
	refused(run("return 'DIRECT';"), ERGOPTI_PAC_MEMORY_REFUSED);
	begin();
	world.visitor = refused_growth;
	refused(run("return 'DIRECT';"), ERGOPTI_PAC_MEMORY_REFUSED);
	ROW("a script that never stops taking");
	begin();
	refused_unwritten(run("var a='x';while(true)a+=a;"), ERGOPTI_PAC_MEMORY_REFUSED);
	ROW("a script that catches it");
	begin();
	refused(run("try{var a='x';while(true)a+=a;}catch(e){}return 'DIRECT';"), ERGOPTI_PAC_MEMORY_REFUSED);
}

/* Several bounds at once: the time first, then the ports, then the memory. */
static void which_reason_is_told(void)
{
	static const char body[] = "try{__ergoptiDns('b',true);}catch(e){}return 'DIRECT';";
	begin();
	world.visitor = refused_block;
	world.result = -1;
	refused(run(body), ERGOPTI_PAC_NATIVE_REFUSED);
	begin();
	world.visitor = refused_block;
	world.result = -1;
	world.late_reading_answer = 1;
	refused(run(body), ERGOPTI_PAC_BUDGET_EXPIRED);
}

/* « FindProxyForURL » is whatever the script made of it: reading it may run the script again. */
static void a_function_that_is_a_trap(void)
{
	static const char fills[] = "Object.defineProperty(this,'FindProxyForURL',{get:function(){"
		"try{var a='x';while(true)a+=a;}catch(e){}return function(){return 'DIRECT';};}});";
	begin();
	refused_unwritten(execute(NO_HELPERS, "Object.defineProperty(this,'FindProxyForURL',{get:function(){throw 1;}});"),
		ERGOPTI_PAC_SCRIPT_REFUSED);
	ROW("it takes all the memory and hides it");
	begin();
	refused(execute(NO_HELPERS, fills), ERGOPTI_PAC_MEMORY_REFUSED);
	ROW("it never answers");
	begin();
	world.late_at_tick = 3;
	refused_unwritten(execute(NO_HELPERS, "Object.defineProperty(this,'FindProxyForURL',{get:function(){while(true);}});"),
		ERGOPTI_PAC_BUDGET_EXPIRED);
	ROW("it answers a function");
	begin();
	admitted(execute(NO_HELPERS, "Object.defineProperty(this,'FindProxyForURL',{get:function(){return function(u,h){return h;};}});"), HOST);
}

/* Whenever the memory runs out once the interpreter exists, the program goes on and says so. */
static void memory_that_runs_out_anywhere(void)
{
	static const char script[] = "function FindProxyForURL(url,host){return host;}";
	size_t bytes;
	int refusals = 0, answers = 0;
	for (bytes = 1024; bytes < 256 * 1024; bytes += 256) {
		ergopti_pac_receipt receipt;
		begin();
		world.tight = bytes;
		receipt = execute(NO_HELPERS, script);
		CHECK(receipt.retained_heap_bytes == 0);
		if (receipt.status == ERGOPTI_PAC_OK) {
			admitted(receipt, HOST);
			answers++;
		} else {
			refused(receipt, ERGOPTI_PAC_MEMORY_REFUSED);
			refusals++;
		}
	}
	CHECK(refusals > 100 && answers > 100);
}

/* The large buffer of an answer goes before the script runs again, be it in a finalizer. */
static void a_buffer_given_back_at_once(void)
{
	static const char script[] = "var seen='none';"
		"Duktape.fin(__ergoptiLocalAddresses,function(){new Uint8Array(1000000);seen='fin';});"
		"function FindProxyForURL(){__ergoptiLocalAddresses(((__ergoptiLocalAddresses=null),false));return seen;}";
	static char wide[65536 + 1];
	int result;
	for (result = 0; result <= 1; result++) {
		ergopti_pac_receipt receipt;
		ROW("the port answers %d", result);
		begin();
		world.result = result;
		limits.max_output_bytes = sizeof(wide) - 1;
		/* Room for what the finalizer takes, not for the buffer beside it. */
		limits.max_heap_bytes = 1150000;
		receipt = ergopti_pac_execute(&platform, &limits, NO_HELPERS, strlen(NO_HELPERS), script, sizeof(script) - 1,
			URL, strlen(URL), HOST, strlen(HOST), wide, sizeof(wide));
		CHECK(receipt.status == ERGOPTI_PAC_OK && strcmp(wide, "fin") == 0);
	}
}

/* The runtime takes no place on the stack for itself: the script has all but the few
 * its own call needs, the last one included. */
static void the_whole_stack(void)
{
	static const struct { const char *script, *answer; } rows[] = {
		{"function FindProxyForURL(){var a=[];a.length=799959;try{(function(){}).apply(null,a);return 'fits';}catch(e){return 'full';}}", "fits"},
		{"function FindProxyForURL(){var a=[];a.length=799960;try{(function(){}).apply(null,a);return 'fits';}catch(e){return 'full';}}", "full"}
	};
	size_t row;
	for (row = 0; row < sizeof(rows) / sizeof(rows[0]); row++) {
		ROW("%s", rows[row].answer);
		begin();
		limits.max_heap_bytes = 67108864;
		admitted(execute(NO_HELPERS, rows[row].script), rows[row].answer);
	}
}

/* What the interpreter cannot recover from ends the process with 125, without a word. */
static void an_interpreter_that_cannot_go_on(void)
{
	int status;
	pid_t child;
	begin();
	admitted(run("return 'DIRECT';"), "DIRECT");
	child = fork();
	CHECK(child >= 0);
	if (child == 0) {
		alarm(5);
		world.fatal(&world, "no");
		_Exit(0);
	}
	CHECK(waitpid(child, &status, 0) == child);
	CHECK(WIFEXITED(status) && WEXITSTATUS(status) == 125);
}

static const CCase tests[] = {
		{"one wrong thing", one_wrong_thing},
		{"everything at its limit", everything_at_its_limit},
		{"what the script is given", what_the_script_is_given},
		{"a failing script", a_failing_script},
		{"the length of an answer", the_length_of_an_answer},
		{"each port and its arguments", each_port_and_its_arguments},
		{"refused arguments", refused_arguments},
		{"the number of queries", the_number_of_queries},
		{"each answer of a port", each_answer_of_a_port},
		{"each error of a port", each_error_of_a_port},
		{"the deadline itself", the_deadline_itself},
		{"every late reading", every_late_reading},
		{"time passes at each step", time_passes_at_each_step},
		{"a clock that goes back", a_clock_that_goes_back},
		{"the guard of the interpreter", the_guard_of_the_interpreter},
		{"the count of memory", the_count_of_memory},
		{"the bound of memory", the_bound_of_memory},
		{"every refusal of memory counts", every_refusal_of_memory_counts},
		{"a script that takes too much", a_script_that_takes_too_much},
		{"which reason is told", which_reason_is_told},
		{"a function that is a trap", a_function_that_is_a_trap},
		{"memory that runs out anywhere", memory_that_runs_out_anywhere},
		{"a buffer given back at once", a_buffer_given_back_at_once},
		{"the whole stack", the_whole_stack},
		{"an interpreter that cannot go on", an_interpreter_that_cannot_go_on}
	};
RUN_CASES(tests)
