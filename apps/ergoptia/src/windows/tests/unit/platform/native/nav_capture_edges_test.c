// apps/ergoptia/src/windows/tests/unit/platform/native/nav_capture_edges_test.c

/*
 * MODULE: Edges of the Terminal Capture
 * DESCRIPTION:
 * While text is written to a terminal, the real keys wait in a queue and are
 * replayed after it. No key may be lost, doubled or taken for another: these cases
 * state what the queue keeps of each one, what it refuses to promise, and what
 * keeps the hook installed until it is paid.
 */
#include "nav_edges_fixture.h"

/* =================================== */
/* ======= 1/ Terminal Capture ======= */
/* =================================== */

enum { ROUTES_OWNER = 700, LAYOUT = 81, GENERATION = 5 };
enum { SCAN_A = 0x1E, SCAN_SHIFT = 0x2A, SCAN_LAYER = 0x3B, SCAN_CAPS = 0x3A, SCAN_ENTER = 0x1C, SCAN_UNKNOWN = 0x2C };
enum { OK = 0, UNREGISTERED = 1, UNSUPPORTED = 2, NOT_INITIALIZED = -2, STALE = -8, ORPHAN = -10 };
enum { ACCENT = 7, CAPTURING = 1, FAULTED = 4, FULL = 8192 };

/* An owner that follows the keys of a small layout; the capture is not begun. */
static void begin_routes(void)
{
	static const ErgoptiReplay_Route routes[] = {
		{.recipe_id = 1, .route_id = 1, .code = SCAN_A, .axis = 2, .kind = ERGOPTI_REPLAY_CHARACTER, .target_scan = 0x30},
		{.recipe_id = 2, .route_id = 2, .code = SCAN_SHIFT, .axis = 2, .kind = ERGOPTI_REPLAY_MODIFIER, .target_scan = SCAN_SHIFT, .effective_modifiers_lr = LSHIFT},
		{.recipe_id = 3, .route_id = 3, .code = SCAN_LAYER, .axis = 2, .kind = ERGOPTI_REPLAY_PREFIX, .prefix_bit = 1},
		{.recipe_id = 4, .route_id = 4, .code = SCAN_ENTER, .axis = 2, .kind = ERGOPTI_REPLAY_CHARACTER, .target_scan = SCAN_ENTER},
		{.recipe_id = 5, .route_id = 5, .code = 0x100 | SCAN_ENTER, .axis = 2, .kind = ERGOPTI_REPLAY_CHARACTER, .target_scan = SCAN_ENTER},
		{.recipe_id = 6, .route_id = 6, .code = 0xB3, .axis = 1, .kind = ERGOPTI_REPLAY_CHARACTER, .target_vk = 0xB3}};
	begin();
	CHECK(ErgoptiReplay_Initialize(&S->terminal_routes, ROUTES_OWNER) == 0);
	CHECK(ErgoptiReplay_Register(&S->terminal_routes, ROUTES_OWNER, GENERATION, LAYOUT, routes, COUNT(routes)) == 0);
}
static void begin_capture(void)
{
	begin_routes();
	S->terminal_phase = CAPTURING;
}
static void end_routes(void)
{
	CHECK(ErgoptiReplay_Dispose(&S->terminal_routes, ROUTES_OWNER) == 0);
}

static bool capture(WPARAM message, KBDLLHOOKSTRUCT event)
{
	soil();
	return NavCaptureTerminalEventLocked(S, message, &event);
}
static bool press(uint16_t vk, uint16_t scan) { return capture(WM_KEYDOWN, (KBDLLHOOKSTRUCT){.vkCode = vk, .scanCode = scan}); }
static bool release(uint16_t vk, uint16_t scan) { return capture(WM_KEYUP, (KBDLLHOOKSTRUCT){.vkCode = vk, .scanCode = scan}); }
static const NavTerminalKeyEdge *edge(int index) { return &S->terminal_events[index]; }

