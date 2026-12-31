// apps/ergoptia/src/windows/tests/unit/platform/native/nav_decisions_edges_test.c

/*
 * MODULE: Edges of the Navigation Decisions
 * DESCRIPTION:
 * The owner decides which key a suggestion takes, which one passes and which one
 * waits for its replay. The scenarios beside the source follow whole gestures;
 * these cases change one fact at a time and state what becomes of the key, and
 * that a refusal leaves the owner as it was.
 */
#include "nav_edges_fixture.h"

/* =================================== */
/* ======= 1/ Owners and Plans ======= */
/* =================================== */

/* Unloading or a new thread is nobody's business here: only the attach is answered. */
static void library_attach(void)
{
	const struct { DWORD reason; bool attach; } rows[] = {{0, false}, {1, true}, {2, false}, {3, false}};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("reason %zu", index);
		CHECK(DllMain((HINSTANCE)0x77, rows[index].reason, NULL) == TRUE);
		if (rows[index].attach) heard(UNTHREADED, 0x77, 0, 0, 0);
		silence();
	}
}

/* The lock is made once; a refusal is kept and the next call tries again. */
static void lock_made_once(void)
{
	g_no_lock = TRUE;
	CHECK(!NavEnsureInitialized());
	heard(LOCK_MADE, (uintptr_t)&S->lock, 4000, 0, 0);
	CHECK(g_nav_initialization_error == ERROR_NOT_ENOUGH_MEMORY);
	g_no_lock = FALSE;
	CHECK(NavEnsureInitialized());
	heard(LOCK_MADE, (uintptr_t)&S->lock, 4000, 0, 0);
	CHECK(NavEnsureInitialized());
	silence();
}

/* Zero names nothing, so no counter ever gives it. */
static void identities(void)
{
	const struct { uint64_t from, to; } rows[] = {{0, 1}, {1, 2}, {41, 42}, {UINT64_MAX - 1, UINT64_MAX}, {UINT64_MAX, 1}};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		uint64_t counter = rows[index].from;
		ROW("identity %zu", index);
		CHECK(NavNextIdentity(&counter) == rows[index].to);
		CHECK(counter == rows[index].to);
	}
}

static void nullable_handle(void)
{
	NavCloseHandle(NULL);
	silence();
	NavCloseHandle((HANDLE)0x55);
	heard(CLOSED, 0x55, 0, 0, 0);
	silence();
}

typedef struct Span {
	const char *name;
	size_t at, size;
} Span;
#define SPAN(field) {#field, offsetof(NavState, field), sizeof(((NavState *)0)->field)}
/* What belongs to the hook thread, or must never be used twice. */
static const Span KEPT[] = {
	SPAN(lock), SPAN(thread_handle), SPAN(ready_event), SPAN(stop_event), SPAN(thread_id), SPAN(hook), SPAN(reassert_timer),
	SPAN(reassert_stage), SPAN(reassert_high_resolution), SPAN(hook_keys_seen), SPAN(hook_injected_armed), SPAN(hook_reinstalls),
	SPAN(hook_reinstall_failures), SPAN(hook_failure_error), SPAN(key_ledger), SPAN(desktop_watch), SPAN(key_ledger_resets),
	SPAN(terminal_capture_serial)};
static const Span CLEARED[] = {
	SPAN(wake_window), SPAN(wake_message), SPAN(last_os_error), SPAN(running), SPAN(suspended), SPAN(transition),
	SPAN(physical_modifiers_lr), SPAN(active_plan_valid), SPAN(prepared_plan_valid), SPAN(profile_plan_valid),
	SPAN(profile_transition), SPAN(startup_cancelled), SPAN(draining), SPAN(menu_guard_passed_lr), SPAN(menu_undisguised),
	SPAN(downstream_modifiers_lr), SPAN(held_key_overflowed), SPAN(menu_guard_suppressed_lr), SPAN(active_plan), SPAN(prepared_plan),
	SPAN(profile_plan), SPAN(staged_profile_plan), SPAN(active_plan_generation), SPAN(prepared_plan_generation),
	SPAN(next_plan_generation), SPAN(active_owner), SPAN(staged_owner), SPAN(profile_owner), SPAN(staged_profile_owner),
	SPAN(active_swap_ticket), SPAN(next_swap_ticket), SPAN(active_profile_swap_ticket), SPAN(next_profile_swap_ticket),
	SPAN(profile_plan_generation), SPAN(staged_profile_plan_generation), SPAN(next_profile_plan_generation),
	SPAN(next_receipt_sequence), SPAN(receipts), SPAN(held_keys), SPAN(injected_modifiers), SPAN(terminal_down_sequences),
	SPAN(terminal_transformed_down), SPAN(terminal_routes), SPAN(terminal_output), SPAN(terminal_next_sequence),
	SPAN(terminal_capture_base_sequence), SPAN(terminal_clock_epoch), SPAN(terminal_clock_tick), SPAN(terminal_clock_started),
	SPAN(terminal_caps_uncertain), SPAN(terminal_modifiers_uncertain), SPAN(terminal_routes_uncertain), SPAN(terminal_token),
	SPAN(terminal_release_active), SPAN(terminal_replay_modifiers_lr), SPAN(terminal_phase), SPAN(terminal_prefix_queued),
	SPAN(terminal_queued), SPAN(terminal_replayed), SPAN(terminal_last_os_error), SPAN(terminal_release_kind), SPAN(terminal_events)};

static void holds_only(const Span *spans, size_t count, uint8_t value)
{
	for (size_t index = 0; index < count; ++index) {
		ROW("%s", spans[index].name);
		for (size_t at = 0; at < spans[index].size; ++at)
			CHECK(((const uint8_t *)S)[spans[index].at + at] == value);
	}
}
/* A used owner whose route table is absent: every other byte is in use. */
static void fill_without_routes(void)
{
	memset(S, 0xA5, sizeof(*S));
	S->terminal_routes.initialized = 0;
	S->terminal_routes.owner = 0;
	S->terminal_routes.storage_owner = 0;
	S->terminal_routes.routes = NULL;
	S->terminal_routes.route_count = 0;
}
static const ErgoptiReplay_Route LETTER = {.recipe_id = 11, .route_id = 1, .code = 0x1E, .axis = ERGOPTI_REPLAY_SCAN,
	.kind = ERGOPTI_REPLAY_CHARACTER, .target_scan = 0x30};

/* A stopped owner forgets every plan, hold, receipt and captured key. */
static void reset_forgets(void)
{
	for (int registered = 0; registered < 2; ++registered) {
		fill_without_routes();
		if (registered) {
			memset(&S->terminal_routes, 0, sizeof(S->terminal_routes));
			CHECK(ErgoptiReplay_Initialize(&S->terminal_routes, 700) == 0);
			CHECK(ErgoptiReplay_Register(&S->terminal_routes, 700, 5, 81, &LETTER, 1) == 0);
		}
		CHECK(NavResetSemanticStateLocked(S) == ERGOPTI_NAV_STATUS_OK);
		holds_only(KEPT, COUNT(KEPT), 0xA5);
		holds_only(CLEARED, COUNT(CLEARED), 0);
		/* No thread has answered yet. */
		CHECK(S->thread_start_status == 2 && S->thread_exit_status == 2);
	}
}

