// apps/ergoptia/src/windows/tests/unit/platform/native/nav_modifiers_edges_test.c

/*
 * MODULE: Edges of the Modifiers and of the Hook Answer
 * DESCRIPTION:
 * A digit is taken only under a chord somebody really holds, and a chord whose
 * digit was taken must not open a menu. These cases state which Ctrl, Alt, Shift
 * and Windows keys count, for whom, and what the hook answers Windows for one key:
 * the calls it makes, in their order, and none with the lock held.
 */
#include "nav_edges_fixture.h"

/* The eight keys, their side, their virtual key and the family a route names. */
static const struct { uint16_t vk; uint8_t bit, family; } KEYS[] = {
	{VK_LCONTROL, LCTRL, CONTROL}, {VK_RCONTROL, RCTRL, CONTROL}, {VK_LMENU, LALT, ALT}, {VK_RMENU, RALT, ALT},
	{VK_LSHIFT, LSHIFT, SHIFT}, {VK_RSHIFT, RSHIFT, SHIFT}, {VK_LWIN, LWIN, WIN}, {VK_RWIN, RWIN, WIN}};

/* =================================== */
/* ======= 1/ Naming Modifiers ======= */
/* =================================== */

/* Only the top bit says a key is down now; the low one tells an older press. */
static void keyboard_snapshot(void)
{
	CHECK(NavReadModifierState() == 0);
	for (size_t index = 0; index < COUNT(KEYS); ++index) {
		ROW("key %zu", index);
		g_keys[KEYS[index].vk] = HELD;
		CHECK(NavReadModifierState() == KEYS[index].bit);
		CHECK(NavOsModifierStateLocked() == KEYS[index].bit);
		g_keys[KEYS[index].vk] = 0x7FFF;
		CHECK(NavReadModifierState() == 0);
		g_keys[KEYS[index].vk] = 0;
	}
	for (size_t index = 0; index < COUNT(KEYS); ++index) g_keys[KEYS[index].vk] = HELD;
	CHECK(NavReadModifierState() == 0xFF);
}

static void sides(void)
{
	static const struct { uint16_t vk, sc; uint8_t bit; } rows[] = {
		{VK_CONTROL, 0x01D, LCTRL}, {VK_CONTROL, 0x11D, RCTRL}, {VK_MENU, 0x038, LALT}, {VK_MENU, 0x138, RALT},
		{VK_SHIFT, 0x02A, LSHIFT}, {VK_SHIFT, 0x036, RSHIFT}, {VK_SHIFT, 0x136, RSHIFT}, {VK_SHIFT, 0x037, LSHIFT},
		{VK_SHIFT, 0, LSHIFT}, {VK_CONTROL, 0, LCTRL}, {VK_MENU, 0, LALT}, {VK_MENU, 0x039, LALT},
		/* A key that names its side is believed over its scan code. */
		{VK_LCONTROL, 0x11D, LCTRL}, {VK_LMENU, 0x138, LALT}, {VK_LSHIFT, 0x036, LSHIFT},
		{'A', 0x1E, 0}, {0, 0x1D, 0}, {VK_CAPITAL, 0x3A, 0}, {0x5D, 0x15D, 0}};
	for (size_t index = 0; index < COUNT(KEYS); ++index) {
		ROW("key %zu", index);
		CHECK(NavModifierBit(KEYS[index].vk, 0) == KEYS[index].bit);
		CHECK(NavCollapseModifiers(KEYS[index].bit) == KEYS[index].family);
	}
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("row %zu", index);
		CHECK(NavModifierBit(rows[index].vk, rows[index].sc) == rows[index].bit);
	}
	CHECK(NavCollapseModifiers(0) == 0);
	CHECK(NavCollapseModifiers(0xFF) == (CONTROL | ALT | SHIFT | WIN));
	CHECK(NavCollapseModifiers(RCTRL | LWIN) == (CONTROL | WIN));
}

/* A menu key alone at the start may open its menu; beside Ctrl or the other one it does not. */
static void first_snapshot(void)
{
	static const struct { uint8_t held; bool naked; } rows[] = {
		{0, false}, {LALT, true}, {RALT, true}, {LWIN, true}, {RWIN, true}, {LALT | RALT, true}, {LWIN | RWIN, true},
		{LALT | LCTRL, false}, {RALT | RCTRL, false}, {LWIN | LCTRL, false}, {RWIN | RCTRL, false},
		{LALT | LWIN, false}, {RALT | RWIN, false}, {LALT | LSHIFT, true}, {LWIN | RSHIFT, true},
		{LCTRL, false}, {RCTRL, false}, {LSHIFT, false}, {RSHIFT, false}};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("held %#x", rows[index].held);
		begin();
		S->physical_modifiers_lr = LCTRL;
		S->downstream_modifiers_lr = RSHIFT;
		S->menu_undisguised = !rows[index].naked;
		NavApplyInitialModifierSnapshotLocked(S, rows[index].held);
		/* Nobody saw who pressed them: they route nothing. */
		CHECK(NavRoutingModifiersLocked(S) == 0);
		CHECK(S->downstream_modifiers_lr == rows[index].held);
		CHECK(S->menu_undisguised == rows[index].naked);
	}
}

/* ================================= */
/* ======= 2/ Sent Modifiers ======= */
/* ================================= */

#define HOLD(bit, marker) ((NavInjectedModifierHold){.active = 1, .modifier_bit = (bit), .extra_info = (marker)})

/* Each sender owns its own press of a modifier, and lets go of that one only. */
static void sent_holds(void)
{
	begin();
	NavRetainInjectedModifierLocked(S, LALT, 7);
	NavRetainInjectedModifierLocked(S, LALT, 8);
	NavRetainInjectedModifierLocked(S, LCTRL, 7);
	remember();
	NavRetainInjectedModifierLocked(S, LALT, 8);
	CHECK(unchanged());
	CHECK(memcmp(&S->injected_modifiers[0], &HOLD(LALT, 7), sizeof(NavInjectedModifierHold)) == 0);
	CHECK(memcmp(&S->injected_modifiers[1], &HOLD(LALT, 8), sizeof(NavInjectedModifierHold)) == 0);
	CHECK(memcmp(&S->injected_modifiers[2], &HOLD(LCTRL, 7), sizeof(NavInjectedModifierHold)) == 0);
	CHECK(NavInjectedModifierMaskLocked(S) == (LALT | LCTRL));
	CHECK(NavHasInjectedModifierLocked(S, LALT, 7) && NavHasInjectedModifierLocked(S, LALT, 8));
	CHECK(NavHasInjectedModifierLocked(S, LCTRL, 7));
	CHECK(!NavHasInjectedModifierLocked(S, LCTRL, 8) && !NavHasInjectedModifierLocked(S, RALT, 7));

	NavReleaseInjectedModifierLocked(S, LCTRL, 8);
	NavReleaseInjectedModifierLocked(S, RALT, 7);
	CHECK(unchanged());
	NavReleaseInjectedModifierLocked(S, LALT, 7);
	memset(&g_before.injected_modifiers[0], 0, sizeof(NavInjectedModifierHold));
	CHECK(unchanged());
	CHECK(!NavHasInjectedModifierLocked(S, LALT, 7) && NavInjectedModifierMaskLocked(S) == (LALT | LCTRL));
	/* The place set free serves again before a new one. */
	NavRetainInjectedModifierLocked(S, RSHIFT, 9);
	CHECK(memcmp(&S->injected_modifiers[0], &HOLD(RSHIFT, 9), sizeof(NavInjectedModifierHold)) == 0);
	CHECK(!S->injected_modifiers[3].active);
}