/* Only a real key of a known message can wait: what is sent passes, and nothing is noted. */
static void capture_scope(void)
{
	const struct { const char *what; WPARAM message; DWORD flags; int kind; } rows[] = {
		{"a press", WM_KEYDOWN, 0, DOWN}, {"a press with Alt", WM_SYSKEYDOWN, 0, DOWN},
		{"a release", WM_KEYUP, 0, UP}, {"a release with Alt", WM_SYSKEYUP, 0, UP},
		{"a sent press", WM_KEYDOWN, LLKHF_INJECTED, 0}, {"a lower integrity press", WM_KEYDOWN, LLKHF_LOWER_IL_INJECTED, 0},
		{"both marks", WM_KEYDOWN, LLKHF_INJECTED | LLKHF_LOWER_IL_INJECTED, 0},
		{"a character message", 0x102, 0, 0}, {"no message", 0, 0, 0}, {"a system character", 0x106, 0, 0}};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		begin_capture();
		remember();
		CHECK(capture(rows[index].message, (KBDLLHOOKSTRUCT){.vkCode = 'A', .scanCode = SCAN_A, .flags = rows[index].flags}) == (rows[index].kind != 0));
		if (rows[index].kind == 0) CHECK(unchanged());
		else {
			CHECK(S->terminal_queued == 1 && edge(0)->key_up == (rows[index].kind == UP));
			CHECK(edge(0)->route.event.key_up == (rows[index].kind == UP) && !edge(0)->route.event.repeat);
		}
		end_routes();
	}
	begin_capture();
	remember();
	CHECK(!NavCaptureTerminalEventLocked(S, WM_KEYDOWN, NULL));
	CHECK(unchanged());
	end_routes();
}

/* The key as Windows gave it, beside the one the routes read. */
static void captured_edge(void)
{
	const struct { const char *what; KBDLLHOOKSTRUCT event; uint16_t vk, sc; uint8_t extended; uint16_t scan; int32_t status; } rows[] = {
		{"a letter", {.vkCode = 'A', .scanCode = SCAN_A, .time = 90}, 'A', SCAN_A, 0, SCAN_A, OK},
		{"an extended key", {.vkCode = 0x0D, .scanCode = SCAN_ENTER, .flags = LLKHF_EXTENDED, .time = 91}, 0x0D, SCAN_ENTER, 1, 0x11C, OK},
		{"bits above the scan byte", {.vkCode = 'A', .scanCode = 0x200 | SCAN_A, .time = 92}, 'A', SCAN_A, 0, SCAN_A, OK},
		{"no scan code", {.vkCode = 0xB3, .time = 93}, 0xB3, 0, 0, 0, OK},
		{"extended without a scan code", {.vkCode = 0xB3, .flags = LLKHF_EXTENDED, .time = 94}, 0xB3, 0, 1, 0, OK}};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		begin_capture();
		S->terminal_next_sequence = 20;
		/* The place still holds the edge of an earlier capture. */
		memset(&S->terminal_events[0], 0xA5, sizeof(S->terminal_events[0]));
		CHECK(capture(WM_KEYDOWN, rows[index].event));
		CHECK(S->terminal_queued == 1 && S->terminal_next_sequence == 21);
		CHECK(edge(0)->vk == rows[index].vk && edge(0)->sc == rows[index].sc && edge(0)->extended == rows[index].extended);
		CHECK(edge(0)->reserved[0] == 0 && edge(0)->reserved[1] == 0);
		CHECK(edge(0)->sequence == 21 && edge(0)->down_sequence == 21);
		CHECK(!edge(0)->output_settled && !edge(0)->raw_forbidden);
		const ErgoptiReplay_Event *seen = &edge(0)->route.event;
		CHECK(seen->vk == rows[index].vk && seen->scan == rows[index].scan && seen->timestamp == 90 + index);
		CHECK(seen->origin == ERGOPTI_REPLAY_PHYSICAL && seen->source_id == 1 && !seen->repeat && !seen->key_up);
		CHECK(edge(0)->route.status == rows[index].status && edge(0)->route.route_generation == GENERATION);
		CHECK(S->terminal_phase == CAPTURING && S->last_os_error == 0);
		end_routes();
	}
}

