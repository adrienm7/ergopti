// apps/ergoptia/src/windows/tests/unit/platform/native/key_press_ledger_test.c
/*
 * MODULE: Key Press Ledger Tests
 * DESCRIPTION:
 * The ledger tells tap-hold which key is really down, though its press was
 * suppressed, captured or replayed. A key it believes held for ever types with
 * a modifier nobody touches: each edge, from each origin, with each fate, on a
 * key in each state, and what a full ledger or a missed release leaves.
 */
#include "c_cases.h"
#include "key_press_ledger.h"

enum { KEY = 0x1E, OTHER = 0x1F };
#define COUNT(table) (sizeof(table) / sizeof(table[0]))
#define REAL ERGOPTI_LEDGER_REAL_DOWN
#define HIDDEN ERGOPTI_LEDGER_HIDDEN
#define SYSTEM ERGOPTI_LEDGER_SYSTEM_DOWN
#define PHYSICAL ERGOPTI_LEDGER_ORIGIN_PHYSICAL
#define REPLAY ERGOPTI_LEDGER_ORIGIN_REPLAY
#define PASSED ERGOPTI_LEDGER_PASSED
#define CONSUMED ERGOPTI_LEDGER_CONSUMED
#define CAPTURED ERGOPTI_LEDGER_CAPTURED

static ErgoptiLedger g_ledger;

/* The public promise of the flags: other code reads these numbers. */
static void the_flags(void)
{
	CHECK(REAL == 1 && HIDDEN == 2 && SYSTEM == 4 && ERGOPTI_LEDGER_PUBLIC_FLAGS == 7);
}

static void edge(uint16_t sc, bool up, ErgoptiLedger_Origin origin, ErgoptiLedger_Disposition fate)
{
	ErgoptiLedger_ObserveBefore(&g_ledger, sc, up, origin);
	if (origin == PHYSICAL) ErgoptiLedger_ObserveAfter(&g_ledger, sc, up, fate);
}
static uint32_t flags(uint16_t sc, bool owed)
{
	uint64_t sequence = 99;
	uint32_t found = ErgoptiLedger_Query(&g_ledger, sc, owed, &sequence);
	CHECK((sequence != 0) == ((found & REAL) != 0));
	return found;
}
static uint64_t number(uint16_t sc)
{
	uint64_t sequence = 99;
	(void)ErgoptiLedger_Query(&g_ledger, sc, true, &sequence);
	return sequence;
}

static void where_an_edge_comes_from(void)
{
	static const struct { uint32_t scan; bool injected, lower, marker; ErgoptiLedger_Origin origin; } rows[] = {
		{0x1D, false, false, false, ERGOPTI_LEDGER_ORIGIN_PHYSICAL}, {0xFF, false, false, false, ERGOPTI_LEDGER_ORIGIN_PHYSICAL},
		/* The Ctrl Windows adds to AltGr, and any other bit above the byte. */
		{0x21D, false, false, false, ERGOPTI_LEDGER_ORIGIN_SYSTEM}, {0x100, false, false, false, ERGOPTI_LEDGER_ORIGIN_SYSTEM},
		{0x8000, false, false, false, ERGOPTI_LEDGER_ORIGIN_SYSTEM}, {0x10000, false, false, false, ERGOPTI_LEDGER_ORIGIN_PHYSICAL},
		{0x1D, true, false, false, ERGOPTI_LEDGER_ORIGIN_IGNORED}, {0x1D, true, false, true, ERGOPTI_LEDGER_ORIGIN_REPLAY},
		{0x21D, true, false, true, ERGOPTI_LEDGER_ORIGIN_REPLAY},
		/* A mark is only a number: a weaker program can write it. */
		{0x1D, true, true, true, ERGOPTI_LEDGER_ORIGIN_IGNORED}, {0x1D, false, true, false, ERGOPTI_LEDGER_ORIGIN_IGNORED},
		{0x1D, false, false, true, ERGOPTI_LEDGER_ORIGIN_PHYSICAL}
	};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("row %zu", index);
		CHECK(ErgoptiLedger_Classify(rows[index].scan, rows[index].injected, rows[index].lower, rows[index].marker) == rows[index].origin);
	}
}