/* A sixteenth source fits; the one after it counts for nothing, and spoils nothing. */
static void sent_holds_full(void)
{
	begin();
	for (int source = 0; source < 16; ++source) NavRetainInjectedModifierLocked(S, LSHIFT, 100 + source);
	CHECK(NavHasInjectedModifierLocked(S, LSHIFT, 115));
	remember();
	NavRetainInjectedModifierLocked(S, LWIN, 200);
	CHECK(unchanged());
	CHECK(NavInjectedModifierMaskLocked(S) == LSHIFT);
	NavReleaseInjectedModifierLocked(S, LSHIFT, 115);
	CHECK(!NavHasInjectedModifierLocked(S, LSHIFT, 115) && !S->injected_modifiers[15].active);
	/* A place is held by its mark, not by what an earlier press left in it. */
	S->injected_modifiers[15].modifier_bit = LWIN;
	CHECK(NavInjectedModifierMaskLocked(S) == LSHIFT);
	S->injected_modifiers[15] = HOLD(LWIN, 200);
	CHECK(NavInjectedModifierMaskLocked(S) == (LSHIFT | LWIN));

	/* What stands after the table is no hold. */
	begin();
	memcpy(PAST(S->injected_modifiers), &HOLD(LALT, 7), sizeof(NavInjectedModifierHold));
	remember();
	CHECK(NavInjectedModifierMaskLocked(S) == 0 && !NavHasInjectedModifierLocked(S, LALT, 7));
	NavReleaseInjectedModifierLocked(S, LALT, 7);
	CHECK(unchanged());
	NavRetainInjectedModifierLocked(S, LALT, 7);
	CHECK(S->injected_modifiers[0].active);
}

/* One mask serves every route: a sent modifier must be above the level of each. */
static void trusted_modifiers(void)
{
	enum { BOTH, NAV_ONLY, PROFILE_ONLY, NEITHER };
	static const struct { const char *what; int plans; int nav_raised, profile_raised; uint8_t injected; uint64_t marker; bool trusted; } rows[] = {
		{"a real key", BOTH, -1, -1, 0, 0, true},
		{"a real key without any plan", NEITHER, -1, -1, 0, 0, true},
		{"above every route", BOTH, -1, -1, 1, AHK_MARKER - 3, true},
		{"at the level of the routes", BOTH, -1, -1, 1, AHK_MARKER - 2, false},
		{"the first route is higher", BOTH, 0, -1, 1, AHK_MARKER - 3, false},
		{"the last route is higher", BOTH, 11, -1, 1, AHK_MARKER - 3, false},
		{"the first profile is higher", BOTH, -1, 0, 1, AHK_MARKER - 3, false},
		{"the last profile is higher", BOTH, -1, 8, 1, AHK_MARKER - 3, false},
		{"only the routes", NAV_ONLY, -1, 0, 1, AHK_MARKER - 3, true},
		{"only the routes, one higher", NAV_ONLY, 5, -1, 1, AHK_MARKER - 3, false},
		{"only the profiles", PROFILE_ONLY, 0, -1, 1, AHK_MARKER - 3, true},
		{"only the profiles, one higher", PROFILE_ONLY, -1, 5, 1, AHK_MARKER - 3, false},
		{"no plan", NEITHER, -1, -1, 1, AHK_MARKER - 100, false},
		{"an unknown program", BOTH, -1, -1, 1, 0x1234, false},
		{"lower integrity", BOTH, -1, -1, 2, AHK_MARKER - 100, false}};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		const ErgoptiNav_TestEvent event = {.vk = VK_LMENU, .kind = DOWN, .injected = rows[index].injected, .extra_info = rows[index].marker};
		ROW("%s", rows[index].what);
		begin();
		S->active_plan_valid = rows[index].plans == BOTH || rows[index].plans == NAV_ONLY;
		S->profile_plan_valid = rows[index].plans == BOTH || rows[index].plans == PROFILE_ONLY;
		if (rows[index].nav_raised >= 0) S->active_plan[rows[index].nav_raised].input_level = 3;
		if (rows[index].profile_raised >= 0) S->profile_plan[rows[index].profile_raised].input_level = 3;
		/* The plans being prepared stand after the active ones, and do not count. */
		S->prepared_plan[0].input_level = S->staged_profile_plan[0].input_level = 100;
		CHECK(NavModifierInputIsEligibleLocked(S, &event) == rows[index].trusted);
	}
}

/* A release Windows alone saw is caught up with; what the hook hid is kept. */
static void stale_modifiers(void)
{
	static const struct { const char *what; uint8_t tracked, system, hidden, left; } rows[] = {
		{"still held", LALT, LALT, 0, LALT}, {"let go elsewhere", LALT, 0, 0, 0},
		{"one of two let go", LALT | LCTRL, LCTRL, 0, LCTRL}, {"hidden from Windows", LWIN, 0, LWIN, LWIN},
		{"another one hidden", LALT, 0, LWIN, 0}, {"a key only Windows knows", LALT, LALT | RSHIFT, 0, LALT}};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		begin();
		S->physical_modifiers_lr = rows[index].tracked;
		S->menu_guard_suppressed_lr = rows[index].hidden;
		for (size_t each = 0; each < COUNT(KEYS); ++each) g_keys[KEYS[each].vk] = rows[index].system & KEYS[each].bit ? HELD : 0;
		remember();
		NavReconcileStalePhysicalModifiersLocked(S);
		g_before.physical_modifiers_lr = rows[index].left;
		CHECK(unchanged());
	}
	/* The hook runs at every key: with no modifier held, it asks Windows nothing. */
	begin();
	g_keys_asked = 0;
	NavReconcileStalePhysicalModifiersLocked(S);
	CHECK(g_keys_asked == 0 && S->physical_modifiers_lr == 0);
}

/* =============================== */
/* ======= 3/ Reading Keys ======= */
/* =============================== */

static ErgoptiNav_TestEvent g_event;
static bool build(WPARAM message, KBDLLHOOKSTRUCT native)
{
	memset(&g_event, 0xA5, sizeof(g_event));
	return NavBuildHookEventLocked(message, &native, S, &g_event);
}

