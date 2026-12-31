// apps/ergoptia/src/windows/tests/unit/platform/native/hook_trace_edges_test.c
/*
 * MODULE: Edges of the Hook Trace
 * DESCRIPTION:
 * The trace is the evidence a diagnosis reads: a lost observation it does not
 * admit would be believed. Each limit of its session, its room, its counters and
 * its pages, and what a refusal leaves unchanged.
 */
#include "c_cases.h"
#include "hook_trace.h"
#include <stdbool.h>

enum { OWNER = 7, TOKEN = 8 };
#define COUNT(table) (sizeof(table) / sizeof(table[0]))
#define OK ERGOPTI_TRACE_OK
#define INVALID ERGOPTI_TRACE_INVALID

static ErgoptiTrace_State g_state;
static const ErgoptiTrace_Event EVENT = {.qpc = 5, .vk = 0x41, .decision = ERGOPTI_TRACE_PASS};

static void started(void)
{
	memset(&g_state, 0, sizeof(g_state));
	CHECK(ErgoptiTrace_Initialize(&g_state, OWNER) == OK);
	CHECK(ErgoptiTrace_Start(&g_state, OWNER, TOKEN, 1) == OK);
}
static int32_t push(uint64_t qpc)
{
	ErgoptiTrace_Event event = EVENT;
	event.qpc = qpc;
	return ErgoptiTrace_Push(&g_state, OWNER, TOKEN, g_state.generation, &event);
}
static ErgoptiTrace_Receipt receipt_of(int32_t answer)
{
	ErgoptiTrace_Receipt receipt;
	CHECK(ErgoptiTrace_Page(&g_state, OWNER, TOKEN, g_state.generation, 0, 0, NULL, 0, &receipt) == answer);
	return receipt;
}

/* Every call asks who calls, then of which session, and a refusal changes nothing. */
static void who_calls(void)
{
	started();
	static ErgoptiTrace_State blank, before;
	const struct { const char *what; ErgoptiTrace_State *state; uint64_t owner, token, generation; int32_t answer; bool session; } rows[] = {
		{"no trace", NULL, OWNER, TOKEN, 1, INVALID, false},
		{"no owner", &g_state, 0, TOKEN, 1, INVALID, false},
		{"before its start", &blank, OWNER, TOKEN, 1, ERGOPTI_TRACE_NOT_INITIALIZED, false},
		{"somebody else", &g_state, OWNER + 1, TOKEN, 1, ERGOPTI_TRACE_WRONG_OWNER, false},
		{"no token", &g_state, OWNER, 0, 1, INVALID, true},
		{"no generation", &g_state, OWNER, TOKEN, 0, INVALID, true},
		{"another token", &g_state, OWNER, TOKEN + 1, 1, ERGOPTI_TRACE_WRONG_SESSION, true},
		{"another generation", &g_state, OWNER, TOKEN, 2, ERGOPTI_TRACE_WRONG_SESSION, true}
	};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		ErgoptiTrace_State *state = rows[index].state;
		uint64_t owner = rows[index].owner, token = rows[index].token, generation = rows[index].generation;
		ErgoptiTrace_Receipt receipt;
		before = g_state;
		CHECK(ErgoptiTrace_Stop(state, owner, token, generation) == rows[index].answer);
		CHECK(ErgoptiTrace_Push(state, owner, token, generation, &EVENT) == rows[index].answer);
		CHECK(ErgoptiTrace_RecordDrop(state, owner, token, generation) == rows[index].answer);
		CHECK(ErgoptiTrace_Page(state, owner, token, generation, 0, 0, NULL, 0, &receipt) == rows[index].answer);
		if (!rows[index].session) CHECK(ErgoptiTrace_Start(state, owner, token, generation) == rows[index].answer);
		CHECK(memcmp(&g_state, &before, sizeof(before)) == 0);
	}
}