/* A repeat and a release name the press they belong to. */
static void press_instances(void)
{
	begin_capture();
	CHECK(press('A', SCAN_A) && press(0x0D, SCAN_ENTER));
	CHECK(capture(WM_KEYDOWN, (KBDLLHOOKSTRUCT){.vkCode = 0x0D, .scanCode = SCAN_ENTER, .flags = LLKHF_EXTENDED}));
	/* The layout changed meanwhile: the scan code still tells the key. */
	CHECK(press('Q', SCAN_A) && release('Q', SCAN_A) && press('A', SCAN_A));
	CHECK(capture(WM_KEYUP, (KBDLLHOOKSTRUCT){.vkCode = 0x0D, .scanCode = SCAN_ENTER, .flags = LLKHF_EXTENDED}));
	CHECK(release(0x0D, SCAN_ENTER) && release(0x0D, SCAN_ENTER));
	CHECK(press(0xB3, 0) && press(0xB3, 0) && release(0xB3, 0));
	static const struct { uint64_t press; bool repeat; int32_t status; } edges[] = {
		{1, false, OK}, {2, false, OK}, {3, false, OK}, {1, true, OK}, {1, false, OK}, {6, false, OK},
		{3, false, OK}, {2, false, OK}, {0, false, ORPHAN}, {10, false, OK}, {10, true, OK}, {10, false, OK}};
	CHECK(S->terminal_queued == COUNT(edges));
	for (size_t index = 0; index < COUNT(edges); ++index) {
		ROW("edge %zu", index);
		CHECK(edge(index)->sequence == index + 1 && edge(index)->down_sequence == edges[index].press);
		CHECK(edge(index)->route.event.repeat == edges[index].repeat && edge(index)->route.status == edges[index].status);
		CHECK(!edge(index)->output_settled && !edge(index)->raw_forbidden);
	}
	CHECK(release('A', SCAN_A));
	/* With every key up, no press is remembered. */
	for (int slot = 0; slot < 64; ++slot) CHECK(S->terminal_down_sequences[slot] == 0);
	end_routes();
}

/* The hold of another source, or of another key, is not this press. */
static void foreign_holds(void)
{
	static const ErgoptiReplay_Hold same = {.active = 1, .origin = 1, .source_id = 1, .vk = 'A', .scan = SCAN_A};
	const struct { const char *what; ErgoptiReplay_Hold hold; uint16_t vk, scan; bool repeat; } rows[] = {
		{"the same press", same, 'A', SCAN_A, true},
		{"released", WITH(same, s.active = 0), 'A', SCAN_A, false},
		{"a replay", WITH(same, s.origin = 2), 'A', SCAN_A, false},
		{"another keyboard", WITH(same, s.source_id = 2), 'A', SCAN_A, false},
		{"another scan code", WITH(same, s.scan = SCAN_ENTER), 'A', SCAN_A, false},
		{"held without a scan code", WITH(same, s.scan = 0), 'A', SCAN_A, false},
		{"pressed without a scan code", same, 'A', 0, false},
		{"neither has one", WITH(same, s.scan = 0), 'A', 0, true},
		{"neither has one, another key", WITH(same, s.scan = 0), 'B', 0, false}};
	for (size_t index = 0; index < COUNT(rows); ++index)
		for (int slot = 0; slot < 64; slot += 63) {
			ROW("%s, slot %d", rows[index].what, slot);
			begin_capture();
			S->terminal_routes.holds[slot] = rows[index].hold;
			S->terminal_down_sequences[slot] = 9;
			S->terminal_next_sequence = 50;
			CHECK(press(rows[index].vk, rows[index].scan));
			CHECK(edge(0)->route.event.repeat == rows[index].repeat);
			CHECK(edge(0)->down_sequence == (rows[index].repeat ? 9 : edge(0)->route.status == OK ? 51 : 0));
			if (rows[index].hold.active) CHECK(S->terminal_down_sequences[slot] == 9);
			end_routes();
		}

	/* The plan of the output stands after the holds, and is not one of them. */
	begin_capture();
	memcpy(PAST(S->terminal_routes.holds), &same, offsetof(ErgoptiReplay_Hold, route));
	CHECK(press('A', SCAN_A));
	CHECK(!edge(0)->route.event.repeat && edge(0)->down_sequence == 1);
	end_routes();

	/* Two keys share this virtual key: each press is kept at its own hold. */
	begin_capture();
	S->terminal_routes.holds[0] = (ErgoptiReplay_Hold){.active = 1, .origin = 2, .source_id = 1, .vk = 0x0D, .scan = SCAN_ENTER};
	S->terminal_routes.holds[1] = (ErgoptiReplay_Hold){.active = 1, .origin = 1, .source_id = 2, .vk = 0x0D, .scan = SCAN_ENTER};
	S->terminal_routes.holds[2] = (ErgoptiReplay_Hold){.active = 1, .origin = 1, .source_id = 1, .vk = 0x0D, .scan = 0x11C};
	S->terminal_routes.holds[4] = (ErgoptiReplay_Hold){.active = 1, .origin = 1, .source_id = 1, .vk = 'Z', .scan = SCAN_UNKNOWN};
	S->terminal_transformed_down[3] = 5;
	CHECK(press(0x0D, SCAN_ENTER));
	for (int slot = 0; slot < 64; ++slot) CHECK(S->terminal_down_sequences[slot] == (slot == 3 ? 1 : 0));
	CHECK(S->terminal_transformed_down[3] == 0);
	end_routes();
}