static void built_event(void)
{
	const struct { const char *what; WPARAM message; KBDLLHOOKSTRUCT native; ErgoptiNav_TestEvent event; } rows[] = {
		{"a press", WM_KEYDOWN, {.vkCode = 'A', .scanCode = 0x1E}, {.vk = 'A', .sc = 0x1E, .kind = DOWN}},
		{"a press with Alt", WM_SYSKEYDOWN, {.vkCode = 'A', .scanCode = 0x1E}, {.vk = 'A', .sc = 0x1E, .kind = DOWN}},
		{"a release", WM_KEYUP, {.vkCode = 'A', .scanCode = 0x1E}, {.vk = 'A', .sc = 0x1E, .kind = UP}},
		{"a release with Alt", WM_SYSKEYUP, {.vkCode = 'A', .scanCode = 0x1E}, {.vk = 'A', .sc = 0x1E, .kind = UP}},
		{"an extended key", WM_KEYDOWN, {.vkCode = 0x0D, .scanCode = 0x1C, .flags = LLKHF_EXTENDED}, {.vk = 0x0D, .sc = 0x11C, .kind = DOWN}},
		{"bits above the bytes", WM_KEYDOWN, {.vkCode = 0x241, .scanCode = 0x31E}, {.vk = 0x41, .sc = 0x1E, .kind = DOWN}},
		{"an unknown stamp on a real key", WM_KEYDOWN, {.vkCode = 'A', .scanCode = 0x1E, .dwExtraInfo = 0x99}, {.vk = 'A', .sc = 0x1E, .kind = DOWN, .extra_info = 0x99}},
		{"a sent key", WM_KEYDOWN, {.vkCode = 'A', .flags = LLKHF_INJECTED, .dwExtraInfo = AHK_MARKER}, {.vk = 'A', .kind = DOWN, .injected = 1, .extra_info = AHK_MARKER}},
		{"a lower integrity key", WM_KEYDOWN, {.vkCode = 'A', .flags = LLKHF_INJECTED | LLKHF_LOWER_IL_INJECTED}, {.vk = 'A', .kind = DOWN, .injected = 2}},
		{"lower integrity alone", WM_KEYDOWN, {.vkCode = 'A', .flags = LLKHF_LOWER_IL_INJECTED}, {.vk = 'A', .kind = DOWN, .injected = 2}},
		{"the owner's replay", WM_KEYDOWN, {.vkCode = 'A', .flags = LLKHF_INJECTED, .dwExtraInfo = REPLAY_MARKER}, {.vk = 'A', .kind = DOWN, .extra_info = REPLAY_MARKER}},
		{"its stamp at a lower integrity", WM_KEYDOWN, {.vkCode = 'A', .flags = LLKHF_INJECTED | LLKHF_LOWER_IL_INJECTED, .dwExtraInfo = REPLAY_MARKER},
			{.vk = 'A', .kind = DOWN, .injected = 2, .extra_info = REPLAY_MARKER}}};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		begin();
		CHECK(build(rows[index].message, rows[index].native));
		CHECK(memcmp(&g_event, &rows[index].event, sizeof(g_event)) == 0);
	}
	static const WPARAM others[] = {0, 0x102, 0x103, 0x106};
	for (size_t index = 0; index < COUNT(others); ++index) {
		ROW("message %zu", index);
		begin();
		remember();
		CHECK(!build(others[index], (KBDLLHOOKSTRUCT){.vkCode = VK_LMENU}));
		CHECK(unchanged());
	}
}

/* Who pressed a modifier decides where it counts, and only the same one lets it go. */
static void modifier_owners(void)
{
	enum { REAL, REPLAYED, SENT_HIGH, SENT_LOW, LOWER, REPLAY_AS_REAL, OWNERS };
	static const struct { const char *what; DWORD flags; uint64_t marker; uint8_t physical, replayed, sent, chord; } rows[OWNERS] = {
		[REAL] = {"real", 0, 0, LALT, 0, 0, ALT},
		[REPLAYED] = {"replayed", LLKHF_INJECTED, REPLAY_MARKER, 0, LALT, 0, ALT},
		[SENT_HIGH] = {"sent above the routes", LLKHF_INJECTED, AHK_MARKER - 3, 0, 0, LALT, ALT},
		[SENT_LOW] = {"sent at their level", LLKHF_INJECTED, AHK_MARKER - 2, 0, 0, 0, 0},
		[LOWER] = {"lower integrity", LLKHF_INJECTED | LLKHF_LOWER_IL_INJECTED, AHK_MARKER - 3, 0, 0, 0, 0},
		[REPLAY_AS_REAL] = {"the replay stamp on a real key", 0, REPLAY_MARKER, LALT, 0, 0, ALT}};
	g_keys[VK_LMENU] = g_keys[VK_RSHIFT] = HELD;
	for (int owner = 0; owner < OWNERS; ++owner) {
		const KBDLLHOOKSTRUCT native = {.vkCode = VK_LMENU, .scanCode = 0x38, .flags = rows[owner].flags, .dwExtraInfo = rows[owner].marker};
		ROW("%s", rows[owner].what);
		begin();
		CHECK(build(WM_KEYDOWN, native));
		CHECK(S->physical_modifiers_lr == rows[owner].physical && S->terminal_replay_modifiers_lr == rows[owner].replayed);
		CHECK(NavInjectedModifierMaskLocked(S) == rows[owner].sent && g_event.modifiers == rows[owner].chord);
		CHECK(build(WM_KEYUP, native));
		CHECK(NavRoutingModifiersLocked(S) == 0 && g_event.modifiers == 0);

		/* Held by everyone at once, beside another modifier of each. */
		S->physical_modifiers_lr = S->terminal_replay_modifiers_lr = LALT | RSHIFT;
		NavRetainInjectedModifierLocked(S, LALT, AHK_MARKER - 3);
		NavRetainInjectedModifierLocked(S, RCTRL, AHK_MARKER - 3);
		/* A plan raised meanwhile still lets the press go. */
		S->active_plan[4].input_level = 50;
		CHECK(build(WM_KEYUP, native));
		CHECK(S->physical_modifiers_lr == (RSHIFT | (rows[owner].physical ? 0 : LALT)));
		CHECK(S->terminal_replay_modifiers_lr == (RSHIFT | (rows[owner].replayed ? 0 : LALT)));
		CHECK(NavInjectedModifierMaskLocked(S) == (RCTRL | (rows[owner].sent ? 0 : LALT)));
		CHECK(g_event.modifiers == (CONTROL | ALT | SHIFT));
		/* A press adds to the others. */
		S->active_plan[4].input_level = INPUT_LEVEL;
		CHECK(build(WM_KEYDOWN, native));
		CHECK((S->physical_modifiers_lr & RSHIFT) != 0 && (S->terminal_replay_modifiers_lr & RSHIFT) != 0);
	}

	/* A chord let go behind the hook's back is over before the digit is read. */
	begin();
	g_keys[VK_LMENU] = 0;
	S->physical_modifiers_lr = LALT;
	CHECK(build(WM_KEYDOWN, (KBDLLHOOKSTRUCT){.vkCode = '2', .scanCode = 3}));
	CHECK(g_event.modifiers == 0 && S->physical_modifiers_lr == 0);
	/* A sent letter, however high its level, takes no place among the modifiers. */
	begin();
	remember();
	CHECK(build(WM_KEYDOWN, (KBDLLHOOKSTRUCT){.vkCode = 'A', .scanCode = 0x1E, .flags = LLKHF_INJECTED, .dwExtraInfo = AHK_MARKER - 50}));
	CHECK(unchanged());
	for (size_t index = 0; index < COUNT(KEYS); ++index) {
		ROW("key %zu", index);
		begin();
		CHECK(build(WM_KEYDOWN, (KBDLLHOOKSTRUCT){.vkCode = KEYS[index].vk}));
		CHECK(S->physical_modifiers_lr == KEYS[index].bit && g_event.modifiers == KEYS[index].family);
	}
	/* Any other key leaves the modifiers alone. */
	g_keys[VK_LMENU] = HELD;
	S->physical_modifiers_lr = LALT;
	CHECK(build(WM_KEYUP, (KBDLLHOOKSTRUCT){.vkCode = '2', .scanCode = 3}));
	CHECK(g_event.modifiers == ALT && S->physical_modifiers_lr == LALT);
}