static void only_a_new_trace(void)
{
	static ErgoptiTrace_State state;
	CHECK(ErgoptiTrace_Initialize(NULL, OWNER) == INVALID);
	CHECK(ErgoptiTrace_Initialize(&state, 0) == INVALID);
	for (int field = 0; field < 6; ++field) {
		ROW("field %d", field);
		memset(&state, 0, sizeof(state));
		if (field == 0) state.owner = 1;
		if (field == 1) state.token = 1;
		if (field == 2) state.generation = 1;
		if (field == 3) state.next_sequence = 1;
		if (field == 4) state.enabled = 1;
		if (field == 5) state.initialized = 1;
		CHECK(ErgoptiTrace_Initialize(&state, OWNER) == (field == 5 ? ERGOPTI_TRACE_ALREADY_INITIALIZED : INVALID));
	}
	memset(&state, 0, sizeof(state));
	state.count = 3;
	state.attempted = 3;
	CHECK(ErgoptiTrace_Initialize(&state, OWNER) == OK);
	/* Nothing but its owner and its start: a dirty place leaves no trace. */
	static const ErgoptiTrace_State wanted = {.owner = OWNER, .initialized = 1};
	CHECK(memcmp(&state, &wanted, sizeof(wanted)) == 0);
	/* Off until it is asked for. */
	CHECK(ErgoptiTrace_Push(&state, OWNER, TOKEN, 1, &EVENT) == ERGOPTI_TRACE_WRONG_SESSION);
}

/* A session never takes the evidence of another. */
static void one_session_after_another(void)
{
	started();
	CHECK(ErgoptiTrace_Start(&g_state, OWNER, 0, 2) == INVALID);
	CHECK(ErgoptiTrace_Start(&g_state, OWNER, TOKEN, 0) == INVALID);
	CHECK(ErgoptiTrace_Start(&g_state, OWNER, TOKEN, 2) == ERGOPTI_TRACE_BUSY);
	CHECK(push(5) == OK && ErgoptiTrace_RecordDrop(&g_state, OWNER, TOKEN, 1) == ERGOPTI_TRACE_OVERFLOW);
	CHECK(ErgoptiTrace_Stop(&g_state, OWNER, TOKEN, 1) == ERGOPTI_TRACE_OVERFLOW);
	CHECK(ErgoptiTrace_Stop(&g_state, OWNER, TOKEN, 1) == ERGOPTI_TRACE_DISABLED);
	CHECK(push(6) == ERGOPTI_TRACE_DISABLED);
	CHECK(ErgoptiTrace_RecordDrop(&g_state, OWNER, TOKEN, 1) == ERGOPTI_TRACE_DISABLED);
	ErgoptiTrace_Receipt receipt = receipt_of(ERGOPTI_TRACE_OVERFLOW);
	CHECK(receipt.enabled == 0 && receipt.stored == 1 && receipt.attempted == 2 && receipt.dropped == 1);
	CHECK(ErgoptiTrace_Start(&g_state, OWNER, TOKEN, 1) == ERGOPTI_TRACE_STALE_GENERATION);
	CHECK(ErgoptiTrace_Start(&g_state, OWNER, TOKEN + 1, 2) == OK);
	static const ErgoptiTrace_Entry empty;
	CHECK(memcmp(&g_state.entries[0], &empty, sizeof(empty)) == 0);
	CHECK(ErgoptiTrace_Start(&g_state, OWNER, TOKEN, 1) == ERGOPTI_TRACE_BUSY);
	CHECK(ErgoptiTrace_Push(&g_state, OWNER, TOKEN + 1, 2, &EVENT) == OK);
	CHECK(ErgoptiTrace_Page(&g_state, OWNER, TOKEN + 1, 2, 0, 0, NULL, 0, &receipt) == OK);
	CHECK(receipt.overflow == 0 && receipt.dropped == 0 && receipt.attempted == 1 && receipt.stored == 1);
	/* The order of all observations goes on from one session to the next. */
	CHECK(receipt.first_sequence == 3 && receipt.last_sequence == 3 && receipt.generation == 2 && receipt.token == TOKEN + 1);
	CHECK(ErgoptiTrace_Stop(&g_state, OWNER, TOKEN + 1, 2) == OK);
}