/* A key whose text already left: its release is settled, and no raw repeat may follow. */
static void transformed_keys(void)
{
	begin_capture();
	CHECK(press('A', SCAN_A) && press(0x0D, SCAN_ENTER));
	S->terminal_transformed_down[0] = 1;
	CHECK(press('A', SCAN_A) && press(0x0D, SCAN_ENTER) && release(0x0D, SCAN_ENTER) && release('A', SCAN_A) && press('A', SCAN_A));
	static const struct { bool settled, forbidden; } edges[] = {
		{false, false}, {false, false}, {false, true}, {false, false}, {false, false}, {true, false}, {false, false}};
	for (size_t index = 0; index < COUNT(edges); ++index) {
		ROW("edge %zu", index);
		CHECK(edge(index)->output_settled == edges[index].settled && edge(index)->raw_forbidden == edges[index].forbidden);
	}
	CHECK(S->terminal_transformed_down[0] == 0 && S->terminal_down_sequences[0] == 7);
	end_routes();
}

/* Without a capture the key passes, but its hold and the doubts it raises are known. */
static void watched_outside_capture(void)
{
	begin_routes();
	CHECK(!press(VK_LSHIFT, SCAN_SHIFT));
	CHECK(S->terminal_routes.holds[0].active && S->terminal_queued == 0 && S->terminal_next_sequence == 0);
	CHECK(S->terminal_down_sequences[0] == 0 && S->terminal_phase == 0);
	S->terminal_phase = CAPTURING;
	CHECK(press(VK_LSHIFT, SCAN_SHIFT));
	CHECK(edge(0)->route.event.repeat && edge(0)->down_sequence == 0);
	CHECK(edge(0)->route.modifiers_lr_before == LSHIFT);
	S->terminal_phase = 0;
	S->terminal_queued = 0;
	CHECK(!release(VK_LSHIFT, SCAN_SHIFT));
	CHECK(!S->terminal_routes.holds[0].active);
	/* No capture, no sequence to run out of. */
	S->terminal_next_sequence = UINT64_MAX;
	CHECK(!press('A', SCAN_A));
	CHECK(S->terminal_phase == 0 && S->last_os_error == 0);
	end_routes();
}

/* A release whose time is refused changes nothing of its press. */
static void stale_release(void)
{
	begin_capture();
	CHECK(capture(WM_KEYDOWN, (KBDLLHOOKSTRUCT){.vkCode = 'A', .scanCode = SCAN_A, .time = 100}));
	S->terminal_transformed_down[0] = 1;
	CHECK(capture(WM_KEYUP, (KBDLLHOOKSTRUCT){.vkCode = 'A', .scanCode = SCAN_A, .time = 99}));
	CHECK(edge(1)->route.status == STALE && edge(1)->down_sequence == 1 && edge(1)->output_settled);
	CHECK(S->terminal_down_sequences[0] == 1 && S->terminal_transformed_down[0] == 1 && S->terminal_routes.holds[0].active);
	CHECK(!S->terminal_routes_uncertain);
	/* The snapshot tells its refusal and the key, and no more. */
	ErgoptiReplay_Snapshot expected = {.status = STALE,
		.event = {.timestamp = 99, .source_id = 1, .vk = 'A', .scan = SCAN_A, .origin = 1, .key_up = 1}};
	CHECK(memcmp(&edge(1)->route, &expected, sizeof(expected)) == 0);
	CHECK(capture(WM_KEYUP, (KBDLLHOOKSTRUCT){.vkCode = 'A', .scanCode = SCAN_A, .time = 100}));
	CHECK(edge(2)->route.status == OK && S->terminal_down_sequences[0] == 0 && S->terminal_transformed_down[0] == 0);
	end_routes();
}

/* A key is kept in full even where no route can say what it types. */
static void capture_without_routes(void)
{
	begin();
	S->terminal_phase = CAPTURING;
	CHECK(press('A', SCAN_A));
	ErgoptiReplay_Snapshot expected = {.status = NOT_INITIALIZED, .event = {.source_id = 1, .vk = 'A', .scan = SCAN_A, .origin = 1}};
	CHECK(memcmp(&edge(0)->route, &expected, sizeof(expected)) == 0);
	CHECK(edge(0)->vk == 'A' && edge(0)->sequence == 1 && edge(0)->down_sequence == 0);
	CHECK(S->terminal_routes_uncertain == 1);
	/* A repeat of a hold without its press says so, and takes no new one. */
	CHECK(S->terminal_down_sequences[0] == 0);
}