/* Windows knows the edges it was passed, whoever made them, and no other. */
static void downstream_modifiers(void)
{
	static const struct { const char *what; uint16_t vk; uint8_t kind, fate, before, after; } rows[] = {
		{"a press passed", VK_LMENU, DOWN, PASS, RCTRL, RCTRL | LALT}, {"a press kept", VK_LMENU, DOWN, SUPPRESS, RCTRL, RCTRL},
		{"a release passed", VK_LMENU, UP, PASS, RCTRL | LALT, RCTRL}, {"a release kept", VK_LMENU, UP, SUPPRESS, RCTRL | LALT, RCTRL | LALT},
		{"a letter", 'A', DOWN, PASS, RCTRL, RCTRL}, {"a letter released", 'A', UP, PASS, RCTRL, RCTRL}};
	for (size_t index = 0; index < COUNT(KEYS); ++index) {
		const ErgoptiNav_TestEvent event = key(KEYS[index].vk, 0, DOWN);
		const ErgoptiNav_DispatchResult result = {.disposition = PASS};
		ROW("key %zu", index);
		begin();
		NavTrackDownstreamModifierLocked(S, &event, &result);
		CHECK(S->downstream_modifiers_lr == KEYS[index].bit);
	}
	for (size_t index = 0; index < COUNT(rows); ++index) {
		const ErgoptiNav_TestEvent event = key(rows[index].vk, 0, rows[index].kind);
		const ErgoptiNav_DispatchResult result = {.disposition = rows[index].fate};
		ROW("%s", rows[index].what);
		begin();
		S->downstream_modifiers_lr = rows[index].before;
		remember();
		NavTrackDownstreamModifierLocked(S, &event, &result);
		g_before.downstream_modifiers_lr = rows[index].after;
		CHECK(unchanged());
	}
}

/* ================================== */
/* ======= 4/ Menus Disguised ======= */
/* ================================== */

/* `held` is what Windows holds once the key itself is counted. */
static void naked_menus(void)
{
	static const struct { const char *what; uint16_t vk; uint8_t kind, fate, held; bool before, after; } rows[] = {
		{"a kept key says nothing", '2', DOWN, SUPPRESS, LALT, true, true},
		{"a kept key says nothing either way", VK_LMENU, DOWN, SUPPRESS, LALT, false, false},
		{"a letter disguises", 'A', DOWN, PASS, LALT, true, false},
		{"left Alt alone", VK_LMENU, DOWN, PASS, LALT, false, true}, {"right Alt alone", VK_RMENU, DOWN, PASS, RALT, false, true},
		{"both Alts", VK_LMENU, DOWN, PASS, LALT | RALT, false, true}, {"Alt after Shift", VK_LMENU, DOWN, PASS, LALT | LSHIFT, false, true},
		{"Alt after left Ctrl", VK_LMENU, DOWN, PASS, LALT | LCTRL, true, false}, {"Alt after right Ctrl", VK_RMENU, DOWN, PASS, RALT | RCTRL, true, false},
		{"Alt after left Windows", VK_LMENU, DOWN, PASS, LALT | LWIN, true, false}, {"Alt after right Windows", VK_LMENU, DOWN, PASS, LALT | RWIN, true, false},
		{"left Windows alone", VK_LWIN, DOWN, PASS, LWIN, false, true}, {"right Windows alone", VK_RWIN, DOWN, PASS, RWIN, false, true},
		{"both Windows", VK_LWIN, DOWN, PASS, LWIN | RWIN, false, true},
		{"Windows after Ctrl", VK_LWIN, DOWN, PASS, LWIN | LCTRL, true, false}, {"Windows after Alt", VK_RWIN, DOWN, PASS, RWIN | LALT, true, false},
		{"Windows after Shift", VK_LWIN, DOWN, PASS, LWIN | RSHIFT, true, false},
		{"left Ctrl", VK_LCONTROL, DOWN, PASS, LALT | LCTRL, true, false}, {"right Shift", VK_RSHIFT, DOWN, PASS, LALT | RSHIFT, true, false},
		{"Alt let go", VK_LMENU, UP, PASS, 0, true, false}, {"Windows let go", VK_LWIN, UP, PASS, LALT, true, false}};
	for (size_t index = 0; index < COUNT(rows); ++index)
		for (int tracked = 0; tracked < 2; ++tracked) {
			const ErgoptiNav_TestEvent event = key(rows[index].vk, 0, rows[index].kind);
			const ErgoptiNav_DispatchResult result = {.disposition = rows[index].fate};
			bool pulse = true;
			ROW("%s", rows[index].what);
			begin();
			S->downstream_modifiers_lr = rows[index].held;
			S->menu_undisguised = rows[index].before;
			remember();
			NavTrackMenuDisguiseLocked(S, &event, &result, tracked != 0, &pulse);
			g_before.menu_undisguised = rows[index].after;
			/* The pulse came before the digit was taken: none is owed afterwards. */
			CHECK(unchanged() && !pulse);
		}
}

static void armed_guard(void)
{
	begin();
	S->downstream_modifiers_lr = 0xFF;
	S->menu_undisguised = 1;
	remember();
	NavArmMenuGuardLocked(S);
	g_before.menu_guard_passed_lr = LALT | RALT | LWIN | RWIN;
	g_before.menu_undisguised = 0;
	CHECK(unchanged());
	begin();
	S->menu_guard_passed_lr = LWIN;
	S->downstream_modifiers_lr = RALT | LCTRL;
	NavArmMenuGuardLocked(S);
	CHECK(S->menu_guard_passed_lr == (LWIN | RALT));
}