/* A route table nobody can release is never forgotten: nothing else is either. */
static void reset_refused(void)
{
	for (int fact = 0; fact < 6; ++fact) {
		ROW("fact %d", fact);
		fill_without_routes();
		if (fact == 0) S->terminal_routes.routes = (ErgoptiReplay_Route *)&LETTER;
		if (fact == 1) S->terminal_routes.storage_owner = 1;
		if (fact == 2) S->terminal_routes.owner = 1;
		if (fact == 3) S->terminal_routes.route_count = 1;
		if (fact == 4) S->terminal_routes.initialized = 1;
		if (fact == 5) {
			S->terminal_routes.initialized = 1;
			S->terminal_routes.owner = 700;
			S->terminal_routes.storage_owner = 1;
		}
		remember();
		CHECK(NavResetSemanticStateLocked(S) == ERGOPTI_NAV_STATUS_INVALID_STATE);
		CHECK(unchanged());
	}
}

static const ErgoptiNav_Owner OWNER = {.token = 7, .epoch = 9, .slot_count = 3, .active_index = 2};
static const ErgoptiNav_Owner NO_OWNER;
static const ErgoptiNav_ProfileOwner PROFILES = {.token = 7, .epoch = 9, .profile_count = 5};
static const ErgoptiNav_ProfileOwner NO_PROFILES;

static void owner_facts(void)
{
	const struct { const char *what; ErgoptiNav_Owner owner; bool sound; } rows[] = {
		{"an owner", OWNER, true},
		{"no owner", NO_OWNER, true},
		{"no epoch", WITH(OWNER, s.epoch = 0), false},
		{"no slot", WITH(OWNER, s.slot_count = 0; s.active_index = 0), false},
		{"no slot but an index", WITH(OWNER, s.slot_count = 0; s.active_index = 1), false},
		{"one slot", WITH(OWNER, s.slot_count = 1; s.active_index = 1), true},
		{"ten slots", WITH(OWNER, s.slot_count = 10), true},
		{"eleven slots", WITH(OWNER, s.slot_count = 11), false},
		{"index zero", WITH(OWNER, s.active_index = 0), false},
		{"the first index", WITH(OWNER, s.active_index = 1), true},
		{"the last index", WITH(OWNER, s.active_index = 3), true},
		{"past the last index", WITH(OWNER, s.active_index = 4), false},
		{"an index guard", WITH(OWNER, s.require_index_match = 1), true},
		{"an unknown guard", WITH(OWNER, s.require_index_match = 2), false},
		{"the first reserved byte", WITH(OWNER, s.reserved[0] = 1), false},
		{"the last reserved byte", WITH(OWNER, s.reserved[4] = 1), false},
		{"no owner, an epoch", WITH(NO_OWNER, s.epoch = 1), false},
		{"no owner, a slot", WITH(NO_OWNER, s.slot_count = 1), false},
		{"no owner, an index", WITH(NO_OWNER, s.active_index = 1), false},
		{"no owner, a guard", WITH(NO_OWNER, s.require_index_match = 1), false},
		{"no owner, a reserved byte", WITH(NO_OWNER, s.reserved[2] = 1), false},
		{"no token but the rest of an owner", WITH(OWNER, s.token = 0), false}};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		CHECK(NavOwnerIsValid(&rows[index].owner) == rows[index].sound);
	}
	CHECK(!NavOwnerIsValid(NULL));
}

static void profile_owner_facts(void)
{
	const struct { const char *what; ErgoptiNav_ProfileOwner owner; bool sound; } rows[] = {
		{"profiles", PROFILES, true},
		{"no profiles", NO_PROFILES, true},
		{"no epoch", WITH(PROFILES, s.epoch = 0), false},
		{"none", WITH(PROFILES, s.profile_count = 0), false},
		{"one", WITH(PROFILES, s.profile_count = 1), true},
		{"nine", WITH(PROFILES, s.profile_count = 9), true},
		{"ten", WITH(PROFILES, s.profile_count = 10), false},
		{"the first reserved byte", WITH(PROFILES, s.reserved[0] = 1), false},
		{"the last reserved byte", WITH(PROFILES, s.reserved[6] = 1), false},
		{"no token, an epoch", WITH(NO_PROFILES, s.epoch = 1), false},
		{"no token, a count", WITH(NO_PROFILES, s.profile_count = 1), false},
		{"no token, a reserved byte", WITH(NO_PROFILES, s.reserved[3] = 1), false}};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		CHECK(NavProfileOwnerIsValid(&rows[index].owner) == rows[index].sound);
	}
	CHECK(!NavProfileOwnerIsValid(NULL));
}

typedef struct RouteFact {
	const char *what;
	int route;
	ErgoptiNav_Binding binding;
	bool sound;
} RouteFact;

/* Each row writes one route of a sound plan, held in storage of its exact size. */
static void judge_routes(const RouteFact *rows, size_t count, size_t routes, void (*fill)(ErgoptiNav_Binding *), bool (*valid)(const ErgoptiNav_Binding *))
{
	for (size_t index = 0; index < count; ++index) {
		ErgoptiNav_Binding *plan = malloc(routes * sizeof(*plan));
		ROW("%s", rows[index].what);
		fill(plan);
		CHECK(valid(plan));
		plan[rows[index].route] = rows[index].binding;
		CHECK(valid(plan) == rows[index].sound);
		free(plan);
	}
}