/* A doubt about Caps, a modifier or a missed press leaves no character trusted. */
static void doubts(void)
{
	enum { NONE, CAPS, MODIFIERS, ROUTES };
	const struct { const char *what; int doubt; uint16_t vk, scan; DWORD time; int32_t status; } rows[] = {
		{"a letter", NONE, 'A', SCAN_A, 10, OK},
		{"an unknown key", NONE, 'Z', SCAN_UNKNOWN, 10, UNREGISTERED},
		{"a letter, Caps in doubt", CAPS, 'A', SCAN_A, 10, UNSUPPORTED},
		{"a modifier, Caps in doubt", CAPS, VK_LSHIFT, SCAN_SHIFT, 10, OK},
		{"a layer, Caps in doubt", CAPS, 0x70, SCAN_LAYER, 10, OK},
		{"an unknown key, Caps in doubt", CAPS, 'Z', SCAN_UNKNOWN, 10, UNSUPPORTED},
		{"a stale letter, Caps in doubt", CAPS, 'A', SCAN_A, 4, STALE},
		{"a letter, a modifier in doubt", MODIFIERS, 'A', SCAN_A, 10, UNSUPPORTED},
		{"a modifier, another in doubt", MODIFIERS, VK_LSHIFT, SCAN_SHIFT, 10, OK},
		{"a layer, a modifier in doubt", MODIFIERS, 0x70, SCAN_LAYER, 10, OK},
		{"a letter after a missed press", ROUTES, 'A', SCAN_A, 10, UNSUPPORTED},
		{"a modifier after a missed press", ROUTES, VK_LSHIFT, SCAN_SHIFT, 10, OK},
		{"a layer after a missed press", ROUTES, 0x70, SCAN_LAYER, 10, OK},
		{"an unknown key after a missed press", ROUTES, 'Z', SCAN_UNKNOWN, 10, UNREGISTERED}};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		begin_capture();
		S->terminal_clock_started = 1;
		S->terminal_clock_tick = 5;
		S->terminal_caps_uncertain = rows[index].doubt == CAPS;
		S->terminal_modifiers_uncertain = rows[index].doubt == MODIFIERS;
		S->terminal_routes_uncertain = rows[index].doubt == ROUTES;
		CHECK(capture(WM_KEYDOWN, (KBDLLHOOKSTRUCT){.vkCode = rows[index].vk, .scanCode = rows[index].scan, .time = rows[index].time}));
		CHECK(edge(0)->route.status == rows[index].status);
		CHECK(edge(0)->down_sequence == (rows[index].status == OK ? 1 : 0));
		/* A press nobody could follow leaves the next ones in doubt. */
		CHECK(S->terminal_routes_uncertain == (rows[index].doubt == ROUTES || rows[index].status != OK));
		CHECK(S->terminal_caps_uncertain == (rows[index].doubt == CAPS));
		end_routes();
	}
}

/* Pressing Caps Lock is what turns the case of letters; letting it go does not. */
static void caps_lock(void)
{
	begin_capture();
	CHECK(release(VK_CAPITAL, SCAN_CAPS));
	CHECK(!S->terminal_caps_uncertain && !S->terminal_routes_uncertain);
	CHECK(press('A', SCAN_A));
	CHECK(!S->terminal_caps_uncertain);
	CHECK(press(VK_CAPITAL, SCAN_CAPS));
	CHECK(S->terminal_caps_uncertain == 1 && edge(2)->route.status == UNSUPPORTED);
	end_routes();
}

/* Room for 8192 keys, those before the output counted; one more is a fault, not a loss. */
static void capture_room(void)
{
	static const struct { uint32_t prefix, queued; bool fits; } rows[] = {
		{0, 8190, true}, {0, 8191, true}, {0, FULL, false}, {1, 8190, true}, {1, 8191, false}, {8191, 0, true}, {FULL, 0, false}, {3000, 5191, true}, {3000, 5192, false}};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%u before, %u after", rows[index].prefix, rows[index].queued);
		begin_capture();
		S->terminal_prefix_queued = rows[index].prefix;
		S->terminal_queued = rows[index].queued;
		CHECK(press('A', SCAN_A));
		CHECK(S->terminal_prefix_queued == rows[index].prefix);
		CHECK(S->terminal_queued == rows[index].queued + (rows[index].fits ? 1 : 0));
		CHECK(S->terminal_phase == (rows[index].fits ? CAPTURING : FAULTED));
		CHECK(S->terminal_last_os_error == (rows[index].fits ? 0 : ERROR_NOT_ENOUGH_MEMORY));
		CHECK(S->last_os_error == S->terminal_last_os_error);
		CHECK(S->terminal_next_sequence == (rows[index].fits ? 1 : 0));
		if (rows[index].fits) CHECK(edge(rows[index].prefix + rows[index].queued)->vk == 'A');
		end_routes();
	}
}