/* One key through its whole life, for each fate of its press and of its release. */
static void each_fate(void)
{
	static const struct { ErgoptiLedger_Disposition down, up; uint32_t held, after, owed; } rows[] = {
		/* flags while held; after the release; after it, while a replay is still owed */
		{PASSED, PASSED, REAL, 0, 0}, {PASSED, CONSUMED, REAL, 0, 0}, {PASSED, CAPTURED, REAL, 0, 0},
		{CONSUMED, PASSED, REAL | HIDDEN, 0, 0}, {CONSUMED, CONSUMED, REAL | HIDDEN, 0, 0},
		{CONSUMED, CAPTURED, REAL | HIDDEN, 0, REAL | HIDDEN}, {CAPTURED, PASSED, REAL | HIDDEN, 0, 0},
		{CAPTURED, CONSUMED, REAL | HIDDEN, 0, 0}, {CAPTURED, CAPTURED, REAL | HIDDEN, 0, REAL | HIDDEN}
	};
	for (size_t index = 0; index < COUNT(rows); ++index)
		for (int fake = 0; fake < 2; ++fake) {
			ROW("row %zu, fake %d", index, fake);
			uint32_t alias = fake ? SYSTEM : 0;
			ErgoptiLedger_Reset(&g_ledger);
			if (fake) edge(KEY, false, ERGOPTI_LEDGER_ORIGIN_SYSTEM, PASSED);
			CHECK(flags(KEY, true) == alias && number(KEY) == 0);
			edge(KEY, false, PHYSICAL, rows[index].down);
			CHECK(flags(KEY, false) == (rows[index].held | alias));
			CHECK(number(KEY) == 1);
			edge(KEY, true, PHYSICAL, rows[index].up);
			CHECK(flags(KEY, true) == (rows[index].owed | alias));
			CHECK(flags(KEY, false) == (rows[index].after | alias));
			/* Once nothing is owed, it is over for good. */
			CHECK(flags(KEY, true) == (rows[index].after | alias));
			if (fake) edge(KEY, true, ERGOPTI_LEDGER_ORIGIN_SYSTEM, PASSED);
			CHECK(flags(KEY, true) == rows[index].after);
		}
}

/* Before the owner decides, the next hook may already ask. */
static void what_is_known_before_the_fate(void)
{
	ErgoptiLedger_Reset(&g_ledger);
	ErgoptiLedger_ObserveBefore(&g_ledger, KEY, false, PHYSICAL);
	CHECK(flags(KEY, false) == REAL);
	ErgoptiLedger_ObserveBefore(&g_ledger, KEY, true, PHYSICAL);
	CHECK(flags(KEY, false) == 0);
	edge(KEY, false, PHYSICAL, CONSUMED);
	ErgoptiLedger_ObserveBefore(&g_ledger, KEY, true, PHYSICAL);
	CHECK(flags(KEY, false) == (REAL | HIDDEN));
	/* The fate of a key the ledger never met is nothing. */
	ErgoptiLedger_Reset(&g_ledger);
	ErgoptiLedger_ObserveAfter(&g_ledger, KEY, false, CONSUMED);
	ErgoptiLedger_ObserveAfter(&g_ledger, KEY, true, CAPTURED);
	CHECK(flags(KEY, true) == 0);
}

/* What the system adds may have been kept back as well: once let go, it is no key down. */
static void a_fake_key_kept_back(void)
{
	ErgoptiLedger_Reset(&g_ledger);
	ErgoptiLedger_ObserveBefore(&g_ledger, 0x1D, false, ERGOPTI_LEDGER_ORIGIN_SYSTEM);
	ErgoptiLedger_ObserveAfter(&g_ledger, 0x1D, false, CONSUMED);
	CHECK(ErgoptiLedger_IsDownAny(&g_ledger, 0x1D));
	ErgoptiLedger_ObserveBefore(&g_ledger, 0x1D, true, ERGOPTI_LEDGER_ORIGIN_SYSTEM);
	CHECK(!ErgoptiLedger_IsDownAny(&g_ledger, 0x1D));
	/* A release captured of a key that was never hidden owes nothing: its place is free again. */
	ErgoptiLedger_Reset(&g_ledger);
	edge(0x1D, false, ERGOPTI_LEDGER_ORIGIN_SYSTEM, PASSED);
	edge(0x1D, false, PHYSICAL, PASSED);
	edge(0x1D, true, PHYSICAL, CAPTURED);
	edge(0x1D, true, ERGOPTI_LEDGER_ORIGIN_SYSTEM, PASSED);
	CHECK(g_ledger.slots[0].state == 0);
}