static void profile_plan_facts(void)
{
	/* The last route: Ctrl+9, for the ninth profile. */
	static const ErgoptiNav_Binding nine = {.axis = 2, .action = 3, .modifiers = 1, .code = 10, .target = 9, .input_level = 2};
	const RouteFact rows[] = {
		{"as built", 8, nine, true},
		{"the first reserved byte", 8, WITH(nine, s.reserved[0] = 1), false},
		{"the last reserved byte", 8, WITH(nine, s.reserved[2] = 1), false},
		{"no axis", 8, WITH(nine, s.axis = 0), false},
		{"an unknown axis", 8, WITH(nine, s.axis = 3), false},
		{"no code", 8, WITH(nine, s.code = 0), false},
		{"the last virtual key", 8, WITH(nine, s.axis = 1; s.code = 0xFF), true},
		{"past the virtual keys", 8, WITH(nine, s.axis = 1; s.code = 0x100), false},
		{"the last scan code", 8, WITH(nine, s.code = 0x1FF), true},
		{"past the scan codes", 8, WITH(nine, s.code = 0x200), false},
		{"every modifier", 8, WITH(nine, s.modifiers = 0x0F), true},
		{"an unknown modifier", 8, WITH(nine, s.modifiers = 0x11), false},
		{"the highest unknown modifier", 8, WITH(nine, s.modifiers = 0x81), false},
		{"a jump", 8, WITH(nine, s.action = 2), false},
		{"an unknown action", 8, WITH(nine, s.action = 4), false},
		{"passed on", 8, WITH(nine, s.pass_through = 1), false},
		{"a move down", 8, WITH(nine, s.delta = 1), false},
		{"a move up", 8, WITH(nine, s.delta = -1), false},
		{"no target", 8, WITH(nine, s.target = 0), false},
		{"a tenth target", 8, WITH(nine, s.target = 10), false},
		{"the target of the first", 8, WITH(nine, s.target = 1), false},
		{"the target of the one before", 8, WITH(nine, s.target = 8), false},
		{"the highest level", 8, WITH(nine, s.input_level = 100), true},
		{"past the highest level", 8, WITH(nine, s.input_level = 101), false},
		{"the key of the first", 8, WITH(nine, s.code = 2), false},
		{"the key of the one before", 8, WITH(nine, s.code = 9), false},
		{"that key with another modifier", 8, WITH(nine, s.code = 9; s.modifiers = 4), true},
		{"that code on the other axis", 8, WITH(nine, s.code = 9; s.axis = 1), true}};
	judge_routes(rows, COUNT(rows), 9, profile_plan, NavProfilePlanIsValid);
}

static void nav_plan_facts(void)
{
	static const ErgoptiNav_Binding up = {.axis = 1, .action = 1, .pass_through = 1, .code = VK_UP, .delta = -1, .input_level = 2};
	/* The last route: Alt+0, for the tenth line. */
	static const ErgoptiNav_Binding ten = {.axis = 1, .action = 2, .modifiers = 2, .code = '0', .target = 10, .input_level = 2};
	const RouteFact rows[] = {
		{"as built", 11, ten, true},
		{"the first reserved byte", 11, WITH(ten, s.reserved[0] = 1), false},
		{"the last reserved byte", 11, WITH(ten, s.reserved[2] = 1), false},
		{"no axis", 11, WITH(ten, s.axis = 0), false},
		{"an unknown axis", 11, WITH(ten, s.axis = 3), false},
		{"no code", 11, WITH(ten, s.code = 0), false},
		{"the last virtual key", 11, WITH(ten, s.code = 0xFF), true},
		{"past the virtual keys", 11, WITH(ten, s.code = 0x100), false},
		{"the last scan code", 11, WITH(ten, s.axis = 2; s.code = 0x1FF), true},
		{"past the scan codes", 11, WITH(ten, s.axis = 2; s.code = 0x200), false},
		{"every modifier", 11, WITH(ten, s.modifiers = 0x0F), true},
		{"an unknown modifier", 11, WITH(ten, s.modifiers = 0x12), false},
		{"the highest unknown modifier", 11, WITH(ten, s.modifiers = 0x82), false},
		{"the highest level", 11, WITH(ten, s.input_level = 100), true},
		{"past the highest level", 11, WITH(ten, s.input_level = 101), false},
		{"no action", 11, WITH(ten, s.action = 0), false},
		{"a profile", 11, WITH(ten, s.action = 3), false},
		{"a jump passed on", 11, WITH(ten, s.pass_through = 1), false},
		{"a jump that moves", 11, WITH(ten, s.delta = 1), false},
		{"a jump that moves back", 11, WITH(ten, s.delta = -1), false},
		{"a jump nowhere", 11, WITH(ten, s.target = 0), false},
		{"a jump past the lines", 11, WITH(ten, s.target = 11), false},
		{"a jump to the first line, twice", 11, WITH(ten, s.target = 1), false},
		{"a jump to the line before, twice", 11, WITH(ten, s.target = 9), false},
		{"the key of the first jump", 11, WITH(ten, s.code = '1'), false},
		{"the key of the jump before", 11, WITH(ten, s.code = '9'), false},
		{"the key of the arrow", 11, WITH(ten, s.code = VK_UP; s.modifiers = 0), false},
		{"that key with another modifier", 11, WITH(ten, s.code = '9'; s.modifiers = 4), true},
		{"that code on the other axis", 11, WITH(ten, s.code = '9'; s.axis = 2), true},
		{"the arrow as built", 0, up, true},
		{"an arrow kept", 0, WITH(up, s.pass_through = 0), false},
		{"an arrow passed twice over", 0, WITH(up, s.pass_through = 2), false},
		{"an arrow with a target", 0, WITH(up, s.target = 1), false},
		{"an arrow that stays", 0, WITH(up, s.delta = 0), false},
		{"an arrow two lines up", 0, WITH(up, s.delta = -2), false},
		{"an arrow two lines down", 0, WITH(up, s.delta = 2), false},
		{"two arrows down", 0, WITH(up, s.delta = 1), false},
		{"the other arrow stays", 1, WITH(up, s.code = VK_DOWN; s.delta = 0), false},
		{"the other arrow two lines down", 1, WITH(up, s.code = VK_DOWN; s.delta = 2), false},
		{"two arrows up", 1, WITH(up, s.code = VK_DOWN), false},
		{"a second arrow up instead of a line", 11, WITH(up, s.code = 0x70), false},
		{"a second arrow down instead of a line", 11, WITH(up, s.code = 0x70; s.delta = 1), false}};
	judge_routes(rows, COUNT(rows), 12, nav_plan, NavPlanIsValid);
}

static void event_facts(void)
{
	static const ErgoptiNav_TestEvent event = {.vk = 0x31, .sc = 2, .modifiers = 2, .kind = 1};
	const struct { const char *what; ErgoptiNav_TestEvent event; bool sound; } rows[] = {
		{"a press", event, true},
		{"a release", WITH(event, s.kind = 2), true},
		{"no kind", WITH(event, s.kind = 0), false},
		{"an unknown kind", WITH(event, s.kind = 3), false},
		{"lower integrity", WITH(event, s.injected = 2), true},
		{"an unknown origin", WITH(event, s.injected = 3), false},
		{"a reserved byte", WITH(event, s.reserved = 1), false},
		{"every modifier", WITH(event, s.modifiers = 0x0F), true},
		{"an unknown modifier", WITH(event, s.modifiers = 0x10), false},
		{"the highest unknown modifier", WITH(event, s.modifiers = 0x80), false},
		{"the last virtual key", WITH(event, s.vk = 0xFF), true},
		{"past the virtual keys", WITH(event, s.vk = 0x100), false},
		{"the last scan code", WITH(event, s.sc = 0x1FF), true},
		{"past the scan codes", WITH(event, s.sc = 0x200), false}};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		CHECK(NavTestEventIsValid(&rows[index].event) == rows[index].sound);
	}
	CHECK(!NavTestEventIsValid(NULL));
}

/* ============================== */
/* ======= 2/ Who May Act ======= */
/* ============================== */