/* The last number is given; after it nothing can be told apart, so the capture stops. */
static void capture_sequence_end(void)
{
	begin_capture();
	S->terminal_next_sequence = UINT64_MAX - 1;
	CHECK(press('A', SCAN_A));
	CHECK(edge(0)->sequence == UINT64_MAX && S->terminal_phase == CAPTURING);
	remember();
	CHECK(press(0x0D, SCAN_ENTER));
	g_before.terminal_phase = FAULTED;
	g_before.terminal_last_os_error = g_before.last_os_error = ERROR_ARITHMETIC_OVERFLOW;
	CHECK(unchanged());
	end_routes();
}

/* Ticks come from a counter that wraps every 49 days. */
static void lifted_clock(void)
{
	const uint64_t turn = 0x100000000ull;
	const struct { const char *what; bool started; uint64_t epoch; uint32_t last, tick; bool sound; uint64_t time, epoch_after; } rows[] = {
		{"the first", false, 0, 0, 0xFFFFFFFF, true, 0xFFFFFFFF, 0},
		{"the first, whatever was there", false, 0, 900, 5, true, 5, 0},
		{"the same", true, 0, 900, 900, true, 900, 0},
		{"later", true, 0, 900, 901, true, 901, 0},
		{"just under half a turn", true, 0, 900, 900 + 0x7FFFFFFF, true, 900 + 0x7FFFFFFFull, 0},
		{"half a turn", true, 0, 900, 900 + 0x80000000u, false, 900 + 0x80000000ull, 0},
		{"half a turn, in the second one", true, turn, 900, 900 + 0x80000000u, false, 900 + 0x80000000ull, turn},
		{"half a turn, in the third one", true, 2 * turn, 900, 900 + 0x80000000u, false, turn + 900 + 0x80000000ull, 2 * turn},
		{"earlier", true, 0, 900, 899, false, 899, 0},
		{"earlier, in the second turn", true, turn, 900, 899, false, turn + 899, turn},
		{"earlier by half a turn", true, 0, 0x80000005, 5, false, 5, 0},
		{"past the wrap", true, 0, 0x80000006, 5, true, turn + 5, turn},
		{"past the second wrap", true, turn, 0xFFFFFFFF, 0, true, 2 * turn, 2 * turn}};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		uint64_t time = 77;
		ROW("%s", rows[index].what);
		begin();
		S->terminal_clock_started = rows[index].started;
		S->terminal_clock_epoch = rows[index].epoch;
		S->terminal_clock_tick = rows[index].last;
		CHECK(NavLiftTerminalClockLocked(S, rows[index].tick, &time) == rows[index].sound);
		CHECK(time == rows[index].time && S->terminal_clock_epoch == rows[index].epoch_after);
		CHECK(S->terminal_clock_tick == (rows[index].sound ? rows[index].tick : rows[index].last));
		CHECK(S->terminal_clock_started == 1);
	}
}

/* ================================ */
/* ======= 2/ Capture Debts ======= */
/* ================================ */

/* A release goes with its own press still waiting before it. */
static void prefix_owns_release(void)
{
	static const NavTerminalKeyEdge up = {.key_up = 1, .down_sequence = 9};
	const struct { const char *what; NavTerminalKeyEdge asked, before; uint32_t prefix; bool owned; } rows[] = {
		{"its press", up, {.down_sequence = 9}, 3, true},
		{"another press", up, {.down_sequence = 8}, 3, false},
		{"another release", up, {.down_sequence = 9, .key_up = 1}, 3, false},
		{"its press after the output", up, {.down_sequence = 9}, 2, false},
		{"a press", WITH(up, s.key_up = 0), {.down_sequence = 9}, 3, false},
		{"a release without a press", WITH(up, s.down_sequence = 0), {0}, 3, false}};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		begin();
		S->terminal_events[0].down_sequence = S->terminal_events[1].down_sequence = 4;
		S->terminal_events[2] = rows[index].before;
		S->terminal_prefix_queued = rows[index].prefix;
		CHECK(NavTerminalPrefixOwnsUpLocked(S, &rows[index].asked) == rows[index].owned);
	}
}