/* The pulse was refused: the digit passes for as long as it is held, and the owner rests. */
static void refused_mask(void)
{
	const ErgoptiNav_TestEvent digit = key('2', ALT, DOWN), arrow = {.vk = 0x25, .sc = 0x14B, .modifiers = ALT, .kind = DOWN},
		stranger = key(0x99, ALT, DOWN);
	const struct { const char *what; const ErgoptiNav_TestEvent *event; int held; DWORD error, kept; int mode; bool full; } rows[] = {
		{"a new digit", &digit, -1, 5, 5, 1, false}, {"an error nobody named", &digit, -1, 0, ERROR_WRITE_FAULT, 1, false},
		{"a digit already held", &digit, 4, 5, 5, 1, false}, {"a digit held first of all", &digit, 0, 5, 5, 1, false},
		{"an arrow", &arrow, -1, 5, 5, 0, false}, {"a key without a route", &stranger, -1, 5, 5, 0, false},
		{"no room", &digit, -1, 5, 5, 0, true}};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ErgoptiNav_DispatchResult result = {.disposition = SUPPRESS, .receipt_created = 1, .route_index = 3, .receipt_sequence = 9};
		ROW("%s", rows[index].what);
		begin();
		S->menu_undisguised = 1;
		S->prepared_plan[0] = (ErgoptiNav_Binding){.axis = 1, .action = 2, .code = 0x70, .target = 1};
		if (rows[index].held >= 0) S->held_keys[rows[index].held] = (NavHeldKey){.active = 1, .mode = 2, .axis = 1, .code = '2'};
		if (rows[index].full)
			for (int slot = 0; slot < 32; ++slot) S->held_keys[slot] = (NavHeldKey){.active = 1, .mode = 2, .axis = 1, .code = 0x77};
		remember();
		NavFailOpenMenuMaskFailureLocked(S, rows[index].event, &result, rows[index].error);
		CHECK(same_result(&result, PASS, 0, 3, 0));
		g_before.last_os_error = rows[index].kept;
		g_before.suspended = 1;
		g_before.menu_undisguised = 0;
		g_before.held_key_overflowed = rows[index].full;
		if (rows[index].held >= 0) g_before.held_keys[rows[index].held].mode = 1;
		else if (rows[index].mode) g_before.held_keys[0] = (NavHeldKey){.active = 1, .mode = 1, .axis = 1, .code = '2'};
		CHECK(unchanged());
	}
}

/* The pulse AutoHotkey uses: Ctrl down then up, stamped as its own. */
static void pulse(void)
{
	static const struct { const char *what; UINT taken; DWORD error; bool sound; DWORD told; } rows[] = {
		{"both taken", 2, 0, true, 0}, {"both taken, an error left over", 2, 5, true, 0},
		{"refused", 0, 5, false, 5}, {"half taken", 1, 5, false, 5}, {"refused without a reason", 0, 0, false, ERROR_WRITE_FAULT}};
	const INPUT down = {.type = INPUT_KEYBOARD, .ki = {.wVk = VK_CONTROL, .dwExtraInfo = AHK_MARKER}};
	const INPUT up = {.type = INPUT_KEYBOARD, .ki = {.wVk = VK_CONTROL, .dwFlags = KEYEVENTF_KEYUP, .dwExtraInfo = AHK_MARKER}};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		DWORD error = 77;
		ROW("%s", rows[index].what);
		g_taken = rows[index].taken;
		g_send_error = rows[index].error;
		/* The error of an earlier call is not the one of this pulse. */
		SetLastError(1234);
		soil();
		CHECK(NavEmitMenuMask(NULL, &error) == rows[index].sound);
		CHECK(error == rows[index].told);
		heard(SENT, 2, 40, 0, 0);
		CHECK(memcmp(&g_sent[0], &down, sizeof(down)) == 0 && memcmp(&g_sent[1], &up, sizeof(up)) == 0);
		silence();
	}
}

/* ============================== */
/* ======= 5/ Hook Answer ======= */
/* ============================== */

static DWORD g_mask_answer;
static bool masked(void *context, DWORD *out_error)
{
	say(SENT, (uintptr_t)context, 0, 0, 0);
	*out_error = g_mask_answer;
	return g_mask_answer == 0;
}
static LRESULT passed(void *context)
{
	say(PASSED, (uintptr_t)context, 0, 0, 0);
	return 0x66;
}

/* A kept key is answered at once; a passed one follows its pulse, sent or refused. */
static void delivery(void)
{
	static const struct { uint8_t fate; bool pulse; DWORD refusal; LRESULT answer; } rows[] = {
		{SUPPRESS, false, 0, 1}, {SUPPRESS, true, 5, 1}, {PASS, false, 5, 0x66}, {PASS, true, 0, 0x66}, {PASS, true, 5, 0x66}};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		const ErgoptiNav_DispatchResult result = {.disposition = rows[index].fate};
		DWORD error = 77;
		ROW("row %zu", index);
		g_mask_answer = rows[index].refusal;
		CHECK(NavDeliverHookDecision(&result, rows[index].pulse, masked, passed, (void *)0x55, &error) == rows[index].answer);
		CHECK(error == (rows[index].fate == PASS && rows[index].pulse ? rows[index].refusal : 0));
		if (rows[index].fate == PASS && rows[index].pulse) heard(SENT, 0x55, 0, 0, 0);
		if (rows[index].fate == PASS) heard(PASSED, 0x55, 0, 0, 0);
		silence();
	}
}

enum { HOOK = 0x4400, WINDOW = 0x7700, WAKE = 0x8001, STOPPED = 0x9900, NOTHING_TRACED = 99 };
static uint32_t g_traced;
static KBDLLHOOKSTRUCT g_native;
/* One key through the hook, which was installed and has a window to wake. */
static LRESULT hook(WPARAM message, KBDLLHOOKSTRUCT native)
{
	g_native = native;
	g_traced = NOTHING_TRACED;
	return NavLowLevelKeyboardProcCore(HC_ACTION, message, (LPARAM)&g_native, &g_traced);
}
static void begin_hook(void)
{
	begin();
	S->hook = (HHOOK)HOOK;
	S->wake_window = (HWND)WINDOW;
	S->wake_message = WAKE;
	S->stop_event = (HANDLE)STOPPED;
}
/* Alt went down alone and Windows knows it: its menu waits for the release. */
static void hold_alt(void)
{
	S->physical_modifiers_lr = S->downstream_modifiers_lr = LALT;
	S->menu_undisguised = 1;
	g_keys[VK_LMENU] = HELD;
}
static void hold_win(void)
{
	S->physical_modifiers_lr = S->downstream_modifiers_lr = LWIN;
	S->menu_undisguised = 1;
	g_keys[VK_LWIN] = HELD;
}
#define KEY_3 (KBDLLHOOKSTRUCT){.vkCode = '3', .scanCode = 4}
#define KEY_2 (KBDLLHOOKSTRUCT){.vkCode = '2', .scanCode = 3}
#define KEY_Q (KBDLLHOOKSTRUCT){.vkCode = 'Q', .scanCode = 0x10}
#define NEXT_HOOK(hook, message) heard(PASSED, hook, 0, message, (uintptr_t)&g_native)