/* A hundred and one stamps are AutoHotkey's; the one beside them on either side is not. */
static void send_levels(void)
{
	const struct { uint64_t marker; bool known; uint8_t level; } rows[] = {
		{0xFFC3D44Dull, true, 0}, {0xFFC3D44Cull, true, 1}, {0xFFC3D3E9ull, true, 100}, {0xFFC3D3E8ull, false, 0},
		{0xFFC3D44Eull, false, 0}, {0, false, 0}, {0x1FFC3D44Dull, false, 0}, {UINT64_MAX, false, 0}};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		uint8_t level = 77;
		const ErgoptiNav_TestEvent event = {.extra_info = rows[index].marker, .injected = 1};
		ROW("marker %zu", index);
		CHECK(NavTryDecodeAhkSendLevel(&event, &level) == rows[index].known);
		CHECK(level == (rows[index].known ? rows[index].level : 77));
	}
}

static void eligible_inputs(void)
{
	const struct { const char *what; uint8_t injected; uint64_t marker; bool eligible; } rows[] = {
		{"a real key", 0, 0, true},
		{"a real key, whatever it is stamped", 0, AHK_MARKER, true},
		{"sent above the level", 1, AHK_MARKER - 3, true},
		{"sent at the level", 1, AHK_MARKER - 2, false},
		{"sent below the level", 1, AHK_MARKER - 1, false},
		{"sent by an unknown program", 1, 0x1234, false},
		{"a lower integrity one with a high stamp", 2, AHK_MARKER - 100, false}};
	const ErgoptiNav_Binding binding = {.input_level = 2};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		const ErgoptiNav_TestEvent event = {.injected = rows[index].injected, .extra_info = rows[index].marker};
		ROW("%s", rows[index].what);
		CHECK(NavInputIsEligible(&event, &binding) == rows[index].eligible);
	}
}

/* A route names one axis, one code and exact modifiers. */
static void route_lookup(void)
{
	ErgoptiNav_TestEvent event;
	begin();
	for (int target = 1; target <= 10; ++target) {
		event = key((uint16_t)('0' + target % 10), ALT, DOWN);
		ROW("target %d", target);
		CHECK(NavFindRouteLocked(S, &event) == target + 1);
	}
	for (int target = 1; target <= 9; ++target) {
		/* The digit row in another layout: only its scan code tells. */
		event = (ErgoptiNav_TestEvent){.vk = 0x99, .sc = (uint16_t)(target + 1), .modifiers = CONTROL, .kind = DOWN};
		CHECK(NavFindProfileRouteLocked(S, &event) == target - 1);
		event.modifiers = CONTROL | SHIFT;
		CHECK(NavFindProfileRouteLocked(S, &event) == -1);
	}
	event = key(VK_UP, 0, DOWN);
	CHECK(NavFindRouteLocked(S, &event) == 0);
	event = key(VK_UP, SHIFT, DOWN);
	CHECK(NavFindRouteLocked(S, &event) == -1);
	event = key('3', 0, DOWN);
	CHECK(NavFindRouteLocked(S, &event) == -1);

	/* A plan being prepared stands just after the active one, and routes nothing. */
	event = key(0x70, 0, DOWN);
	S->prepared_plan[0] = (ErgoptiNav_Binding){.axis = 1, .action = 2, .code = 0x70, .target = 1};
	S->staged_profile_plan[0] = (ErgoptiNav_Binding){.axis = 1, .action = 3, .code = 0x70, .target = 1};
	CHECK(NavFindRouteLocked(S, &event) == -1);
	CHECK(NavFindProfileRouteLocked(S, &event) == -1);
	CHECK(NavFindConsumedIdentityBindingLocked(S, &event) == NULL);

	event = key(VK_UP, 0, DOWN);
	S->active_plan_valid = 0;
	CHECK(NavFindRouteLocked(S, &event) == -1);
	event = (ErgoptiNav_TestEvent){.sc = 2, .modifiers = CONTROL, .kind = DOWN};
	CHECK(NavFindProfileRouteLocked(S, &event) == 0);
	S->profile_plan_valid = 0;
	CHECK(NavFindProfileRouteLocked(S, &event) == -1);
}

/* The digit of a route is known without its modifiers; an arrow is never kept. */
static void consumed_identity(void)
{
	ErgoptiNav_TestEvent event;
	begin();
	event = key('1', SHIFT, DOWN);
	CHECK(NavFindConsumedIdentityBindingLocked(S, &event) == &S->active_plan[2]);
	event = key('0', 0, DOWN);
	CHECK(NavFindConsumedIdentityBindingLocked(S, &event) == &S->active_plan[11]);
	event = (ErgoptiNav_TestEvent){.vk = 0x99, .sc = 2};
	CHECK(NavFindConsumedIdentityBindingLocked(S, &event) == &S->profile_plan[0]);
	event.sc = 10;
	CHECK(NavFindConsumedIdentityBindingLocked(S, &event) == &S->profile_plan[8]);
	event.sc = 11;
	CHECK(NavFindConsumedIdentityBindingLocked(S, &event) == NULL);
	event = key(VK_UP, 0, DOWN);
	CHECK(NavFindConsumedIdentityBindingLocked(S, &event) == NULL);

	event = key('1', 0, DOWN);
	S->active_plan_valid = 0;
	CHECK(NavFindConsumedIdentityBindingLocked(S, &event) == &S->profile_plan[0]);
	S->profile_plan[0].pass_through = 1;
	CHECK(NavFindConsumedIdentityBindingLocked(S, &event) == NULL);
	event = key('2', 0, DOWN);
	S->profile_plan_valid = 0;
	CHECK(NavFindConsumedIdentityBindingLocked(S, &event) == NULL);

	/* The order of a plan is free: a digit can be its first route. */
	S->active_plan_valid = 1;
	S->active_plan[0] = (ErgoptiNav_Binding){.axis = 1, .action = 2, .code = 0x70, .target = 1};
	event = key(0x70, 0, DOWN);
	CHECK(NavFindConsumedIdentityBindingLocked(S, &event) == &S->active_plan[0]);
}