static void settled_press(void)
{
	static const NavTerminalKeyEdge edges[] = {
		{.down_sequence = 9}, {.down_sequence = 9, .route.event.repeat = 1}, {.down_sequence = 9, .key_up = 1},
		{.down_sequence = 9, .key_up = 1, .route.event.repeat = 1}, {.down_sequence = 5}, {.down_sequence = 0}, {.down_sequence = 9}};
	static const struct { bool settled, forbidden; } after[] = {
		{true, false}, {false, true}, {true, false}, {true, false}, {false, false}, {false, false}, {false, false}};
	begin();
	S->terminal_down_sequences[1] = 5;
	S->terminal_down_sequences[0] = S->terminal_down_sequences[2] = S->terminal_down_sequences[63] = 9;
	memcpy(S->terminal_events, edges, sizeof(edges));
	S->terminal_prefix_queued = 2;
	S->terminal_queued = 4;
	remember();
	NavSettleTerminalDownLocked(S, 0);
	CHECK(unchanged());
	NavSettleTerminalDownLocked(S, 9);
	for (int slot = 0; slot < 64; ++slot)
		CHECK(S->terminal_transformed_down[slot] == (slot == 0 || slot == 2 || slot == 63 ? 9 : 0));
	for (size_t index = 0; index < COUNT(edges); ++index) {
		ROW("edge %zu", index);
		CHECK(S->terminal_events[index].output_settled == after[index].settled);
		CHECK(S->terminal_events[index].raw_forbidden == after[index].forbidden);
	}
}

#define COMPOSED(id) {.generation = 4, .layout_id = LAYOUT, .dead_key_id = (id)}
static const NavTerminalKeyEdge OPENING = {.down_sequence = 1, .route = {.route.kind = ERGOPTI_REPLAY_DEAD_KEY, .composition_after = COMPOSED(ACCENT)}};
static const NavTerminalKeyEdge LINK = {.down_sequence = 2, .route = {.route.kind = ERGOPTI_REPLAY_DEAD_KEY,
	.composition_before = COMPOSED(ACCENT), .composition_after = COMPOSED(8)}};
static const NavTerminalKeyEdge LET_GO = {.down_sequence = 1, .key_up = 1};
static const NavTerminalKeyEdge CLOSING = {.down_sequence = 3, .route = {.route.kind = ERGOPTI_REPLAY_DEAD_KEY, .composition_before = COMPOSED(ACCENT)}};
static const NavTerminalKeyEdge LETTER_EDGE = {.down_sequence = 3, .route = {.route.kind = ERGOPTI_REPLAY_CHARACTER}};

/* The text of a dead key sequence needs every key of it, in order, and nothing else. */
static void composition_chain(void)
{
	const NavTerminalKeyEdge last = WITH(CLOSING, s.route.composition_before.dead_key_id = 8);
	const struct { const char *what; NavTerminalKeyEdge first, second, head; uint32_t prefix, length; bool owned; } rows[] = {
		{"a letter", {0}, {0}, LETTER_EDGE, 0, 1, true},
		{"a letter that ends a sequence already typed", {0}, {0}, WITH(LETTER_EDGE, s.route.composition_before.dead_key_id = ACCENT), 0, 1, true},
		{"the release of a letter", {0}, {0}, WITH(LETTER_EDGE, s.key_up = 1), 0, 0, true},
		{"a letter after a waiting key", OPENING, {0}, LETTER_EDGE, 1, 1, false},
		{"a settled release", OPENING, {0}, WITH(LET_GO, s.output_settled = 1), 1, 0, true},
		{"a settled release with text", {0}, {0}, WITH(LET_GO, s.output_settled = 1), 0, 1, false},
		{"a settled press", {0}, {0}, WITH(LETTER_EDGE, s.output_settled = 1), 0, 0, false},
		{"the first dead key", {0}, {0}, OPENING, 0, 0, true},
		{"a dead key whose first is gone", {0}, {0}, CLOSING, 0, 1, false},
		{"the release of the first", OPENING, {0}, WITH(OPENING, s.key_up = 1), 1, 0, true},
		{"the release of the first, with text", OPENING, {0}, WITH(OPENING, s.key_up = 1), 1, 1, false},
		{"the release of another", OPENING, {0}, WITH(OPENING, s.key_up = 1; s.down_sequence = 6), 1, 0, false},
		{"the end", OPENING, {0}, CLOSING, 1, 1, true},
		{"the end without text", OPENING, {0}, CLOSING, 1, 0, true},
		{"the end, the first let go", OPENING, LET_GO, CLOSING, 2, 1, true},
		{"one more key of the sequence", OPENING, {0}, LINK, 1, 0, true},
		{"one more key, with text", OPENING, {0}, LINK, 1, 1, false},
		{"the end of three", OPENING, LINK, last, 2, 1, true},
		{"the end of three, the second missing", OPENING, {0}, last, 1, 1, false},
		{"the end of two, a third between", OPENING, LINK, CLOSING, 2, 1, false},
		{"what waits after the output", OPENING, LETTER_EDGE, CLOSING, 1, 1, true},
		{"only a release before", LET_GO, {0}, CLOSING, 1, 1, false},
		{"a letter between", OPENING, LETTER_EDGE, CLOSING, 2, 1, false},
		{"a repeat", WITH(OPENING, s.route.event.repeat = 1), {0}, CLOSING, 1, 1, false},
		{"a key that already ended", WITH(OPENING, s.route.composition_after.dead_key_id = 0), {0},
			WITH(CLOSING, s.route.composition_before.dead_key_id = 0), 1, 1, false},
		{"a first key inside a sequence", WITH(OPENING, s.route.composition_before.dead_key_id = 6), {0}, CLOSING, 1, 1, false},
		{"a first key of a known layout", WITH(OPENING, s.route.composition_before.layout_id = LAYOUT), {0}, CLOSING, 1, 1, false},
		{"a first key of a known plan", WITH(OPENING, s.route.composition_before.generation = 4), {0}, CLOSING, 1, 1, false},
		{"a second key of another sequence", OPENING, WITH(LINK, s.route.composition_before.dead_key_id = 6), last, 2, 1, false},
		{"a second key of another plan", OPENING, WITH(LINK, s.route.composition_before.generation = 5), last, 2, 1, false}};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		begin();
		S->terminal_events[0] = rows[index].first;
		S->terminal_events[1] = rows[index].second;
		S->terminal_prefix_queued = rows[index].prefix;
		CHECK(NavTerminalCompositionPlanOwnedLocked(S, &rows[index].head, rows[index].length) == rows[index].owned);
	}
}