/* What is not a key is handed on untouched, without a look at the owner. */
static void not_a_key(void)
{
	begin_hook();
	remember();
	g_traced = NOTHING_TRACED;
	CHECK(NavLowLevelKeyboardProcCore(-1, WM_KEYDOWN, (LPARAM)&g_native, &g_traced) == NEXT_HOOK_ANSWER);
	heard(PASSED, 0, (uintptr_t)-1, WM_KEYDOWN, (uintptr_t)&g_native);
	CHECK(NavLowLevelKeyboardProcCore(3, WM_KEYDOWN, (LPARAM)&g_native, &g_traced) == NEXT_HOOK_ANSWER);
	heard(PASSED, 0, 3, WM_KEYDOWN, (uintptr_t)&g_native);
	CHECK(NavLowLevelKeyboardProcCore(HC_ACTION, WM_KEYDOWN, 0, &g_traced) == NEXT_HOOK_ANSWER);
	heard(PASSED, 0, 0, WM_KEYDOWN, 0);
	CHECK(hook(0x102, KEY_2) == NEXT_HOOK_ANSWER);
	NEXT_HOOK(HOOK, 0x102);
	silence();
	CHECK(unchanged() && g_traced == NOTHING_TRACED);
}

/* A letter passes; an arrow passes too, once the window is told of the new line. */
static void passed_keys(void)
{
	begin_hook();
	CHECK(hook(WM_KEYDOWN, KEY_Q) == NEXT_HOOK_ANSWER);
	NEXT_HOOK(HOOK, WM_KEYDOWN);
	silence();
	CHECK(g_traced == NOTHING_TRACED);
	CHECK(hook(WM_KEYDOWN, (KBDLLHOOKSTRUCT){.vkCode = VK_UP}) == NEXT_HOOK_ANSWER);
	heard(POSTED, WINDOW, WAKE, 0, 0);
	NEXT_HOOK(HOOK, WM_KEYDOWN);
	silence();
	CHECK(g_traced == NOTHING_TRACED && S->active_owner.active_index == 1);
	for (int missing = 0; missing < 2; ++missing) {
		begin_hook();
		if (missing == 0) S->wake_window = NULL;
		else S->wake_message = 0;
		CHECK(hook(WM_KEYDOWN, (KBDLLHOOKSTRUCT){.vkCode = VK_UP}) == NEXT_HOOK_ANSWER);
		NEXT_HOOK(HOOK, WM_KEYDOWN);
		silence();
	}
	/* Alt itself passes, and is known to Windows as a menu about to open. */
	begin_hook();
	CHECK(hook(WM_SYSKEYDOWN, (KBDLLHOOKSTRUCT){.vkCode = VK_LMENU, .scanCode = 0x38}) == NEXT_HOOK_ANSWER);
	NEXT_HOOK(HOOK, WM_SYSKEYDOWN);
	silence();
	CHECK(S->physical_modifiers_lr == LALT && S->downstream_modifiers_lr == LALT && S->menu_undisguised == 1);
}

/* In a capture every real key waits; only a fault wakes the window. */
static void captured_keys(void)
{
	begin_hook();
	S->terminal_phase = 1;
	CHECK(hook(WM_KEYDOWN, KEY_Q) == 1);
	silence();
	CHECK(g_traced == ERGOPTI_TRACE_CAPTURE && S->terminal_queued == 1);
	CHECK(hook(WM_KEYDOWN, WITH(KEY_Q, s.flags = LLKHF_INJECTED)) == NEXT_HOOK_ANSWER);
	NEXT_HOOK(HOOK, WM_KEYDOWN);
	silence();
	CHECK(g_traced == NOTHING_TRACED && S->terminal_queued == 1);
	for (int missing = 0; missing < 3; ++missing) {
		ROW("missing %d", missing);
		begin_hook();
		S->terminal_phase = 1;
		S->terminal_queued = 8192;
		if (missing == 1) S->wake_window = NULL;
		if (missing == 2) S->wake_message = 0;
		CHECK(hook(WM_KEYDOWN, KEY_Q) == 1);
		if (missing == 0) heard(POSTED, WINDOW, WAKE, 0, 0);
		silence();
		CHECK(g_traced == ERGOPTI_TRACE_CAPTURE && S->terminal_phase == 4);
	}
}

/* Alt+2 under a menu about to open: the pulse, then the digit, then the window. */
static void taken_digit(void)
{
	begin_hook();
	hold_alt();
	CHECK(hook(WM_SYSKEYDOWN, KEY_2) == 1);
	heard(SENT, 2, 40, 0, 0);
	heard(POSTED, WINDOW, WAKE, 0, 0);
	silence();
	CHECK(g_traced == ERGOPTI_TRACE_NAV_SUPPRESS);
	CHECK(S->receipts[0].receipt.target_index == 2 && S->receipts[0].receipt.sequence == 41 && S->receipts[1].state == 0);
	CHECK(S->menu_guard_passed_lr == LALT && S->menu_undisguised == 0 && !S->suspended && S->last_os_error == 0);

	/* Its repeats and its release ask nothing more. */
	CHECK(hook(WM_SYSKEYDOWN, KEY_2) == 1);
	CHECK(hook(WM_SYSKEYUP, KEY_2) == 1);
	silence();
	CHECK(g_traced == ERGOPTI_TRACE_NAV_SUPPRESS && !S->held_keys[0].active);
	/* The menu was hidden: Alt may go. */
	g_keys[VK_LMENU] = HELD;
	CHECK(hook(WM_SYSKEYUP, (KBDLLHOOKSTRUCT){.vkCode = VK_LMENU, .scanCode = 0x38}) == NEXT_HOOK_ANSWER);
	NEXT_HOOK(HOOK, WM_SYSKEYUP);
	silence();
	CHECK(S->menu_guard_passed_lr == 0 && S->downstream_modifiers_lr == 0);

	/* A chord whose menu cannot open needs no pulse, and arms no guard. */
	begin_hook();
	hold_alt();
	S->menu_undisguised = 0;
	CHECK(hook(WM_SYSKEYDOWN, KEY_2) == 1);
	heard(POSTED, WINDOW, WAKE, 0, 0);
	silence();
	CHECK(S->menu_guard_passed_lr == 0 && g_traced == ERGOPTI_TRACE_NAV_SUPPRESS);
}