static void pending_profiles(void)
{
	static const ErgoptiNav_Receipt chosen = {.owner_token = PROFILE_TOKEN, .action = 3, .target_index = 4};
	const struct { const char *what; uint8_t state; ErgoptiNav_Receipt receipt; uint16_t mask; } rows[] = {
		{"queued", 1, chosen, 0x008},
		{"claimed", 2, chosen, 0x008},
		{"done", 0, chosen, 0},
		{"a jump", 1, WITH(chosen, s.action = 2), 0},
		{"another order", 1, WITH(chosen, s.owner_token = NAV_TOKEN), 0},
		{"no target", 1, WITH(chosen, s.target_index = 0), 0},
		{"the first target", 1, WITH(chosen, s.target_index = 1), 0x001},
		{"the last target", 1, WITH(chosen, s.target_index = 9), 0x100},
		{"past the targets", 1, WITH(chosen, s.target_index = 10), 0}};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		static const int places[] = {0, 5, 63};
		for (size_t place = 0; place < COUNT(places); ++place) {
			begin();
			S->receipts[places[place]] = (NavReceiptSlot){rows[index].state, rows[index].receipt};
			ROW("%s, slot %d", rows[index].what, places[place]);
			CHECK(NavProfilePendingMaskLocked(S, PROFILE_TOKEN) == rows[index].mask);
			CHECK(NavHasPendingReceiptLocked(S) == (rows[index].state != 0));
		}
	}
	begin();
	S->receipts[3] = (NavReceiptSlot){1, WITH(chosen, s.target_index = 2)};
	S->receipts[9] = (NavReceiptSlot){2, WITH(chosen, s.target_index = 7)};
	CHECK(NavProfilePendingMaskLocked(S, PROFILE_TOKEN) == 0x042);

	begin();
	memcpy(PAST(S->receipts), &(NavReceiptSlot){1, chosen}, sizeof(NavReceiptSlot));
	CHECK(NavProfilePendingMaskLocked(S, PROFILE_TOKEN) == 0);
	CHECK(!NavHasPendingReceiptLocked(S));
}

static void free_receipts(void)
{
	begin();
	CHECK(NavFindFreeReceiptLocked(S) == 0);
	for (int slot = 0; slot < 64; ++slot) S->receipts[slot].state = (uint8_t)(1 + slot % 2);
	/* The table of held keys, empty, stands after a full queue. */
	CHECK(NavFindFreeReceiptLocked(S) == -1);
	S->receipts[63].state = 0;
	CHECK(NavFindFreeReceiptLocked(S) == 63);
	S->receipts[7].state = 0;
	CHECK(NavFindFreeReceiptLocked(S) == 7);
}

/* A release balances its own press: same key, same origin and, when sent, same sender. */
static void held_keys(void)
{
	static const NavHeldKey digit = {.active = 1, .mode = 2, .axis = 1, .code = '1', .extra_info = 5};
	static const ErgoptiNav_TestEvent press = {.vk = '1', .sc = 2, .kind = DOWN, .extra_info = 5};
	const struct { const char *what; NavHeldKey held; ErgoptiNav_TestEvent event; bool same; } rows[] = {
		{"the same key", digit, press, true},
		{"nothing held", WITH(digit, s.active = 0), press, false},
		{"another key", digit, WITH(press, s.vk = '2'), false},
		{"another scan code", digit, WITH(press, s.sc = 3), true},
		{"held by its scan code", WITH(digit, s.axis = 2; s.code = 2), WITH(press, s.vk = 0x99), true},
		{"a real key stamped otherwise", digit, WITH(press, s.extra_info = 6), true},
		{"sent, held as real", digit, WITH(press, s.injected = 1), false},
		{"real, held as sent", WITH(digit, s.injected = 1), press, false},
		{"sent by the same", WITH(digit, s.injected = 1), WITH(press, s.injected = 1), true},
		{"sent by another", WITH(digit, s.injected = 1), WITH(press, s.injected = 1; s.extra_info = 6), false},
		{"other modifiers", digit, WITH(press, s.modifiers = SHIFT), true}};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		static const int places[] = {0, 31};
		for (size_t place = 0; place < COUNT(places); ++place) {
			begin();
			S->held_keys[places[place]] = rows[index].held;
			ROW("%s, slot %d", rows[index].what, places[place]);
			CHECK(NavFindHeldKeyLocked(S, &rows[index].event) == (rows[index].same ? places[place] : -1));
		}
	}
	begin();
	memcpy(PAST(S->held_keys), &digit, sizeof(digit));
	CHECK(NavFindHeldKeyLocked(S, &press) == -1);
	CHECK(!NavHasSuppressHoldLocked(S));
}

static void held_table(void)
{
	begin();
	CHECK(NavFindFreeHeldKeyLocked(S) == 0);
	for (int slot = 0; slot < 32; ++slot) S->held_keys[slot] = (NavHeldKey){.active = 1, .mode = 1};
	CHECK(NavFindFreeHeldKeyLocked(S) == -1);
	CHECK(!NavHasSuppressHoldLocked(S));
	S->held_keys[31].mode = 2;
	CHECK(NavHasSuppressHoldLocked(S));
	S->held_keys[31].active = 0;
	CHECK(!NavHasSuppressHoldLocked(S));
	CHECK(NavFindFreeHeldKeyLocked(S) == 31);
	S->held_keys[0] = (NavHeldKey){.active = 1, .mode = 2};
	CHECK(NavHasSuppressHoldLocked(S));
	S->held_keys[4].active = 0;
	CHECK(NavFindFreeHeldKeyLocked(S) == 4);
}

static void computed_targets(void)
{
	const struct { const char *what; uint8_t slots, active, action, target; int8_t delta; uint8_t reached; } rows[] = {
		{"up", 3, 2, 1, 0, -1, 1}, {"up from the first", 3, 1, 1, 0, -1, 3},
		{"down", 3, 2, 1, 0, 1, 3}, {"down from the last", 3, 3, 1, 0, 1, 1}, {"down from the first", 3, 1, 1, 0, 1, 2},
		{"up, two lines", 2, 2, 1, 0, -1, 1}, {"down, two lines", 2, 2, 1, 0, 1, 1},
		{"up, one line", 1, 1, 1, 0, -1, 0}, {"down, one line", 1, 1, 1, 0, 1, 0},
		{"to the last line", 3, 2, 2, 3, 0, 3}, {"past the last line", 3, 2, 2, 4, 0, 0}, {"to the only line", 1, 1, 2, 1, 0, 1},
		{"to the line already chosen", 3, 2, 2, 2, 0, 2}};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		uint8_t target = 77;
		const ErgoptiNav_Owner owner = {.token = 1, .epoch = 1, .slot_count = rows[index].slots, .active_index = rows[index].active};
		const ErgoptiNav_Binding binding = {.action = rows[index].action, .target = rows[index].target, .delta = rows[index].delta};
		ROW("%s", rows[index].what);
		CHECK(NavTryComputeTarget(&owner, &binding, &target) == (rows[index].reached != 0));
		CHECK(target == (rows[index].reached ? rows[index].reached : 77));
	}
}

/* =========================== */
/* ======= 3/ Dispatch ======= */
/* =========================== */

static ErgoptiNav_DispatchResult g_result;
/* Dispatches one event after a result nobody cleared; returns whether a mask is asked first. */
static bool dispatch(ErgoptiNav_TestEvent event, bool masked)
{
	memset(&g_result, 0xA5, sizeof(g_result));
	return NavDispatchLocked(S, &event, masked, &g_result);
}
static bool holds(int slot, uint8_t mode, uint8_t axis, uint16_t code)
{
	const NavHeldKey expected = {.active = 1, .mode = mode, .axis = axis, .code = code, .extra_info = 0x33};
	return memcmp(&S->held_keys[slot], &expected, sizeof(expected)) == 0;
}
static ErgoptiNav_TestEvent digit(uint16_t vk, uint8_t modifiers) { return WITH(key(vk, modifiers, DOWN), s.extra_info = 0x33); }