/* Each debt alone keeps the hook installed; the first five are also the capture's. */
static void debts(void)
{
	enum { NOTHING, FIRST_KEY, LAST_KEY, PLAN, RELEASE, PHASE, PREFIX, QUEUE, TERMINAL_DEBTS, EDITOR = TERMINAL_DEBTS, HOLD, VISIBLE_MENU, HIDDEN_MENU, RECEIPT, FACTS };
	for (int fact = 0; fact < FACTS; ++fact) {
		ROW("fact %d", fact);
		begin();
		if (fact == FIRST_KEY) S->terminal_transformed_down[0] = 1;
		if (fact == LAST_KEY) S->terminal_transformed_down[63] = 1;
		if (fact == PLAN) S->terminal_output.active = 1;
		if (fact == RELEASE) S->terminal_release_active = 1;
		if (fact == PHASE) S->terminal_phase = CAPTURING;
		if (fact == PREFIX) S->terminal_prefix_queued = 1;
		if (fact == QUEUE) S->terminal_queued = 1;
		g_editor_busy = fact == EDITOR;
		if (fact == HOLD) S->held_keys[3] = (NavHeldKey){.active = 1, .mode = 2};
		if (fact == VISIBLE_MENU) S->menu_guard_passed_lr = LALT;
		if (fact == HIDDEN_MENU) S->menu_guard_suppressed_lr = LWIN;
		if (fact == RECEIPT) S->receipts[3].state = 2;
		/* The route table stands after the transformed keys. */
		S->terminal_routes.owner = ROUTES_OWNER;
		CHECK(NavHasTransformedTerminalHoldLocked(S) == (fact == FIRST_KEY || fact == LAST_KEY));
		CHECK(NavHasTerminalDebtLocked(S) == (fact > NOTHING && fact < TERMINAL_DEBTS));
		CHECK(NavDrainCompleteLocked(S) == (fact == NOTHING));
	}
}

static const CCase tests[] = {
		{"capture scope", capture_scope},
		{"captured edge", captured_edge},
		{"press instances", press_instances},
		{"foreign holds", foreign_holds},
		{"transformed keys", transformed_keys},
		{"watched outside capture", watched_outside_capture},
		{"stale release", stale_release},
		{"capture without routes", capture_without_routes},
		{"doubts", doubts},
		{"caps lock", caps_lock},
		{"capture room", capture_room},
		{"capture sequence end", capture_sequence_end},
		{"lifted clock", lifted_clock},
		{"prefix owns release", prefix_owns_release},
		{"settled press", settled_press},
		{"composition chain", composition_chain},
		{"debts", debts},
	};

RUN_CASES(tests)