static void an_observation_at_each_limit(void)
{
	started();
	const struct { uint32_t decision; uint64_t reserved; int32_t answer; } rows[] = {
		{0, 0, INVALID}, {1, 0, OK}, {6, 0, OK}, {7, 0, INVALID}, {1, 1, INVALID}
	};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("row %zu", index);
		ErgoptiTrace_Event event = {.decision = rows[index].decision, .reserved = rows[index].reserved};
		CHECK(ErgoptiTrace_Push(&g_state, OWNER, TOKEN, 1, &event) == rows[index].answer);
	}
	CHECK(ErgoptiTrace_Push(&g_state, OWNER, TOKEN, 1, NULL) == INVALID);
	ErgoptiTrace_Receipt receipt = receipt_of(OK);
	CHECK(receipt.stored == 2 && receipt.attempted == 2 && receipt.dropped == 0);
}

/* The room is full: what comes later is counted, never written over the rest. */
static void a_full_room(void)
{
	started();
	for (uint64_t index = 0; index < 256; ++index) CHECK(push(1000 + index) == OK);
	CHECK(receipt_of(OK).stored == 256);
	CHECK(push(1) == ERGOPTI_TRACE_OVERFLOW && push(2) == ERGOPTI_TRACE_OVERFLOW);
	ErgoptiTrace_Receipt receipt = receipt_of(ERGOPTI_TRACE_OVERFLOW);
	CHECK(receipt.stored == 256 && receipt.attempted == 258 && receipt.dropped == 2 && receipt.capacity == 256);
	CHECK(receipt.first_sequence == 1 && receipt.last_sequence == 256 && receipt.overflow == 1 && receipt.enabled == 1);
	static ErgoptiTrace_Entry entries[256];
	CHECK(ErgoptiTrace_Page(&g_state, OWNER, TOKEN, 1, 0, 256, entries, 256, &receipt) == ERGOPTI_TRACE_OVERFLOW);
	CHECK(entries[0].event.qpc == 1000 && entries[255].event.qpc == 1255 && entries[255].sequence == 256);
	/* A drop makes every later answer incomplete, an accepted observation included. */
	started();
	CHECK(ErgoptiTrace_RecordDrop(&g_state, OWNER, TOKEN, 1) == ERGOPTI_TRACE_OVERFLOW);
	CHECK(push(3) == ERGOPTI_TRACE_OVERFLOW);
	CHECK(receipt_of(ERGOPTI_TRACE_OVERFLOW).stored == 1);
}

/* A counter at its end stays there; it never starts again from zero. */
static void counters_at_their_end(void)
{
	started();
	g_state.next_sequence = UINT64_MAX;
	CHECK(push(1) == ERGOPTI_TRACE_OVERFLOW);
	CHECK(g_state.next_sequence == UINT64_MAX && g_state.attempted == 1 && g_state.dropped == 1 && g_state.count == 0);
	started();
	g_state.attempted = UINT64_MAX;
	CHECK(push(1) == ERGOPTI_TRACE_OVERFLOW);
	CHECK(g_state.next_sequence == 1 && g_state.attempted == UINT64_MAX && g_state.dropped == 1 && g_state.count == 0);
	started();
	g_state.dropped = UINT64_MAX;
	CHECK(ErgoptiTrace_RecordDrop(&g_state, OWNER, TOKEN, 1) == ERGOPTI_TRACE_OVERFLOW && g_state.dropped == UINT64_MAX);
	/* The last number is still given. */
	started();
	g_state.next_sequence = UINT64_MAX - 1;
	CHECK(push(1) == OK && g_state.entries[0].sequence == UINT64_MAX);
}