static bool receipt_is(int slot, ErgoptiNav_Receipt expected)
{
	return S->receipts[slot].state == 1 && memcmp(&S->receipts[slot].receipt, &expected, sizeof(expected)) == 0;
}

/* What each admitted key promises: its receipt in full, and only its own effect. */
static void admitted_keys(void)
{
	begin();
	/* Free places keep what an earlier key left there. */
	memset(&S->receipts[0].receipt, 0xA5, sizeof(S->receipts[0].receipt));
	memset(&S->held_keys[0], 0xA5, sizeof(S->held_keys[0]));
	S->held_keys[0].active = 0;
	CHECK(!dispatch(digit(VK_UP, 0), false));
	CHECK(same_result(&g_result, PASS, 1, 0, 41));
	CHECK(receipt_is(0, (ErgoptiNav_Receipt){.sequence = 41, .owner_token = NAV_TOKEN, .owner_epoch = NAV_EPOCH,
		.plan_generation = NAV_PLAN, .route_index = 0, .action = 1, .delta = -1, .from_index = 2, .target_index = 1, .pass_through = 1}));
	CHECK(S->active_owner.active_index == 1 && !S->held_keys[0].active);

	/* An arrow is never held: it repeats, one line each time. */
	CHECK(!dispatch(digit(VK_DOWN, 0), false));
	CHECK(same_result(&g_result, PASS, 1, 1, 42));
	CHECK(receipt_is(1, (ErgoptiNav_Receipt){.sequence = 42, .owner_token = NAV_TOKEN, .owner_epoch = NAV_EPOCH,
		.plan_generation = NAV_PLAN, .route_index = 1, .action = 1, .delta = 1, .from_index = 1, .target_index = 2, .pass_through = 1}));

	CHECK(!dispatch(digit('3', ALT), false));
	CHECK(same_result(&g_result, SUPPRESS, 1, 4, 43));
	CHECK(receipt_is(2, (ErgoptiNav_Receipt){.sequence = 43, .owner_token = NAV_TOKEN, .owner_epoch = NAV_EPOCH,
		.plan_generation = NAV_PLAN, .route_index = 4, .action = 2, .from_index = 2, .target_index = 3}));
	CHECK(S->active_owner.active_index == 3 && holds(0, 2, 1, '3'));

	CHECK(!dispatch(digit('5', CONTROL), false));
	CHECK(same_result(&g_result, SUPPRESS, 1, 4, 44));
	CHECK(receipt_is(3, (ErgoptiNav_Receipt){.sequence = 44, .owner_token = PROFILE_TOKEN, .owner_epoch = PROFILE_EPOCH,
		.plan_generation = PROFILE_PLAN, .route_index = 4, .action = 3, .target_index = 5}));
	CHECK(S->active_owner.active_index == 3 && holds(1, 2, 2, 6));
	CHECK(S->next_receipt_sequence == 44 && !S->held_key_overflowed);
}

/* A sent digit is held for its sender: the real key let go meanwhile is another one. */
static void sent_digit(void)
{
	const ErgoptiNav_TestEvent sent = WITH(key('3', ALT, DOWN), s.injected = 1; s.extra_info = AHK_MARKER - 3);
	begin();
	CHECK(!dispatch(sent, false));
	CHECK(g_result.disposition == SUPPRESS && S->held_keys[0].injected == 1 && S->held_keys[0].extra_info == AHK_MARKER - 3);
	CHECK(!dispatch(key('3', ALT, UP), false));
	CHECK(g_result.disposition == PASS && S->held_keys[0].active);
	CHECK(!dispatch(WITH(sent, s.kind = UP), false));
	CHECK(g_result.disposition == SUPPRESS && !S->held_keys[0].active);
}

/* One is an identity as good as any other: only zero names nobody. */
static void first_tokens(void)
{
	begin();
	S->active_owner.token = S->profile_owner.token = 1;
	CHECK(!dispatch(digit('3', ALT), false));
	CHECK(same_result(&g_result, SUPPRESS, 1, 4, 41) && S->receipts[0].receipt.owner_token == 1);
	CHECK(!dispatch(digit('5', CONTROL), false));
	CHECK(same_result(&g_result, SUPPRESS, 1, 4, 42) && S->receipts[1].receipt.owner_token == 1);
}

/* The fate of a key is settled at its press: repeats and release follow it. */
static void retained_holds(void)
{
	for (uint8_t mode = 1; mode <= 2; ++mode) {
		const uint8_t fate = mode == 2 ? SUPPRESS : PASS;
		ROW("mode %d", mode);
		begin();
		S->suspended = 1;
		S->held_keys[6] = (NavHeldKey){.active = 1, .mode = mode, .axis = 1, .code = '1', .extra_info = 0x33};
		remember();
		CHECK(!dispatch(key('1', ALT, DOWN), false));
		CHECK(same_result(&g_result, fate, 0, NO_ROUTE, 0) && unchanged());
		CHECK(!dispatch(key('1', 0, UP), false));
		CHECK(same_result(&g_result, fate, 0, NO_ROUTE, 0));
		memset(&g_before.held_keys[6], 0, sizeof(g_before.held_keys[6]));
		CHECK(unchanged());
		/* The next release is nobody's. */
		CHECK(!dispatch(key('1', ALT, UP), false));
		CHECK(same_result(&g_result, PASS, 0, NO_ROUTE, 0) && unchanged());
	}
}

enum { NAV_WINS = 2, PROFILE_WINS = 0 };
/* The first jump and the first profile on one chord: the one somebody owns answers. */
static void shared_chord(void)
{
	const struct { const char *what; bool nav_route, nav_owner, profile_owner; uint8_t route; uint8_t disposition; uint64_t token; } rows[] = {
		{"both owned", true, true, true, NAV_WINS, SUPPRESS, NAV_TOKEN},
		{"no profiles", true, true, false, NAV_WINS, SUPPRESS, NAV_TOKEN},
		{"no suggestion", true, false, true, PROFILE_WINS, SUPPRESS, PROFILE_TOKEN},
		{"nobody", true, false, false, NAV_WINS, PASS, 0},
		{"only a profile route", false, true, true, PROFILE_WINS, SUPPRESS, PROFILE_TOKEN},
		/* The suggestion never answers for the profiles, whatever its lines. */
		{"only a profile route nobody owns", false, true, false, PROFILE_WINS, PASS, 0}};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		begin();
		if (rows[index].nav_route) S->active_plan[2].modifiers = CONTROL;
		if (!rows[index].nav_owner) memset(&S->active_owner, 0, sizeof(S->active_owner));
		if (!rows[index].profile_owner) memset(&S->profile_owner, 0, sizeof(S->profile_owner));
		CHECK(!dispatch(digit('1', CONTROL), false));
		CHECK(g_result.route_index == rows[index].route && g_result.disposition == rows[index].disposition);
		CHECK(S->receipts[0].receipt.owner_token == rows[index].token);
		/* The hold is the one of the route that answered. */
		CHECK(rows[index].route == NAV_WINS ? holds(0, rows[index].disposition ? 2 : 1, 1, '1')
			: holds(0, rows[index].disposition ? 2 : 1, 2, 2));
	}
	/* The first route of the plan has the same right. */
	begin();
	S->active_plan[0].code = '1';
	S->active_plan[0].modifiers = CONTROL;
	CHECK(!dispatch(digit('1', CONTROL), false));
	CHECK(same_result(&g_result, PASS, 1, 0, 41) && S->receipts[0].receipt.owner_token == NAV_TOKEN);
}