/* Windows refuses the pulse: the digit is typed as if nobody owned it. */
static void untaken_digit(void)
{
	for (int missing = 0; missing < 3; ++missing) {
		ROW("missing %d", missing);
		begin_hook();
		hold_alt();
		if (missing == 1) S->wake_window = NULL;
		if (missing == 2) S->wake_message = 0;
		g_taken = 0;
		g_send_error = ERROR_ACCESS_DENIED;
		CHECK(hook(WM_SYSKEYDOWN, KEY_2) == NEXT_HOOK_ANSWER);
		heard(SENT, 2, 40, 0, 0);
		if (missing == 0) heard(POSTED, WINDOW, WAKE, 0, 0);
		NEXT_HOOK(HOOK, WM_SYSKEYDOWN);
		silence();
		CHECK(g_traced == NOTHING_TRACED && S->suspended == 1 && S->last_os_error == ERROR_ACCESS_DENIED);
		CHECK(S->receipts[0].state == 0 && S->active_owner.active_index == 2);
		CHECK(S->held_keys[0].active && S->held_keys[0].mode == 1 && S->held_keys[0].code == '2');
		CHECK(S->menu_guard_passed_lr == 0);
	}
}

/* A digit that chooses a profile stands in another plan: it is that key which passes, to its release. */
static void untaken_profile(void)
{
	begin_hook();
	S->profile_plan[2].modifiers = WIN;
	hold_win();
	g_taken = 0;
	g_send_error = ERROR_ACCESS_DENIED;
	CHECK(hook(WM_KEYDOWN, KEY_3) == NEXT_HOOK_ANSWER);
	CHECK(S->suspended == 1 && S->held_keys[0].active && S->held_keys[0].mode == 1);
	CHECK(S->held_keys[0].axis == 1 && S->held_keys[0].code == '3' && !S->held_keys[1].active);
	/* AutoHotkey is back while the key is still down: its repeat does not choose. */
	S->suspended = 0;
	g_taken = 2;
	g_send_error = 0;
	CHECK(hook(WM_KEYDOWN, KEY_3) == NEXT_HOOK_ANSWER && S->receipts[0].state == 0);
	CHECK(hook(WM_KEYUP, KEY_3) == NEXT_HOOK_ANSWER && !S->held_keys[0].active);
}

/* The lock is free during the pulse: what changed meanwhile decides the digit. */
static void owner_gone(void) { memset(&S->active_owner, 0, sizeof(S->active_owner)); }
static void owner_gone_meanwhile(void)
{
	begin_hook();
	hold_alt();
	g_while_sending = owner_gone;
	CHECK(hook(WM_SYSKEYDOWN, KEY_2) == NEXT_HOOK_ANSWER);
	heard(SENT, 2, 40, 0, 0);
	NEXT_HOOK(HOOK, WM_SYSKEYDOWN);
	silence();
	CHECK(S->receipts[0].state == 0 && S->menu_guard_passed_lr == 0 && !S->suspended);
	CHECK(S->menu_undisguised == 0 && S->held_keys[0].mode == 1 && g_traced == NOTHING_TRACED);
}

/* A stop waits for the last key it owes, then is told once, after the key. */
static void drained_stop(void)
{
	enum { LAST, ANOTHER_KEY, NOT_STOPPING, NO_EVENT, SIGNAL_REFUSED, FACTS };
	for (int fact = 0; fact < FACTS; ++fact) {
		ROW("fact %d", fact);
		begin_hook();
		S->draining = fact != NOT_STOPPING;
		S->suspended = 1;
		S->held_keys[0] = (NavHeldKey){.active = 1, .mode = 2, .axis = 1, .code = '2'};
		if (fact == ANOTHER_KEY) S->held_keys[1] = (NavHeldKey){.active = 1, .mode = 2, .axis = 1, .code = '3'};
		if (fact == NO_EVENT) S->stop_event = NULL;
		g_signal_error = fact == SIGNAL_REFUSED ? ERROR_INVALID_HANDLE : ERROR_SUCCESS;
		SetLastError(1234);
		CHECK(hook(WM_KEYUP, KEY_2) == 1);
		if (fact == LAST || fact == SIGNAL_REFUSED) heard(SIGNALED, STOPPED, 0, 0, 0);
		silence();
		CHECK(S->last_os_error == (fact == SIGNAL_REFUSED ? ERROR_INVALID_HANDLE : 0));
	}
	begin_hook();
	S->draining = 1;
	g_signal_error = ERROR_SUCCESS;
	CHECK(hook(WM_KEYUP, KEY_Q) == NEXT_HOOK_ANSWER);
	NEXT_HOOK(HOOK, WM_KEYUP);
	heard(SIGNALED, STOPPED, 0, 0, 0);
	silence();
	CHECK(S->suspended == 0);
}

/* What the hook asks before it takes a digit, told apart from what it did. */
static void processed_event(void)
{
	ErgoptiNav_TestEvent event;
	ErgoptiNav_DispatchResult result;
	bool asked = true, pulsed = true;
	begin();
	hold_alt();
	CHECK(!NavProcessHookEventLocked(0x102, &KEY_2, S, &event, &result, false, &asked, &pulsed));
	CHECK(!asked && !pulsed);
	pulsed = true;
	CHECK(NavProcessHookEventLocked(WM_SYSKEYDOWN, &KEY_2, S, &event, &result, false, &asked, &pulsed));
	CHECK(asked && !pulsed && event.vk == '2' && event.modifiers == ALT && result.route_index == 3);
	/* Nothing was passed yet: the menu is still about to open. */
	CHECK(S->menu_undisguised == 1);
	CHECK(NavProcessHookEventLocked(WM_SYSKEYDOWN, &KEY_2, S, &event, &result, true, &asked, &pulsed));
	CHECK(!asked && !pulsed && result.disposition == SUPPRESS);
	CHECK(NavProcessHookEventLocked(WM_KEYDOWN, &KEY_Q, S, &event, &result, true, &asked, &pulsed));
	CHECK(!asked && result.disposition == PASS && S->menu_undisguised == 0);
	CHECK(NavProcessHookEventLocked(WM_KEYUP, &(KBDLLHOOKSTRUCT){.vkCode = VK_LMENU}, S, &event, &result, true, &asked, &pulsed));
	CHECK(S->downstream_modifiers_lr == 0 && S->physical_modifiers_lr == 0);
}

/* ===================================== */
/* ======= 6/ Front of the Hooks ======= */
/* ===================================== */

/* Only what AutoHotkey sent moved its hook in front of this one. */
static void reassertion_wanted(void)
{
	static const struct { uint32_t flags; uint64_t marker; bool wanted; } rows[] = {
		{LLKHF_INJECTED, 0xFFC3D44D, true}, {LLKHF_INJECTED, 0xFFC3D44F, true}, {LLKHF_INJECTED, 0xFFC3D450, false},
		{LLKHF_INJECTED, 0xFFC3D3E9, true}, {LLKHF_INJECTED, 0xFFC3D3E8, false}, {LLKHF_INJECTED, REPLAY_MARKER, false},
		{LLKHF_INJECTED, 0, false}, {0, 0xFFC3D44D, false}, {LLKHF_EXTENDED | LLKHF_LOWER_IL_INJECTED, 0xFFC3D44D, false},
		{LLKHF_INJECTED | LLKHF_EXTENDED, 0xFFC3D44D, true}};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("row %zu", index);
		CHECK(NavHookReassertWanted(rows[index].flags, rows[index].marker) == rows[index].wanted);
	}
}