static void pages(void)
{
	started();
	for (uint64_t index = 1; index <= 4; ++index) CHECK(push(index) == OK);
	ErgoptiTrace_Entry entries[5];
	ErgoptiTrace_Receipt receipt;
	const struct { const char *what; uint32_t offset, count, capacity; bool entries; int32_t answer; } rows[] = {
		{"all", 0, 4, 4, true, OK}, {"the last", 3, 1, 1, true, OK}, {"none at the end", 4, 0, 0, false, OK},
		{"past the end", 5, 0, 0, true, INVALID}, {"one too many", 1, 4, 5, true, INVALID},
		{"nowhere to write", 0, 1, 1, false, INVALID}, {"too little room", 0, 4, 3, true, ERGOPTI_TRACE_CAPACITY_ERROR},
		{"the most room", 0, 4, 256, true, OK}, {"too much room", 0, 4, 257, true, INVALID}
	};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		memset(entries, 0xAA, sizeof(entries));
		memset(&receipt, 0xAA, sizeof(receipt));
		CHECK(ErgoptiTrace_Page(&g_state, OWNER, TOKEN, 1, rows[index].offset, rows[index].count,
			rows[index].entries ? entries : NULL, rows[index].capacity, &receipt) == rows[index].answer);
		if (rows[index].answer != OK) {
			CHECK(entries[0].sequence == 0xAAAAAAAAAAAAAAAAull && receipt.owner == 0xAAAAAAAAAAAAAAAAull);
			continue;
		}
		CHECK(receipt.owner == OWNER && receipt.token == TOKEN && receipt.page_offset == rows[index].offset);
		CHECK(receipt.page_count == rows[index].count && receipt.first_sequence == 1 && receipt.last_sequence == 4);
		for (uint32_t at = 0; at < rows[index].count; ++at)
			CHECK(entries[at].sequence == rows[index].offset + at + 1 && entries[at].event.qpc == entries[at].sequence);
		CHECK(entries[rows[index].count].sequence == 0xAAAAAAAAAAAAAAAAull);
	}
	CHECK(ErgoptiTrace_Page(&g_state, OWNER, TOKEN, 1, 0, 1, entries, 1, NULL) == INVALID);
	/* A session without an observation has no number to show, whatever its room holds. */
	started();
	g_state.entries[0].sequence = 9;
	receipt = receipt_of(OK);
	CHECK(receipt.first_sequence == 0 && receipt.last_sequence == 0 && receipt.stored == 0);
}

/* The page may stand beside the trace and beside its receipt, never over them. */
static void a_page_over_the_trace(void)
{
	static struct { ErgoptiTrace_Entry before[2]; ErgoptiTrace_State state; ErgoptiTrace_Entry after[2]; } room;
	struct { ErgoptiTrace_Entry before[1]; ErgoptiTrace_Receipt receipt; ErgoptiTrace_Entry after[1]; } answer;
	started();
	CHECK(push(1) == OK);
	room.state = g_state;
	ErgoptiTrace_Receipt receipt;
#define PAGE(entries, receipt) ErgoptiTrace_Page(&room.state, OWNER, TOKEN, 1, 0, 1, entries, 1, receipt)
	CHECK(PAGE(&room.before[1], &receipt) == OK);
	CHECK(PAGE(&room.after[0], &receipt) == OK);
	CHECK(PAGE((ErgoptiTrace_Entry *)((char *)&room.before[1] + 8), &receipt) == INVALID);
	CHECK(PAGE((ErgoptiTrace_Entry *)((char *)&room.after[0] - 8), &receipt) == INVALID);
	CHECK(PAGE((ErgoptiTrace_Entry *)&room.state, &receipt) == INVALID);
	CHECK(PAGE(&room.after[1], (ErgoptiTrace_Receipt *)&room.state) == INVALID);
	CHECK(PAGE(answer.before, &answer.receipt) == OK);
	CHECK(PAGE(answer.after, &answer.receipt) == OK);
	CHECK(PAGE((ErgoptiTrace_Entry *)((char *)answer.before + 8), &answer.receipt) == INVALID);
	CHECK(PAGE((ErgoptiTrace_Entry *)((char *)answer.after - 8), &answer.receipt) == INVALID);
	/* A page of nothing covers nothing, wherever it would stand. */
	CHECK(ErgoptiTrace_Page(&room.state, OWNER, TOKEN, 1, 0, 0, room.state.entries, 0, &receipt) == OK);
}

static const CCase tests[] = {
		{"who calls", who_calls},
		{"only a new trace", only_a_new_trace},
		{"one session after another", one_session_after_another},
		{"an observation at each limit", an_observation_at_each_limit},
		{"a full room", a_full_room},
		{"counters at their end", counters_at_their_end},
		{"pages", pages},
		{"a page over the trace", a_page_over_the_trace}
	};
RUN_CASES(tests)