/* Each reason to refuse: the key passes, and its repeats will. */
static void refused_keys(void)
{
	enum { STARTUP, DRAINING, SUSPENDED, SENT_LOW, NAV_SWAP, NAV_NONE, FEW_LINES, PROFILE_SWAP, PROFILE_NONE, FEW_PROFILES, FACTS };
	const struct { bool arrow, jump, profile; } refuses[FACTS] = {
		[STARTUP] = {true, true, true}, [DRAINING] = {true, true, true}, [SUSPENDED] = {true, true, true},
		[SENT_LOW] = {true, true, true}, [NAV_SWAP] = {true, true, false}, [NAV_NONE] = {true, true, false},
		[FEW_LINES] = {true, true, false}, [PROFILE_SWAP] = {false, false, true}, [PROFILE_NONE] = {false, false, true},
		[FEW_PROFILES] = {false, false, true}};
	for (int fact = 0; fact < FACTS; ++fact)
		for (int route = 0; route < 3; ++route) {
			ErgoptiNav_TestEvent event = route == 0 ? digit(VK_UP, 0) : route == 1 ? digit('2', ALT) : digit('5', CONTROL);
			const bool refused = route == 0 ? refuses[fact].arrow : route == 1 ? refuses[fact].jump : refuses[fact].profile;
			ROW("fact %d, route %d", fact, route);
			begin();
			if (fact == STARTUP) S->startup_cancelled = 1;
			if (fact == DRAINING) S->draining = 1;
			if (fact == SUSPENDED) S->suspended = 1;
			if (fact == SENT_LOW) {
				event.injected = 1;
				event.extra_info = AHK_MARKER - INPUT_LEVEL;
			}
			if (fact == NAV_SWAP) S->transition = 1;
			if (fact == NAV_NONE) memset(&S->active_owner, 0, sizeof(S->active_owner));
			if (fact == FEW_LINES) S->active_owner.slot_count = S->active_owner.active_index = 1;
			if (fact == PROFILE_SWAP) S->profile_transition = 1;
			if (fact == PROFILE_NONE) memset(&S->profile_owner, 0, sizeof(S->profile_owner));
			if (fact == FEW_PROFILES) S->profile_owner.profile_count = 4;
			remember();
			CHECK(!dispatch(event, false));
			CHECK(g_result.route_index == (route == 0 ? 0 : route == 1 ? 3 : 4));
			CHECK(g_result.receipt_created == !refused);
			if (!refused) continue;
			CHECK(g_result.disposition == PASS && g_result.receipt_sequence == 0);
			/* An arrow passes anyway: nothing is kept of it. */
			if (route != 0) {
				CHECK(S->held_keys[0].active == 1 && S->held_keys[0].mode == 1);
				CHECK(S->held_keys[0].code == (route == 1 ? '2' : 6) && S->held_keys[0].axis == route);
				memset(&S->held_keys[0], 0, sizeof(S->held_keys[0]));
			}
			CHECK(unchanged());
		}
}

/* Too many keys or receipts: the key passes; a press without a place spoils the later ones. */
static void full_tables(void)
{
	begin();
	for (int slot = 0; slot < 32; ++slot) S->held_keys[slot] = (NavHeldKey){.active = 1, .mode = 2, .axis = 1, .code = 0x99};
	remember();
	CHECK(!dispatch(digit('2', ALT), false));
	CHECK(same_result(&g_result, PASS, 0, 3, 0));
	g_before.held_key_overflowed = 1;
	CHECK(unchanged());
	/* An arrow needs no place, even now. */
	CHECK(!dispatch(digit(VK_UP, 0), false));
	CHECK(same_result(&g_result, PASS, 1, 0, 41));

	begin();
	S->held_key_overflowed = 1;
	remember();
	CHECK(!dispatch(digit('2', ALT), false));
	CHECK(same_result(&g_result, PASS, 0, 3, 0) && unchanged());

	begin();
	for (int slot = 0; slot < 64; ++slot) S->receipts[slot].state = 1;
	remember();
	CHECK(!dispatch(digit(VK_UP, 0), false));
	CHECK(same_result(&g_result, PASS, 0, 0, 0) && unchanged());
	CHECK(!dispatch(digit('2', ALT), false));
	CHECK(same_result(&g_result, PASS, 0, 3, 0));
	CHECK(holds(0, 1, 1, '2'));
	memset(&S->held_keys[0], 0, sizeof(S->held_keys[0]));
	CHECK(unchanged());
}

/* The digit of a route pressed without its chord passes for as long as it is held. */
static void unmatched_presses(void)
{
	begin();
	remember();
	CHECK(!dispatch(digit('Q', 0), false));
	CHECK(same_result(&g_result, PASS, 0, NO_ROUTE, 0) && unchanged());
	CHECK(!dispatch(digit(VK_UP, SHIFT), false));
	CHECK(same_result(&g_result, PASS, 0, NO_ROUTE, 0) && unchanged());
	CHECK(!dispatch(digit('2', SHIFT), false));
	CHECK(same_result(&g_result, PASS, 0, NO_ROUTE, 0) && holds(0, 1, 1, '2'));
	/* The chord completed under a held digit takes nothing. */
	CHECK(!dispatch(digit('2', ALT), false));
	CHECK(same_result(&g_result, PASS, 0, NO_ROUTE, 0));
	CHECK(!dispatch(WITH(digit('2', ALT), s.kind = UP), false));
	CHECK(unchanged());

	for (int slot = 0; slot < 32; ++slot) S->held_keys[slot] = (NavHeldKey){.active = 1, .mode = 1, .axis = 1, .code = 0x99};
	remember();
	CHECK(!dispatch(digit('2', SHIFT), false));
	g_before.held_key_overflowed = 1;
	CHECK(same_result(&g_result, PASS, 0, NO_ROUTE, 0) && unchanged());
}