/* The captured press goes out again later: the key is let go when its replay is. */
static void a_replayed_press(void)
{
	ErgoptiLedger_Reset(&g_ledger);
	edge(KEY, false, PHYSICAL, CAPTURED);
	edge(KEY, true, PHYSICAL, CAPTURED);
	edge(KEY, false, REPLAY, PASSED);
	CHECK(flags(KEY, false) == (REAL | HIDDEN) && number(KEY) == 1);
	edge(KEY, true, REPLAY, PASSED);
	CHECK(flags(KEY, true) == 0);
	/* A replay alone is a press AutoHotkey did not see. */
	edge(KEY, false, REPLAY, PASSED);
	CHECK(flags(KEY, true) == (REAL | HIDDEN) && number(KEY) == 2);
	edge(KEY, false, ERGOPTI_LEDGER_ORIGIN_SYSTEM, PASSED);
	edge(KEY, true, REPLAY, PASSED);
	CHECK(flags(KEY, true) == SYSTEM);
	/* The user pressed it again before the replay of its release. */
	ErgoptiLedger_Reset(&g_ledger);
	edge(KEY, false, PHYSICAL, CAPTURED);
	edge(KEY, true, PHYSICAL, CAPTURED);
	edge(KEY, false, PHYSICAL, PASSED);
	CHECK(flags(KEY, false) == (REAL | HIDDEN));
	/* Another program presses no key. */
	ErgoptiLedger_Reset(&g_ledger);
	edge(KEY, false, ERGOPTI_LEDGER_ORIGIN_IGNORED, PASSED);
	CHECK(flags(KEY, true) == 0);
	edge(KEY, false, PHYSICAL, PASSED);
	edge(KEY, true, ERGOPTI_LEDGER_ORIGIN_IGNORED, PASSED);
	CHECK(flags(KEY, true) == REAL);
}

static void the_order_of_the_presses(void)
{
	ErgoptiLedger_Reset(&g_ledger);
	edge(KEY, false, PHYSICAL, PASSED);
	edge(OTHER, false, PHYSICAL, PASSED);
	edge(KEY, false, PHYSICAL, PASSED);
	CHECK(number(KEY) == 1 && number(OTHER) == 2);
	edge(KEY, true, PHYSICAL, PASSED);
	CHECK(number(KEY) == 0 && flags(OTHER, false) == REAL);
	edge(KEY, false, PHYSICAL, PASSED);
	CHECK(number(KEY) == 3);
	/* What the system adds has no number of its own. */
	edge(0x1D, false, ERGOPTI_LEDGER_ORIGIN_SYSTEM, PASSED);
	CHECK(number(0x1D) == 0);
	edge(0x1D, false, PHYSICAL, PASSED);
	CHECK(number(0x1D) == 4);
	/* The same key, extended or not, is two keys. */
	CHECK(flags(0x11D, false) == 0);
}

/* As many keys as it holds, and one more, which is counted and not guessed. */
static void a_full_ledger(void)
{
	ErgoptiLedger_Reset(&g_ledger);
	for (uint16_t key = 1; key <= 32; ++key) edge(key, false, PHYSICAL, PASSED);
	CHECK(g_ledger.overflowed == 0);
	edge(33, false, PHYSICAL, PASSED);
	CHECK(g_ledger.overflowed == 1 && flags(33, true) == 0);
	edge(33, true, PHYSICAL, PASSED);
	CHECK(g_ledger.overflowed == 1);
	/* A key it knows needs no room, the last one included. */
	edge(32, false, PHYSICAL, PASSED);
	CHECK(g_ledger.overflowed == 1 && number(32) == 32 && number(1) == 1);
	edge(32, true, PHYSICAL, PASSED);
	edge(33, false, PHYSICAL, PASSED);
	CHECK(flags(33, true) == REAL && number(33) == 33 && g_ledger.overflowed == 1);
	/* A place used again forgets the number of its last key. */
	edge(33, true, PHYSICAL, PASSED);
	edge(34, false, ERGOPTI_LEDGER_ORIGIN_SYSTEM, PASSED);
	CHECK(number(34) == 0 && g_ledger.slots[31].sequence == 0);
	ErgoptiLedger_Reset(&g_ledger);
	CHECK(g_ledger.overflowed == 0 && g_ledger.next_sequence == 0 && flags(1, true) == 0);
}