static void reassertion_armed(void)
{
	enum { TIMER = 0x3300 };
	begin();
	S->reassert_stage = 2;
	S->hook_injected_armed = 6;
	S->hook_reinstall_failures = 8;
	remember();
	NavArmHookReassertLocked(S);
	S->reassert_timer = (HANDLE)TIMER;
	S->draining = 1;
	NavArmHookReassertLocked(S);
	silence();
	S->draining = 0;
	/* Eight milliseconds from now, in the tenths of microseconds of Windows, once. */
	NavArmHookReassertLocked(S);
	heard(ARMED, TIMER, (uintptr_t)-80000, 0, FALSE);
	silence();
	g_before.reassert_timer = (HANDLE)TIMER;
	g_before.reassert_stage = 1;
	g_before.hook_injected_armed = 7;
	CHECK(unchanged());

	S->reassert_stage = 2;
	g_timer_error = ERROR_INVALID_HANDLE;
	NavArmHookReassertLocked(S);
	heard(ARMED, TIMER, (uintptr_t)-80000, 0, FALSE);
	silence();
	g_before.reassert_stage = 2;
	g_before.hook_reinstall_failures = 9;
	g_before.hook_failure_error = ERROR_INVALID_HANDLE;
	CHECK(unchanged());
}

/* =============================== */
/* ======= 7/ Press Ledger ======= */
/* =============================== */

/* The flags of a key in the ledger: 1 really down, 2 hidden, 4 made by the system. */
static uint32_t ledger(uint16_t sc)
{
	uint64_t sequence;
	return ErgoptiLedger_Query(&S->key_ledger, sc, true, &sequence);
}

static void ledger_before(void)
{
	const struct { const char *what; KBDLLHOOKSTRUCT event; bool physical; uint16_t sc; uint32_t flags; } rows[] = {
		{"a real key", {.scanCode = 0x1E}, true, 0x01E, 1},
		{"an extended one", {.scanCode = 0x1C, .flags = LLKHF_EXTENDED}, true, 0x11C, 1},
		{"the Ctrl of AltGr", {.scanCode = 0x21D}, false, 0x01D, 4},
		{"a sent key", {.scanCode = 0x1E, .flags = LLKHF_INJECTED}, false, 0x01E, 0},
		{"a lower integrity key", {.scanCode = 0x1E, .flags = LLKHF_LOWER_IL_INJECTED}, false, 0x01E, 0},
		{"the owner's replay", {.scanCode = 0x1E, .flags = LLKHF_INJECTED, .dwExtraInfo = REPLAY_MARKER}, false, 0x01E, 3},
		{"its stamp at a lower integrity", {.scanCode = 0x1E, .flags = LLKHF_INJECTED | LLKHF_LOWER_IL_INJECTED, .dwExtraInfo = REPLAY_MARKER}, false, 0x01E, 0}};
	for (size_t index = 0; index < COUNT(rows); ++index)
		for (int with_alt = 0; with_alt < 2; ++with_alt) {
			bool physical = !rows[index].physical;
			ROW("%s, Alt %d", rows[index].what, with_alt);
			begin();
			NavLedgerObserveBeforeLocked(S, with_alt ? WM_SYSKEYDOWN : WM_KEYDOWN, &rows[index].event, &physical);
			CHECK(physical == rows[index].physical && ledger(rows[index].sc) == rows[index].flags);
			CHECK(ledger(rows[index].sc ^ 0x100) == 0);
			physical = !rows[index].physical;
			NavLedgerObserveBeforeLocked(S, with_alt ? WM_SYSKEYUP : WM_KEYUP, &rows[index].event, &physical);
			CHECK(physical == rows[index].physical && ledger(rows[index].sc) == 0);
		}
}

static void ledger_after(void)
{
	static const struct { const char *what; WPARAM message; DWORD flags; ErgoptiLedger_Disposition fate; uint32_t left; } rows[] = {
		{"a press passed", WM_KEYDOWN, 0, ERGOPTI_LEDGER_PASSED, 1}, {"a press taken", WM_KEYDOWN, 0, ERGOPTI_LEDGER_CONSUMED, 3},
		{"a press waiting, with Alt", WM_SYSKEYDOWN, LLKHF_EXTENDED, ERGOPTI_LEDGER_CAPTURED, 3},
		{"a release", WM_KEYUP, 0, ERGOPTI_LEDGER_CONSUMED, 0}, {"a release with Alt", WM_SYSKEYUP, LLKHF_EXTENDED, ERGOPTI_LEDGER_CONSUMED, 0}};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		/* The bits the system adds above the byte name no other key. */
		const KBDLLHOOKSTRUCT event = {.scanCode = 0x21C, .flags = rows[index].flags};
		const KBDLLHOOKSTRUCT real = {.scanCode = 0x1C, .flags = rows[index].flags};
		bool physical;
		ROW("%s", rows[index].what);
		begin();
		NavLedgerObserveBeforeLocked(S, WM_KEYDOWN, &real, &physical);
		NavLedgerObserveAfterLocked(S, rows[index].message, &event, rows[index].fate);
		CHECK(ledger(rows[index].flags ? 0x11C : 0x01C) == rows[index].left);
	}
}

static const CCase tests[] = {
		{"keyboard snapshot", keyboard_snapshot},
		{"sides", sides},
		{"first snapshot", first_snapshot},
		{"sent holds", sent_holds},
		{"sent holds full", sent_holds_full},
		{"trusted modifiers", trusted_modifiers},
		{"stale modifiers", stale_modifiers},
		{"built event", built_event},
		{"modifier owners", modifier_owners},
		{"downstream modifiers", downstream_modifiers},
		{"naked menus", naked_menus},
		{"armed guard", armed_guard},
		{"refused mask", refused_mask},
		{"untaken profile", untaken_profile},
		{"pulse", pulse},
		{"delivery", delivery},
		{"not a key", not_a_key},
		{"passed keys", passed_keys},
		{"captured keys", captured_keys},
		{"taken digit", taken_digit},
		{"untaken digit", untaken_digit},
		{"owner gone meanwhile", owner_gone_meanwhile},
		{"drained stop", drained_stop},
		{"processed event", processed_event},
		{"reassertion wanted", reassertion_wanted},
		{"reassertion armed", reassertion_armed},
		{"ledger before", ledger_before},
		{"ledger after", ledger_after},
	};

RUN_CASES(tests)