/* Alt alone would open a menu: the pulse that hides it comes before the digit is taken. */
static void masked_first(void)
{
	const struct { const char *what; uint16_t vk; uint8_t chord; bool naked, ready, asked; } rows[] = {
		{"Alt alone", '2', ALT, true, false, true},
		{"Windows alone", '2', WIN, true, false, true},
		{"both", '2', ALT | WIN, true, false, true},
		{"the pulse was sent", '2', ALT, true, true, false},
		{"already hidden", '2', ALT, false, false, false},
		{"Ctrl opens no menu", '2', CONTROL, true, false, false},
		{"Shift opens no menu", '2', SHIFT, true, false, false},
		{"an arrow passes and hides it", VK_UP, ALT, true, false, false}};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		begin();
		S->menu_undisguised = rows[index].naked;
		S->active_plan[rows[index].vk == VK_UP ? 0 : 3].modifiers = rows[index].chord;
		remember();
		CHECK(dispatch(digit(rows[index].vk, rows[index].chord), rows[index].ready) == rows[index].asked);
		if (rows[index].asked) CHECK(same_result(&g_result, PASS, 0, 3, 0) && unchanged());
		else CHECK(g_result.receipt_created == 1);
	}
}

/* After the pulse, the menu keys it hid stay out of sight until they are let go. */
static void guarded_menu(void)
{
	enum { Q = 0x51 };
	const struct { const char *what; uint8_t passed, kept, seen, routed; uint16_t vk; uint8_t kind, fate, passed_after, kept_after; } rows[] = {
		{"no guard, a lone left Ctrl release", 0, 0, 0, 0, VK_LCONTROL, UP, PASS, 0, 0},
		{"a lone left Ctrl release", LALT, 0, 0, 0, VK_LCONTROL, UP, SUPPRESS, LALT, 0},
		{"a lone right Ctrl release", LALT, 0, 0, 0, VK_RCONTROL, UP, SUPPRESS, LALT, 0},
		{"a lone left Shift release", 0, LWIN, 0, 0, VK_LSHIFT, UP, SUPPRESS, 0, LWIN},
		{"a lone right Shift release", 0, LWIN, 0, 0, VK_RSHIFT, UP, SUPPRESS, 0, LWIN},
		{"a Ctrl release Windows waits for", LALT, 0, LCTRL, 0, VK_LCONTROL, UP, PASS, LALT, 0},
		{"another Ctrl is the one down", LALT, 0, RCTRL, 0, VK_LCONTROL, UP, SUPPRESS, LALT, 0},
		{"a Ctrl press", LALT, 0, 0, 0, VK_LCONTROL, DOWN, PASS, LALT, 0},
		{"a letter released", LALT, 0, 0, 0, Q, UP, PASS, LALT, 0},
		{"a letter pressed", LALT, LWIN, 0, 0, Q, DOWN, PASS, LALT, LWIN},
		{"no guard, Alt pressed", 0, 0, 0, 0, VK_LMENU, DOWN, PASS, 0, 0},
		{"left Alt repeats", LALT, 0, LALT, LALT, VK_LMENU, DOWN, SUPPRESS, LALT, 0},
		{"right Alt repeats", RALT, 0, RALT, RALT, VK_RMENU, DOWN, SUPPRESS, RALT, 0},
		{"left Windows repeats", LWIN, 0, LWIN, LWIN, VK_LWIN, DOWN, SUPPRESS, LWIN, 0},
		{"right Windows repeats", RWIN, 0, RWIN, RWIN, VK_RWIN, DOWN, SUPPRESS, RWIN, 0},
		{"a second menu key", LALT, 0, LALT, LALT | LWIN, VK_LWIN, DOWN, SUPPRESS, LALT, LWIN},
		{"a third one", 0, LWIN, 0, LWIN | RALT, VK_RMENU, DOWN, SUPPRESS, 0, LWIN | RALT},
		{"the hidden one released", LALT, LWIN, LALT, LALT, VK_LWIN, UP, SUPPRESS, LALT, 0},
		{"the only hidden one released", 0, LWIN, 0, 0, VK_LWIN, UP, SUPPRESS, 0, 0},
		{"the hidden one still held by another", LALT, LWIN | RWIN, LALT, LALT | LWIN, VK_LWIN, UP, SUPPRESS, LALT, LWIN | RWIN},
		{"one of two hidden ones released", LALT, LWIN | RWIN, LALT, LALT | RWIN, VK_LWIN, UP, SUPPRESS, LALT, RWIN},
		{"the visible one released", LALT | RALT, 0, LALT | RALT, RALT, VK_LMENU, UP, PASS, RALT, 0},
		{"the visible one still held by another", LALT, 0, LALT, LALT, VK_LMENU, UP, PASS, LALT, 0},
		{"one the guard does not know", LALT, 0, LALT, LALT, VK_RWIN, UP, PASS, LALT, 0}};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		begin();
		S->menu_guard_passed_lr = rows[index].passed;
		S->menu_guard_suppressed_lr = rows[index].kept;
		S->downstream_modifiers_lr = rows[index].seen;
		S->physical_modifiers_lr = rows[index].routed;
		remember();
		CHECK(!dispatch(key(rows[index].vk, 0, rows[index].kind), false));
		CHECK(same_result(&g_result, rows[index].fate, 0, NO_ROUTE, 0));
		CHECK(S->menu_guard_passed_lr == rows[index].passed_after);
		CHECK(S->menu_guard_suppressed_lr == rows[index].kept_after);
		S->menu_guard_passed_lr = rows[index].passed;
		S->menu_guard_suppressed_lr = rows[index].kept;
		CHECK(unchanged());
	}
	/* A menu key taken as the key of a route is still let go in silence. */
	begin();
	S->menu_guard_passed_lr = LALT;
	S->held_keys[0] = (NavHeldKey){.active = 1, .mode = 2, .axis = 1, .code = VK_RWIN};
	CHECK(!dispatch(key(VK_RWIN, 0, UP), false));
	CHECK(same_result(&g_result, SUPPRESS, 0, NO_ROUTE, 0));
	CHECK(!S->held_keys[0].active && S->menu_guard_passed_lr == LALT);
}

static const CCase tests[] = {
		{"library attach", library_attach},
		{"lock made once", lock_made_once},
		{"identities", identities},
		{"nullable handle", nullable_handle},
		{"reset forgets", reset_forgets},
		{"reset refused", reset_refused},
		{"owner facts", owner_facts},
		{"profile owner facts", profile_owner_facts},
		{"profile plan facts", profile_plan_facts},
		{"navigation plan facts", nav_plan_facts},
		{"event facts", event_facts},
		{"send levels", send_levels},
		{"eligible inputs", eligible_inputs},
		{"route lookup", route_lookup},
		{"consumed identity", consumed_identity},
		{"pending profiles", pending_profiles},
		{"free receipts", free_receipts},
		{"held keys", held_keys},
		{"held table", held_table},
		{"computed targets", computed_targets},
		{"admitted keys", admitted_keys},
		{"sent digit", sent_digit},
		{"first tokens", first_tokens},
		{"retained holds", retained_holds},
		{"shared chord", shared_chord},
		{"refused keys", refused_keys},
		{"full tables", full_tables},
		{"unmatched presses", unmatched_presses},
		{"masked first", masked_first},
		{"guarded menu", guarded_menu},
	};

RUN_CASES(tests)