/* Windows takes the keyboard after Ctrl+Alt+Del: no hook sees the keys let go. */
static void the_secure_desktop(void)
{
	static const struct { const char *what; uint16_t first, second, last; bool lets_go; } rows[] = {
		{"left Ctrl, left Alt", 0x1D, 0x38, 0x153, true}, {"right Ctrl, right Alt", 0x11D, 0x138, 0x153, true},
		{"left Ctrl, right Alt", 0x1D, 0x138, 0x153, true}, {"right Ctrl, left Alt", 0x11D, 0x38, 0x153, true},
		{"the Delete of the digits", 0x1D, 0x38, 0x53, true}, {"no Alt", 0x1D, 0x2A, 0x153, false},
		{"no Ctrl", 0x2A, 0x38, 0x153, false}, {"another key", 0x1D, 0x38, 0x52, false}
	};
	for (size_t index = 0; index < COUNT(rows); ++index)
		for (int fake = 0; fake < 2; ++fake) {
			ROW("%s, fake %d", rows[index].what, fake);
			ErgoptiLedger_Reset(&g_ledger);
			edge(rows[index].first, false, fake ? ERGOPTI_LEDGER_ORIGIN_SYSTEM : PHYSICAL, PASSED);
			edge(rows[index].second, false, PHYSICAL, CONSUMED);
			ErgoptiLedger_ObserveBefore(&g_ledger, rows[index].last, false, PHYSICAL);
			CHECK((flags(rows[index].first, true) == 0) == rows[index].lets_go);
			CHECK((flags(rows[index].second, true) == 0) == rows[index].lets_go);
			CHECK((flags(rows[index].last, true) == 0) == rows[index].lets_go);
			/* The numbers go on, so an older press never looks younger. */
			edge(KEY, false, PHYSICAL, PASSED);
			CHECK(number(KEY) == (uint64_t)(rows[index].lets_go ? 3 : 4) - (uint64_t)fake);
		}
	/* A replayed Delete, or one that goes up, opens nothing. */
	ErgoptiLedger_Reset(&g_ledger);
	edge(0x1D, false, PHYSICAL, PASSED);
	edge(0x38, false, PHYSICAL, PASSED);
	edge(0x153, false, REPLAY, PASSED);
	edge(0x153, true, PHYSICAL, PASSED);
	edge(0x153, false, ERGOPTI_LEDGER_ORIGIN_SYSTEM, PASSED);
	CHECK(flags(0x1D, true) == REAL && flags(0x38, true) == REAL);
	/* A Ctrl let go does not count, though its replay is still owed to nobody. */
	edge(0x1D, true, PHYSICAL, PASSED);
	edge(0x153, false, PHYSICAL, PASSED);
	CHECK(flags(0x38, true) == REAL);
	CHECK(!ErgoptiLedger_IsDownAny(&g_ledger, 0x1D) && ErgoptiLedger_IsDownAny(&g_ledger, 0x38));
}

static const CCase tests[] = {
		{"the flags", the_flags},
		{"where an edge comes from", where_an_edge_comes_from},
		{"each fate", each_fate},
		{"what is known before the fate", what_is_known_before_the_fate},
		{"a fake key kept back", a_fake_key_kept_back},
		{"a replayed press", a_replayed_press},
		{"the order of the presses", the_order_of_the_presses},
		{"a full ledger", a_full_ledger},
		{"the secure desktop", the_secure_desktop}
	};
RUN_CASES(tests)
