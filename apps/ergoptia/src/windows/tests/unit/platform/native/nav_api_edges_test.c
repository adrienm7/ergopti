// apps/ergoptia/src/windows/tests/unit/platform/native/nav_api_edges_test.c

/*
 * MODULE: Edges of the Navigation Owner's Calls
 * DESCRIPTION:
 * AutoHotkey talks to the keyboard owner through these calls: the plan of the
 * keys, the predictions on screen, the receipts of a choice, and the keys kept
 * while a text is typed, then given back. The cases stand at every limit: which
 * call is refused, with which answer, and that a refusal changes nothing, since
 * a key half given back would be lost or typed twice.
 *
 * FEATURES & RATIONALE:
 * 1. Each call is judged on the whole state of the owner: a refusal leaves every
 *    byte of it, a success changes what is named here and nothing else.
 * 2. No call may return with the lock held, or the next key freezes the session.
 * 3. Windows only receives the keys given back: its double keeps each of them,
 *    accepts as many as it is told, and lets something happen meanwhile.
 */
#include <windows.h>
#include <stdbool.h>
#include "c_cases.h"

static BOOL made_lock(CRITICAL_SECTION *lock, DWORD spins, DWORD flags);
static void entered(CRITICAL_SECTION *lock);
static void left(CRITICAL_SECTION *lock);
static BOOL event_set(HANDLE event);
static UINT typed(UINT count, INPUT *inputs, int size);
#undef SetEvent
#undef SendInput
#define InitializeCriticalSectionEx made_lock
#define EnterCriticalSection entered
#define LeaveCriticalSection left
#define SetEvent event_set
#define SendInput typed
#define ErgoptiEditor_IsBusy editor_is_busy
#include "nav_event_owner.c"

#define COUNT(table) (sizeof(table) / sizeof(table[0]))
enum { OWNER = 700, LAYOUT = 81, TOKEN = 44, NOBODY = 999 };
#define OK ERGOPTI_NAV_STATUS_OK
#define INVALID ERGOPTI_NAV_STATUS_INVALID_ARGUMENT
#define NOT_NOW ERGOPTI_NAV_STATUS_INVALID_STATE
#define BUSY ERGOPTI_NAV_STATUS_BUSY
#define NOT_FOUND ERGOPTI_NAV_STATUS_NOT_FOUND
#define NOT_YOURS ERGOPTI_NAV_STATUS_OWNER_MISMATCH
#define SYSTEM ERGOPTI_NAV_STATUS_OS_ERROR

/* ======================================= */
/* ======= 1/ Windows and the State ======= */
/* ======================================= */

static bool g_no_lock, g_lock_made;
static int g_depth;
static BOOL made_lock(CRITICAL_SECTION *lock, DWORD spins, DWORD flags)
{
	CHECK(lock == &g_nav_state.lock && flags == 0 && !g_lock_made);
	if (g_no_lock) {
		SetLastError(14);
		return FALSE;
	}
	return g_lock_made = true;
}
static void entered(CRITICAL_SECTION *lock)
{
	CHECK(lock == &g_nav_state.lock && g_lock_made);
	++g_depth;
}
static void left(CRITICAL_SECTION *lock)
{
	CHECK(lock == &g_nav_state.lock);
	CHECK(--g_depth >= 0);
}
static int g_editor_busy;
int editor_is_busy(void)
{
	return g_editor_busy;
}

#define STOP_EVENT ((HANDLE)(uintptr_t)0x500)
static int g_events_set;
static bool g_event_refused;
static BOOL event_set(HANDLE event)
{
	CHECK(event == STOP_EVENT && g_depth == 1);
	++g_events_set;
	SetLastError(g_event_refused ? 21 : 77);
	return !g_event_refused;
}

/* The keys given back, how many the next calls accept, and what happens meanwhile. */
static struct { INPUT inputs[NAV_TERMINAL_REPLAY_BATCH]; UINT count; } g_typed[8];
static int g_typed_count;
static UINT g_accepted[8];
static DWORD g_typed_error;
static void (*g_while_typing)(void);
#define ALL 0xFFFFu
static UINT typed(UINT count, INPUT *inputs, int size)
{
	CHECK(g_depth == 0 && size == 40 && count >= 1 && count <= 128 && g_typed_count < 8);
	/* Windows leaves the error as it is when it types all, or when it says nothing. */
	CHECK(GetLastError() == 0);
	memcpy(g_typed[g_typed_count].inputs, inputs, count * sizeof(*inputs));
	g_typed[g_typed_count].count = count;
	const UINT accepted = g_accepted[g_typed_count++];
	if (g_while_typing != NULL) g_while_typing();
	SetLastError(g_typed_error);
	return accepted == ALL ? count : accepted;
}
static void windows_types(UINT first, UINT second)
{
	g_typed_count = 0;
	g_typed_error = 0;
	g_accepted[0] = first;
	g_accepted[1] = second;
	for (size_t index = 2; index < COUNT(g_accepted); ++index) g_accepted[index] = ALL;
	/* An older failure is not one of these keys. */
	SetLastError(55);
}

/* The routes live in storage with room around it: an answer may be laid across either end. */
enum { ROOM = 96 * 1024 };
static int g_allocated;
void *ErgoptiReplay_TestAllocate(size_t bytes)
{
	unsigned char *storage = calloc(1, bytes + 2 * ROOM);
	CHECK(storage != NULL);
	++g_allocated;
	return storage + ROOM;
}
void ErgoptiReplay_TestRelease(void *storage)
{
	if (storage == NULL) return;
	--g_allocated;
	free((unsigned char *)storage - ROOM);
}

/* What the stack held before a call is anything. */
__attribute__((noinline)) static void soil(void)
{
	volatile unsigned char used[65536];
	for (size_t index = 0; index < sizeof(used); ++index) used[index] = 0xAA;
}

/* The state before a call, but its lock. */
static NavState g_before;
#define STATE_START offsetof(NavState, thread_handle)
static void keep(void)
{
	memcpy(&g_before, &g_nav_state, sizeof(g_before));
	soil();
}
static void same(void)
{
	const unsigned char *before = (const unsigned char *)&g_before, *now = (const unsigned char *)&g_nav_state;
	CHECK(g_depth == 0);
	if (memcmp(before + STATE_START, now + STATE_START, sizeof(g_before) - STATE_START) == 0) return;
	size_t at = STATE_START;
	while (before[at] == now[at]) ++at;
	fprintf(stderr, "the state differs at byte %zu: %u, now %u\n", at, before[at], now[at]);
	CHECK(!"the same state");
}
/* A call that is refused: its answer, and nothing changed. */
#define REFUSED(answer, call) do { \
	keep(); \
	const int32_t told = (call); \
	if (told != (answer)) fprintf(stderr, "it answers %d\n", (int)told); \
	CHECK(told == (answer)); \
	same(); } while (0)
/* A call that is accepted, and everything it changes. */
#define ACCEPTED(call, ...) do { \
	keep(); \
	const int32_t told = (call); \
	if (told != OK) fprintf(stderr, "it answers %d\n", (int)told); \
	CHECK(told == OK); \
	NavState *state = &g_before; \
	(void)state; \
	__VA_ARGS__; \
	same(); } while (0)

/* An answer laid over the state, from its first byte or its last. */
static unsigned char *over_the_state(size_t bytes)
{
	return (unsigned char *)&g_nav_state - bytes + 1;
}
static unsigned char *over_its_end(void)
{
	return (unsigned char *)&g_nav_state + sizeof(g_nav_state) - 1;
}
/* An answer that ends in the first byte of the routes, or just before it. */
static unsigned char *over_the_routes(size_t bytes)
{
	CHECK(g_nav_state.terminal_routes.routes != NULL);
	return (unsigned char *)g_nav_state.terminal_routes.routes - bytes + 1;
}
static unsigned char *before_the_routes(size_t bytes)
{
	return over_the_routes(bytes) - 1;
}
/* Each place an answer may not be written: the call is refused and writes nothing. */
#define NEVER_OVER_THE_STATE(answer, type, bytes, call) do { \
	unsigned char *const places[] = {over_the_state(bytes), over_its_end(), over_the_routes(bytes)}; \
	for (size_t place = 0; place < 3; ++place) { \
		ROW("place %zu", place); \
		type *out = (type *)(void *)places[place]; \
		REFUSED(answer, call); \
	} } while (0)

/* ============================ */
/* ======= 2/ The Keyboard ======= */
/* ============================ */

/* A letter, a digit, a dead key and what may follow it, a second one, a Shift; none has a target. */
enum { LETTER = 0x1E, DIGIT = 0x02, DEAD = 0x29, CHAINED = 0x2B, COMPOSED = 0x12, SHIFT = 0x2A };
static const ErgoptiReplay_Route ROUTES[] = {
	{.recipe_id = 11, .route_id = 1, .code = LETTER, .axis = ERGOPTI_REPLAY_SCAN, .kind = ERGOPTI_REPLAY_CHARACTER},
	{.recipe_id = 12, .route_id = 2, .code = DIGIT, .axis = ERGOPTI_REPLAY_SCAN, .kind = ERGOPTI_REPLAY_DIGIT},
	{.recipe_id = 13, .route_id = 3, .code = DEAD, .axis = ERGOPTI_REPLAY_SCAN, .kind = ERGOPTI_REPLAY_DEAD_KEY,
		.next_dead_key_id = 7},
	{.recipe_id = 14, .route_id = 4, .code = CHAINED, .axis = ERGOPTI_REPLAY_SCAN, .kind = ERGOPTI_REPLAY_DEAD_KEY,
		.required_dead_key_id = 7, .next_dead_key_id = 8},
	{.recipe_id = 15, .route_id = 5, .code = COMPOSED, .axis = ERGOPTI_REPLAY_SCAN, .kind = ERGOPTI_REPLAY_DEAD_KEY,
		.required_dead_key_id = 7},
	{.recipe_id = 16, .route_id = 6, .code = COMPOSED, .axis = ERGOPTI_REPLAY_SCAN, .kind = ERGOPTI_REPLAY_DEAD_KEY,
		.required_dead_key_id = 8},
	{.recipe_id = 17, .route_id = 7, .code = SHIFT, .axis = ERGOPTI_REPLAY_SCAN, .kind = ERGOPTI_REPLAY_MODIFIER,
		.target_scan = SHIFT, .effective_modifiers_lr = 0x10}
};

/* The owner as the hook thread leaves it: running, with the routes of the layout. */
static void ready(void)
{
	CHECK(NavEnsureInitialized());
	g_nav_state.running = 1;
	g_nav_test_os_modifiers_enabled = 1;
	windows_types(ALL, ALL);
	CHECK(ErgoptiNav_RegisterTerminalRoutes(OWNER, 1, LAYOUT, ROUTES, COUNT(ROUTES)) == ERGOPTI_REPLAY_OK);
}
/* Whatever the case left under way is forgotten: only its storage must not outlive it. */
static void finish(void)
{
	g_nav_state.terminal_output.active = g_nav_state.terminal_release_active = 0;
	g_nav_state.terminal_prefix_queued = g_nav_state.terminal_queued = 0;
	g_nav_state.terminal_phase = ERGOPTI_NAV_TERMINAL_IDLE;
	memset(g_nav_state.terminal_transformed_down, 0, sizeof(g_nav_state.terminal_transformed_down));
	CHECK(ErgoptiNav_Stop() == OK && g_depth == 0);
	CHECK(g_allocated == 0);
}
/* One key as the keyboard sends it, through the hook's own path. */
static void key(uint16_t scan, bool up)
{
	const ErgoptiNav_TestEvent event = {.vk = (uint16_t)(scan == SHIFT ? VK_LSHIFT : 0x40 + (scan & 0x3F)), .sc = scan,
		.kind = up ? ERGOPTI_NAV_EVENT_UP : ERGOPTI_NAV_EVENT_DOWN};
	ErgoptiNav_DispatchResult result;
	CHECK(ErgoptiNav_TestHookDispatch(&event, &result) == OK);
}
static void press(uint16_t scan)
{
	key(scan, false);
	key(scan, true);
}
/* Keys are kept from now on, and a text may replace them. */
static void typing(void)
{
	ready();
	CHECK(ErgoptiNav_TestAdmitTerminalOutput(1) == OK);
	CHECK(ErgoptiNav_BeginTerminalCapture(TOKEN) == OK);
}

/* ============================== */
/* ======= 3/ Without a Lock ======= */
/* ============================== */

static ErgoptiNav_Binding g_plan[12], g_profiles[9];
static void make_plans(void)
{
	for (int index = 0; index < 12; ++index)
		g_plan[index] = index < 2
			? (ErgoptiNav_Binding){.axis = ERGOPTI_NAV_AXIS_VK, .action = ERGOPTI_NAV_ACTION_CYCLE, .code = (uint16_t)(0x26 + 2 * index),
				.pass_through = 1, .delta = (int8_t)(index == 0 ? -1 : 1)}
			: (ErgoptiNav_Binding){.axis = ERGOPTI_NAV_AXIS_VK, .action = ERGOPTI_NAV_ACTION_JUMP,
				.code = (uint16_t)(0x30 + (index - 1) % 10), .target = (uint8_t)(index - 1)};
	for (int index = 0; index < 9; ++index)
		g_profiles[index] = (ErgoptiNav_Binding){.axis = ERGOPTI_NAV_AXIS_VK, .action = ERGOPTI_NAV_ACTION_PROFILE_SELECT,
			.modifiers = ERGOPTI_NAV_MOD_CONTROL, .code = (uint16_t)(0x31 + index), .target = (uint8_t)(index + 1)};
}

/* Windows refuses the lock: every call says so and touches nothing. */
static void no_call_without_its_lock(void)
{
	make_plans();
	g_no_lock = true;
	uint64_t number = 5, recipes[2];
	uint32_t count = 5;
	uint16_t mask = 5, text = 'a';
	uint8_t flag = 5;
	const ErgoptiNav_Owner owner = {.token = 1, .epoch = 1, .slot_count = 1, .active_index = 1};
	const ErgoptiNav_ProfileOwner profile = {.token = 1, .epoch = 1, .profile_count = 1};
	const ErgoptiOutput_Key output = {TOKEN, 1, 1};
	const ErgoptiNav_TestEvent event = {.kind = ERGOPTI_NAV_EVENT_DOWN};
	ErgoptiNav_Owner out_owner;
	ErgoptiNav_Receipt receipt;
	ErgoptiNav_HookOrderStats stats = {.struct_size = 48};
	ErgoptiNav_KeyPress key_press = {.struct_size = 24};
	ErgoptiNav_DispatchResult result;
	ErgoptiNav_TerminalCaptureSnapshot capture;
	ErgoptiNav_TerminalCaptureOwnedSnapshot owned;
	ErgoptiNav_TerminalRouteSnapshot route;
	ErgoptiNav_TerminalOutputPreview preview;
	ErgoptiOutput_Key key_out;
	ErgoptiOutput_Unit units[2];
	ErgoptiOutput_Win32Input inputs[2];
	ErgoptiTrace_Receipt trace;
#define CALLS(X) \
	X(ErgoptiNav_Start(1, 1)) X(ErgoptiNav_Stop()) \
	X(ErgoptiNav_StartHookTrace(1, 1, 1)) X(ErgoptiNav_ReadHookTrace(1, 1, 1, 0, NULL, 0, &trace)) \
	X(ErgoptiNav_StopHookTrace(1, 1, 1)) \
	X(ErgoptiNav_PreparePlan(g_plan, 12, &number)) X(ErgoptiNav_CommitPlan(1)) X(ErgoptiNav_SetSuspended(1)) \
	X(ErgoptiNav_ListTerminalHeldRecipes(OWNER, recipes, 2, &count)) \
	X(ErgoptiNav_PeekTerminalRoute(TOKEN, 0, &route)) X(ErgoptiNav_PeekTerminalRouteOwned(TOKEN, 1, 0, &route)) \
	X(ErgoptiNav_PreviewTerminalOutput(OWNER, TOKEN, 1, 0, &text, 1, &preview, units, 2)) \
	X(ErgoptiNav_PlanTerminalOutput(OWNER, TOKEN, 1, &text, 1, &key_out)) \
	X(ErgoptiNav_BeginTerminalOutputAttempt(OWNER, &output, units, 2, &count, &number)) \
	X(ErgoptiNav_SerializeTerminalOutputAttempt(OWNER, &output, 1, inputs, 2, &count)) \
	X(ErgoptiNav_AcknowledgeTerminalOutput(OWNER, &output, 1, 0)) \
	X(ErgoptiNav_ConsumeTerminalOutput(OWNER, &output)) X(ErgoptiNav_CancelTerminalOutput(OWNER, &output)) \
	X(ErgoptiNav_BeginTerminalCapture(TOKEN)) X(ErgoptiNav_BeginTerminalCaptureOwned(TOKEN, &number)) \
	X(ErgoptiNav_ReleaseTerminalCaptureOwned(TOKEN, 1, 0, 1)) \
	X(ErgoptiNav_CommitTerminalCapture(TOKEN)) X(ErgoptiNav_AbortTerminalCapture(TOKEN)) \
	X(ErgoptiNav_GetTerminalCapture(TOKEN, &capture)) X(ErgoptiNav_GetTerminalCaptureOwned(TOKEN, 1, &owned)) \
	X(ErgoptiNav_BeginOwnerSwap(0, &owner, &number)) X(ErgoptiNav_CommitOwnerSwap(1)) X(ErgoptiNav_AbortOwnerSwap(1)) \
	X(ErgoptiNav_ClaimOwner(1, 1)) X(ErgoptiNav_GetOwner(&out_owner)) \
	X(ErgoptiNav_BeginProfileSwap(0, g_profiles, 9, &profile, &number, &mask)) \
	X(ErgoptiNav_CommitProfileSwap(1)) X(ErgoptiNav_AbortProfileSwap(1)) X(ErgoptiNav_ProfilePendingMask(1, &mask)) \
	X(ErgoptiNav_CanStop(&flag)) X(ErgoptiNav_PollReceipt(&receipt)) X(ErgoptiNav_CompleteReceipt(1, 1, 1)) \
	X(ErgoptiNav_PendingForToken(1, &count)) X(ErgoptiNav_GetHookOrderStats(&stats)) \
	X(ErgoptiNav_QueryKeyPress(1, &key_press)) X(ErgoptiNav_GetKeyLedgerHealth(&count, &number)) \
	X(ErgoptiNav_TestDispatch(&event, &result))
#define WITHOUT_LOCK(call) ROW("%s", #call); REFUSED(SYSTEM, call);
	CALLS(WITHOUT_LOCK)
	CHECK(ErgoptiNav_RegisterTerminalRoutes(OWNER, 1, LAYOUT, ROUTES, 1) == ERGOPTI_REPLAY_NOT_INITIALIZED);
	CHECK(ErgoptiNav_GetLastOsError() == 14 && g_depth == 0);
	CHECK(number == 5 && count == 5 && mask == 5 && flag == 5 && g_allocated == 0);
	/* What can be judged without the state is judged first. */
	uint32_t *over_count = (uint32_t *)(void *)over_its_end();
	uint64_t *over_number = (uint64_t *)(void *)over_its_end();
	CHECK(ErgoptiNav_PlanTerminalOutput(OWNER, TOKEN, 1, &text, 1, (void *)over_its_end()) == INVALID);
	CHECK(ErgoptiNav_PlanTerminalOutput(OWNER, TOKEN, 1, &text, 1025, &key_out) == INVALID);
	CHECK(ErgoptiNav_PlanTerminalOutput(OWNER, TOKEN, 1, NULL, 1, &key_out) == INVALID);
	CHECK(ErgoptiNav_BeginTerminalOutputAttempt(OWNER, &output, NULL, 2, &count, &number) == INVALID);
	CHECK(ErgoptiNav_BeginTerminalOutputAttempt(OWNER, &output, units, 2, NULL, &number) == INVALID);
	CHECK(ErgoptiNav_BeginTerminalOutputAttempt(OWNER, &output, units, 2, &count, NULL) == INVALID);
	CHECK(ErgoptiNav_BeginTerminalOutputAttempt(OWNER, &output, units, 2049, &count, &number) == INVALID);
	CHECK(ErgoptiNav_SerializeTerminalOutputAttempt(OWNER, &output, 1, NULL, 2, &count) == INVALID);
	CHECK(ErgoptiNav_SerializeTerminalOutputAttempt(OWNER, &output, 1, inputs, 2, NULL) == INVALID);
	CHECK(ErgoptiNav_SerializeTerminalOutputAttempt(OWNER, &output, 1, inputs, 2049, &count) == INVALID);
	/* Four units or packets whose last byte alone is laid over the state. */
	CHECK(ErgoptiNav_BeginTerminalOutputAttempt(OWNER, &output, (void *)over_the_state(40), 4, &count, &number) == INVALID);
	CHECK(ErgoptiNav_BeginTerminalOutputAttempt(OWNER, &output, units, 2, over_count, &number) == INVALID);
	CHECK(ErgoptiNav_BeginTerminalOutputAttempt(OWNER, &output, units, 2, &count, over_number) == INVALID);
	CHECK(ErgoptiNav_SerializeTerminalOutputAttempt(OWNER, &output, 1, (void *)over_the_state(160), 4, &count) == INVALID);
	CHECK(ErgoptiNav_SerializeTerminalOutputAttempt(OWNER, &output, 1, inputs, 2, over_count) == INVALID);
	ErgoptiTrace_Entry entry;
	const struct { uint64_t owner, token, generation; ErgoptiTrace_Entry *entries; uint32_t room; ErgoptiTrace_Receipt *receipt; } pages[] = {
		{0, 1, 1, &entry, 1, &trace}, {1, 0, 1, &entry, 1, &trace}, {1, 1, 0, &entry, 1, &trace},
		{1, 1, 1, &entry, 1, NULL}, {1, 1, 1, &entry, 257, &trace}, {1, 1, 1, NULL, 1, &trace}
	};
	for (size_t index = 0; index < COUNT(pages); ++index) {
		ROW("page %zu", index);
		CHECK(ErgoptiNav_ReadHookTrace(pages[index].owner, pages[index].token, pages[index].generation, 0,
			pages[index].entries, pages[index].room, pages[index].receipt) == INVALID);
	}
	CHECK(ErgoptiNav_ReadHookTrace(1, 1, 1, 0, &entry, 256, &trace) == SYSTEM);
	CHECK(ErgoptiNav_StopHookTrace(0, 1, 1) == INVALID && ErgoptiNav_StopHookTrace(1, 0, 1) == INVALID);
	CHECK(ErgoptiNav_StopHookTrace(1, 1, 0) == INVALID);
	/* The lock may be had later. */
	g_no_lock = false;
	CHECK(ErgoptiNav_CanStop(&flag) == OK && flag == 1 && ErgoptiNav_GetLastOsError() == 0);
}

/* ============================ */
/* ======= 4/ The Plan ======= */
/* ============================ */

static void a_plan_prepared_then_used(void)
{
	make_plans();
	ready();
	uint64_t generation = 5;
	ErgoptiNav_Binding wrong[12];
	memcpy(wrong, g_plan, sizeof(wrong));
	wrong[11].axis = 0;
	REFUSED(INVALID, ErgoptiNav_PreparePlan(NULL, 12, &generation));
	REFUSED(INVALID, ErgoptiNav_PreparePlan(g_plan, 12, NULL));
	REFUSED(INVALID, ErgoptiNav_PreparePlan(g_plan, 11, &generation));
	REFUSED(INVALID, ErgoptiNav_PreparePlan(g_plan, 13, &generation));
	REFUSED(INVALID, ErgoptiNav_PreparePlan(wrong, 12, &generation));
	CHECK(generation == 5);
	NEVER_OVER_THE_STATE(INVALID, uint64_t, 8, ErgoptiNav_PreparePlan(g_plan, 12, out));
	REFUSED(NOT_FOUND, ErgoptiNav_CommitPlan(1));
	ACCEPTED(ErgoptiNav_PreparePlan(g_plan, 12, &generation),
		memcpy(state->prepared_plan, g_plan, sizeof(g_plan));
		state->prepared_plan_valid = 1;
		state->prepared_plan_generation = state->next_plan_generation = 1);
	CHECK(generation == 1);
	/* A newer one takes its place. */
	g_plan[0].code = 0x99;
	ACCEPTED(ErgoptiNav_PreparePlan(g_plan, 12, &generation),
		memcpy(state->prepared_plan, g_plan, sizeof(g_plan));
		state->prepared_plan_generation = state->next_plan_generation = 2);
	CHECK(generation == 2);
	REFUSED(INVALID, ErgoptiNav_CommitPlan(0));
	REFUSED(NOT_FOUND, ErgoptiNav_CommitPlan(1));
	REFUSED(NOT_FOUND, ErgoptiNav_CommitPlan(3));
	g_nav_state.transition = 1;
	REFUSED(BUSY, ErgoptiNav_CommitPlan(2));
	g_nav_state.transition = 0;
	ACCEPTED(ErgoptiNav_CommitPlan(2),
		memcpy(state->active_plan, g_plan, sizeof(g_plan));
		memset(state->prepared_plan, 0, sizeof(g_plan));
		state->active_plan_generation = 2;
		state->active_plan_valid = 1;
		state->prepared_plan_generation = 0;
		state->prepared_plan_valid = 0);
	/* It is used once. */
	g_nav_state.prepared_plan_generation = 2;
	REFUSED(NOT_FOUND, ErgoptiNav_CommitPlan(2));
	g_nav_state.prepared_plan_generation = 0;
	finish();
}

/* ================================= */
/* ======= 5/ The Predictions ======= */
/* ================================= */

static ErgoptiNav_Owner shown(uint64_t token, uint8_t index, uint8_t match)
{
	return (ErgoptiNav_Owner){.token = token, .epoch = 9, .slot_count = 10, .active_index = index, .require_index_match = match};
}
static void other_predictions(void)
{
	ready();
	const ErgoptiNav_Owner first = shown(21, 3, 0), wrong = shown(22, 0, 0), none = {0};
	uint64_t ticket = 5;
	REFUSED(INVALID, ErgoptiNav_BeginOwnerSwap(0, &first, NULL));
	REFUSED(INVALID, ErgoptiNav_BeginOwnerSwap(0, NULL, &ticket));
	REFUSED(INVALID, ErgoptiNav_BeginOwnerSwap(0, &wrong, &ticket));
	REFUSED(NOT_YOURS, ErgoptiNav_BeginOwnerSwap(NOBODY, &first, &ticket));
	/* Nothing is on screen: there is no choice to keep. */
	const ErgoptiNav_Owner repainted = shown(21, 3, 1), moved = shown(21, 4, 1);
	REFUSED(NOT_YOURS, ErgoptiNav_BeginOwnerSwap(0, &repainted, &ticket));
	g_nav_state.active_owner.active_index = 3;
	REFUSED(NOT_YOURS, ErgoptiNav_BeginOwnerSwap(0, &repainted, &ticket));
	g_nav_state.active_owner.active_index = 0;
	CHECK(ticket == 5);
	NEVER_OVER_THE_STATE(INVALID, uint64_t, 8, ErgoptiNav_BeginOwnerSwap(0, &first, out));
	REFUSED(INVALID, ErgoptiNav_CommitOwnerSwap(0));
	REFUSED(INVALID, ErgoptiNav_AbortOwnerSwap(0));
	/* The ticket of no swap. */
	g_nav_state.active_swap_ticket = 1;
	REFUSED(NOT_FOUND, ErgoptiNav_CommitOwnerSwap(1));
	REFUSED(NOT_FOUND, ErgoptiNav_AbortOwnerSwap(1));
	g_nav_state.active_swap_ticket = 0;

	ACCEPTED(ErgoptiNav_BeginOwnerSwap(0, &first, &ticket),
		state->staged_owner = first;
		state->active_swap_ticket = state->next_swap_ticket = 1;
		state->transition = 1);
	CHECK(ticket == 1);
	REFUSED(BUSY, ErgoptiNav_BeginOwnerSwap(0, &first, &ticket));
	REFUSED(NOT_FOUND, ErgoptiNav_CommitOwnerSwap(2));
	REFUSED(NOT_FOUND, ErgoptiNav_AbortOwnerSwap(2));
	/* The one still on screen is told, with the change under way. */
	ErgoptiNav_Owner owner = shown(1, 1, 1);
	REFUSED(BUSY, ErgoptiNav_GetOwner(&owner));
	CHECK(memcmp(&owner, &none, sizeof(none)) == 0);
	ACCEPTED(ErgoptiNav_CommitOwnerSwap(1),
		state->active_owner = first;
		memset(&state->staged_owner, 0, sizeof(first));
		state->active_swap_ticket = 0;
		state->transition = 0);
	REFUSED(OK, ErgoptiNav_GetOwner(&owner));
	CHECK(memcmp(&owner, &first, sizeof(first)) == 0);
	REFUSED(INVALID, ErgoptiNav_GetOwner(NULL));
	NEVER_OVER_THE_STATE(INVALID, ErgoptiNav_Owner, sizeof(owner), ErgoptiNav_GetOwner(out));

	/* The same predictions painted again keep the choice, or are refused. */
	REFUSED(NOT_YOURS, ErgoptiNav_BeginOwnerSwap(21, &moved, &ticket));
	const ErgoptiNav_Owner published = shown(21, 3, 0), another = shown(23, 4, 0);
	ACCEPTED(ErgoptiNav_BeginOwnerSwap(21, &repainted, &ticket),
		state->staged_owner = published;
		state->active_swap_ticket = state->next_swap_ticket = 2;
		state->transition = 1);
	CHECK(ticket == 2);
	ACCEPTED(ErgoptiNav_AbortOwnerSwap(2),
		memset(&state->staged_owner, 0, sizeof(first));
		state->active_swap_ticket = 0;
		state->transition = 0);
	ACCEPTED(ErgoptiNav_BeginOwnerSwap(21, &another, &ticket),
		state->staged_owner = another;
		state->active_swap_ticket = state->next_swap_ticket = 3;
		state->transition = 1);
	CHECK(ErgoptiNav_AbortOwnerSwap(3) == OK);
	finish();
}

/* Tab takes one prediction: the exact one on screen, once. */
static void a_prediction_taken(void)
{
	ready();
	g_nav_state.active_owner = shown(21, 10, 0);
	REFUSED(INVALID, ErgoptiNav_ClaimOwner(0, 10));
	REFUSED(INVALID, ErgoptiNav_ClaimOwner(21, 0));
	REFUSED(INVALID, ErgoptiNav_ClaimOwner(21, 11));
	REFUSED(NOT_YOURS, ErgoptiNav_ClaimOwner(22, 10));
	REFUSED(NOT_YOURS, ErgoptiNav_ClaimOwner(21, 9));
	REFUSED(NOT_YOURS, ErgoptiNav_ClaimOwner(21, 1));
	g_nav_state.transition = 1;
	REFUSED(BUSY, ErgoptiNav_ClaimOwner(21, 10));
	g_nav_state.transition = 0;
	ACCEPTED(ErgoptiNav_ClaimOwner(21, 10), memset(&state->active_owner, 0, sizeof(state->active_owner)));
	REFUSED(NOT_YOURS, ErgoptiNav_ClaimOwner(21, 10));
	finish();
}

/* ============================== */
/* ======= 6/ The Profiles ======= */
/* ============================== */

/* One receipt in a place of the queue: a choice AutoHotkey has not painted yet. */
static void owed(uint32_t place, uint8_t state, uint64_t sequence, uint64_t token, uint8_t action, uint8_t target)
{
	g_nav_state.receipts[place] = (NavReceiptSlot){.state = state,
		.receipt = {.sequence = sequence, .owner_token = token, .action = action, .target_index = target}};
}
static void another_order_of_profiles(void)
{
	make_plans();
	ready();
	const ErgoptiNav_ProfileOwner first = {.token = 31, .epoch = 1, .profile_count = 4}, wrong = {.token = 31};
	const ErgoptiNav_ProfileOwner second = {.token = 32, .epoch = 2, .profile_count = 9};
	ErgoptiNav_Binding broken[9];
	memcpy(broken, g_profiles, sizeof(broken));
	broken[8].target = 1;
	uint64_t ticket = 5;
	uint16_t mask = 5;
	REFUSED(INVALID, ErgoptiNav_BeginProfileSwap(0, NULL, 9, &first, &ticket, &mask));
	REFUSED(INVALID, ErgoptiNav_BeginProfileSwap(0, g_profiles, 9, NULL, &ticket, &mask));
	REFUSED(INVALID, ErgoptiNav_BeginProfileSwap(0, g_profiles, 9, &first, NULL, &mask));
	REFUSED(INVALID, ErgoptiNav_BeginProfileSwap(0, g_profiles, 9, &first, &ticket, NULL));
	REFUSED(INVALID, ErgoptiNav_BeginProfileSwap(0, g_profiles, 8, &first, &ticket, &mask));
	REFUSED(INVALID, ErgoptiNav_BeginProfileSwap(0, g_profiles, 10, &first, &ticket, &mask));
	REFUSED(INVALID, ErgoptiNav_BeginProfileSwap(0, broken, 9, &first, &ticket, &mask));
	REFUSED(INVALID, ErgoptiNav_BeginProfileSwap(0, g_profiles, 9, &wrong, &ticket, &mask));
	NEVER_OVER_THE_STATE(INVALID, uint64_t, 8, ErgoptiNav_BeginProfileSwap(0, g_profiles, 9, &first, out, &mask));
	NEVER_OVER_THE_STATE(INVALID, uint16_t, 2, ErgoptiNav_BeginProfileSwap(0, g_profiles, 9, &first, &ticket, out));
	/* Nothing hears the digits: each reason alone. */
	uint8_t *const reasons[] = {&g_nav_state.startup_cancelled, &g_nav_state.suspended, &g_nav_state.draining};
	for (size_t index = 0; index < COUNT(reasons); ++index) {
		ROW("%zu", index);
		*reasons[index] = 1;
		REFUSED(NOT_NOW, ErgoptiNav_BeginProfileSwap(0, g_profiles, 9, &first, &ticket, &mask));
		*reasons[index] = 0;
	}
	g_nav_state.running = 0;
	REFUSED(NOT_NOW, ErgoptiNav_BeginProfileSwap(0, g_profiles, 9, &first, &ticket, &mask));
	g_nav_state.running = 1;
	REFUSED(NOT_YOURS, ErgoptiNav_BeginProfileSwap(31, g_profiles, 9, &first, &ticket, &mask));
	CHECK(ticket == 5 && mask == 5);
	REFUSED(INVALID, ErgoptiNav_CommitProfileSwap(0));
	REFUSED(INVALID, ErgoptiNav_AbortProfileSwap(0));
	g_nav_state.active_profile_swap_ticket = 1;
	REFUSED(NOT_FOUND, ErgoptiNav_CommitProfileSwap(1));
	REFUSED(NOT_FOUND, ErgoptiNav_AbortProfileSwap(1));
	g_nav_state.active_profile_swap_ticket = 0;

	ACCEPTED(ErgoptiNav_BeginProfileSwap(0, g_profiles, 9, &first, &ticket, &mask),
		memcpy(state->staged_profile_plan, g_profiles, sizeof(g_profiles));
		state->staged_profile_owner = first;
		state->active_profile_swap_ticket = state->next_profile_swap_ticket = 1;
		state->staged_profile_plan_generation = state->next_profile_plan_generation = 1;
		state->profile_transition = 1);
	CHECK(ticket == 1 && mask == 0);
	REFUSED(BUSY, ErgoptiNav_BeginProfileSwap(0, g_profiles, 9, &first, &ticket, &mask));
	REFUSED(NOT_FOUND, ErgoptiNav_CommitProfileSwap(2));
	REFUSED(NOT_FOUND, ErgoptiNav_AbortProfileSwap(2));
	ACCEPTED(ErgoptiNav_CommitProfileSwap(1),
		memcpy(state->profile_plan, g_profiles, sizeof(g_profiles));
		memset(state->staged_profile_plan, 0, sizeof(g_profiles));
		state->profile_owner = first;
		memset(&state->staged_profile_owner, 0, sizeof(first));
		state->profile_plan_generation = 1;
		state->profile_plan_valid = 1;
		state->active_profile_swap_ticket = state->staged_profile_plan_generation = 0;
		state->profile_transition = 0);

	/* The choices still owed to the old order are told with the change. */
	owed(0, NAV_RECEIPT_QUEUED, 1, 31, ERGOPTI_NAV_ACTION_PROFILE_SELECT, 1);
	owed(63, NAV_RECEIPT_CLAIMED, 2, 31, ERGOPTI_NAV_ACTION_PROFILE_SELECT, 4);
	owed(1, NAV_RECEIPT_QUEUED, 3, 32, ERGOPTI_NAV_ACTION_PROFILE_SELECT, 2);
	ACCEPTED(ErgoptiNav_BeginProfileSwap(31, g_profiles, 9, &second, &ticket, &mask),
		memcpy(state->staged_profile_plan, g_profiles, sizeof(g_profiles));
		state->staged_profile_owner = second;
		state->active_profile_swap_ticket = state->next_profile_swap_ticket = 2;
		state->staged_profile_plan_generation = state->next_profile_plan_generation = 2;
		state->profile_transition = 1);
	CHECK(ticket == 2 && mask == 0x09);
	ACCEPTED(ErgoptiNav_AbortProfileSwap(2),
		memset(state->staged_profile_plan, 0, sizeof(g_profiles));
		memset(&state->staged_profile_owner, 0, sizeof(first));
		state->active_profile_swap_ticket = state->staged_profile_plan_generation = 0;
		state->profile_transition = 0);
	/* And asked alone, for each owner. */
	REFUSED(OK, ErgoptiNav_ProfilePendingMask(31, &mask));
	CHECK(mask == 0x09);
	REFUSED(OK, ErgoptiNav_ProfilePendingMask(32, &mask));
	CHECK(mask == 0x02);
	mask = 5;
	REFUSED(INVALID, ErgoptiNav_ProfilePendingMask(0, &mask));
	REFUSED(INVALID, ErgoptiNav_ProfilePendingMask(31, NULL));
	NEVER_OVER_THE_STATE(INVALID, uint16_t, 2, ErgoptiNav_ProfilePendingMask(31, out));
	CHECK(mask == 5);
	finish();
}

/* ============================== */
/* ======= 7/ The Receipts ======= */
/* ============================== */

static void the_oldest_receipt_first(void)
{
	ready();
	ErgoptiNav_Receipt receipt;
	static const ErgoptiNav_Receipt nothing;
	memset(&receipt, 0xAA, sizeof(receipt));
	REFUSED(NOT_FOUND, ErgoptiNav_PollReceipt(&receipt));
	CHECK(memcmp(&receipt, &nothing, sizeof(nothing)) == 0);
	owed(0, NAV_RECEIPT_QUEUED, 9, 21, ERGOPTI_NAV_ACTION_JUMP, 3);
	owed(1, NAV_RECEIPT_CLAIMED, 1, 21, ERGOPTI_NAV_ACTION_JUMP, 4);
	owed(5, NAV_RECEIPT_QUEUED, 7, 21, ERGOPTI_NAV_ACTION_JUMP, 5);
	owed(63, NAV_RECEIPT_QUEUED, 8, 22, ERGOPTI_NAV_ACTION_JUMP, 6);
	/* What an empty place held is no receipt. */
	owed(2, NAV_RECEIPT_EMPTY, 2, 21, ERGOPTI_NAV_ACTION_JUMP, 7);
	REFUSED(INVALID, ErgoptiNav_PollReceipt(NULL));
	NEVER_OVER_THE_STATE(INVALID, ErgoptiNav_Receipt, sizeof(receipt), ErgoptiNav_PollReceipt(out));
	const struct { uint32_t place; uint64_t sequence; } rows[] = {{5, 7}, {63, 8}, {0, 9}};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%zu", index);
		ACCEPTED(ErgoptiNav_PollReceipt(&receipt), state->receipts[rows[index].place].state = NAV_RECEIPT_CLAIMED);
		CHECK(receipt.sequence == rows[index].sequence);
		CHECK(memcmp(&receipt, &g_nav_state.receipts[rows[index].place].receipt, sizeof(receipt)) == 0);
	}
	REFUSED(NOT_FOUND, ErgoptiNav_PollReceipt(&receipt));

	/* Each owner is told how many it still has to paint. */
	uint32_t pending = 5;
	g_nav_state.receipts[5].state = NAV_RECEIPT_QUEUED;
	REFUSED(OK, ErgoptiNav_PendingForToken(21, &pending));
	CHECK(pending == 3);
	REFUSED(OK, ErgoptiNav_PendingForToken(22, &pending));
	CHECK(pending == 1);
	REFUSED(OK, ErgoptiNav_PendingForToken(23, &pending));
	CHECK(pending == 0);
	pending = 5;
	REFUSED(INVALID, ErgoptiNav_PendingForToken(0, &pending));
	REFUSED(INVALID, ErgoptiNav_PendingForToken(21, NULL));
	NEVER_OVER_THE_STATE(INVALID, uint32_t, 4, ErgoptiNav_PendingForToken(21, out));
	CHECK(pending == 5);
	memset(g_nav_state.receipts, 0, sizeof(g_nav_state.receipts));
	finish();
}

/* The key held longest lies just after the last receipt: it is none, whatever it holds. */
static void what_is_no_receipt(void)
{
	ready();
	NavHeldKey *held = &g_nav_state.held_keys[0];
	*held = (NavHeldKey){.active = 1, .mode = NAV_HOLD_SUPPRESS, .axis = ERGOPTI_NAV_AXIS_VK, .code = 0x32, .extra_info = 21u << 8};
	uint64_t as_a_number;
	memcpy(&as_a_number, (const unsigned char *)held + 1, sizeof(as_a_number));
	ErgoptiNav_Receipt receipt;
	uint32_t pending = 5;
	REFUSED(NOT_FOUND, ErgoptiNav_PollReceipt(&receipt));
	REFUSED(OK, ErgoptiNav_PendingForToken(21, &pending));
	CHECK(pending == 0);
	REFUSED(NOT_FOUND, ErgoptiNav_CompleteReceipt(as_a_number, 21, 1));
	memset(held, 0, sizeof(*held));
	finish();
}

/* A receipt ends with the exact choice it carries; until then it stays. */
static void a_receipt_painted(void)
{
	ready();
	/* An emptied place may still hold the number of a receipt. */
	owed(0, NAV_RECEIPT_EMPTY, 7, 21, ERGOPTI_NAV_ACTION_JUMP, 3);
	owed(1, NAV_RECEIPT_QUEUED, 6, 21, ERGOPTI_NAV_ACTION_JUMP, 3);
	owed(63, NAV_RECEIPT_CLAIMED, 7, 21, ERGOPTI_NAV_ACTION_JUMP, 3);
	REFUSED(INVALID, ErgoptiNav_CompleteReceipt(0, 21, 3));
	REFUSED(INVALID, ErgoptiNav_CompleteReceipt(7, 0, 3));
	REFUSED(INVALID, ErgoptiNav_CompleteReceipt(7, 21, 0));
	REFUSED(NOT_FOUND, ErgoptiNav_CompleteReceipt(8, 21, 3));
	REFUSED(NOT_NOW, ErgoptiNav_CompleteReceipt(6, 21, 3));
	REFUSED(NOT_YOURS, ErgoptiNav_CompleteReceipt(7, 22, 3));
	REFUSED(INVALID, ErgoptiNav_CompleteReceipt(7, 21, 4));
	g_nav_state.stop_event = STOP_EVENT;
	ACCEPTED(ErgoptiNav_CompleteReceipt(7, 21, 3), memset(&state->receipts[63], 0, sizeof(state->receipts[63])));
	REFUSED(NOT_FOUND, ErgoptiNav_CompleteReceipt(7, 21, 3));
	/* The first receipt of the first owner about the first prediction, in the first place. */
	owed(0, NAV_RECEIPT_CLAIMED, 1, 1, ERGOPTI_NAV_ACTION_JUMP, 1);
	ACCEPTED(ErgoptiNav_CompleteReceipt(1, 1, 1), memset(&state->receipts[0], 0, sizeof(state->receipts[0])));
	CHECK(g_events_set == 0);

	/* A stop waits for the last one, and is told by it alone. */
	g_nav_state.draining = 1;
	g_nav_state.receipts[1].state = NAV_RECEIPT_CLAIMED;
	owed(2, NAV_RECEIPT_CLAIMED, 9, 21, ERGOPTI_NAV_ACTION_JUMP, 3);
	CHECK(ErgoptiNav_CompleteReceipt(6, 21, 3) == OK && g_events_set == 0);
	ACCEPTED(ErgoptiNav_CompleteReceipt(9, 21, 3), memset(&state->receipts[2], 0, sizeof(state->receipts[2])));
	CHECK(g_events_set == 1);
	/* Without a stop under way, the last one tells nobody. */
	g_nav_state.draining = 0;
	owed(2, NAV_RECEIPT_CLAIMED, 9, 21, ERGOPTI_NAV_ACTION_JUMP, 3);
	CHECK(ErgoptiNav_CompleteReceipt(9, 21, 3) == OK && g_events_set == 1);
	/* The thread cannot be told: the receipt is done all the same, and the error kept. */
	g_nav_state.draining = 1;
	g_event_refused = true;
	owed(2, NAV_RECEIPT_CLAIMED, 9, 21, ERGOPTI_NAV_ACTION_JUMP, 3);
	ACCEPTED(ErgoptiNav_CompleteReceipt(9, 21, 3),
		memset(&state->receipts[2], 0, sizeof(state->receipts[2]));
		state->last_os_error = 21);
	CHECK(g_events_set == 2 && ErgoptiNav_GetLastOsError() == 21 && g_depth == 0);
	/* Without a thread there is no event. */
	g_nav_state.stop_event = NULL;
	owed(2, NAV_RECEIPT_CLAIMED, 9, 21, ERGOPTI_NAV_ACTION_JUMP, 3);
	CHECK(ErgoptiNav_CompleteReceipt(9, 21, 3) == OK && g_events_set == 2);
	g_nav_state.draining = 0;
	finish();
}

/* ============================== */
/* ======= 8/ What It Tells ======= */
/* ============================== */

static void whether_it_may_stop(void)
{
	ready();
	uint8_t may = 5;
	REFUSED(OK, ErgoptiNav_CanStop(&may));
	CHECK(may == 1);
	g_editor_busy = 1;
	REFUSED(OK, ErgoptiNav_CanStop(&may));
	CHECK(may == 0);
	g_editor_busy = 0;
	may = 5;
	REFUSED(INVALID, ErgoptiNav_CanStop(NULL));
	NEVER_OVER_THE_STATE(INVALID, uint8_t, 1, ErgoptiNav_CanStop(out));
	/* New choices wait while it is suspended, and the kept keys forbid it. */
	REFUSED(INVALID, ErgoptiNav_SetSuspended(2));
	ACCEPTED(ErgoptiNav_SetSuspended(1), state->suspended = 1);
	ACCEPTED(ErgoptiNav_SetSuspended(0), state->suspended = 0);
	g_nav_state.terminal_queued = 1;
	REFUSED(BUSY, ErgoptiNav_SetSuspended(1));
	g_nav_state.suspended = 1;
	ACCEPTED(ErgoptiNav_SetSuspended(0), state->suspended = 0);
	g_nav_state.terminal_queued = 0;
	finish();
}

static void the_figures_of_the_hook(void)
{
	ready();
	g_nav_state.reassert_high_resolution = 1;
	g_nav_state.hook_keys_seen = 12;
	g_nav_state.hook_injected_armed = 13;
	g_nav_state.hook_reinstalls = 14;
	g_nav_state.hook_reinstall_failures = 15;
	g_nav_state.hook_failure_error = 16;
	ErgoptiNav_HookOrderStats stats;
	memset(&stats, 0xAA, sizeof(stats));
	stats.struct_size = 48;
	REFUSED(OK, ErgoptiNav_GetHookOrderStats(&stats));
	CHECK(stats.struct_size == 48 && stats.timer_high_resolution == 1 && stats.keys_seen == 12);
	CHECK(stats.injected_armed == 13 && stats.reinstalls == 14 && stats.reinstall_failures == 15);
	CHECK(stats.last_failure_error == 16 && stats.reserved == 0);
	stats.struct_size = 47;
	REFUSED(INVALID, ErgoptiNav_GetHookOrderStats(&stats));
	stats.struct_size = 49;
	REFUSED(INVALID, ErgoptiNav_GetHookOrderStats(&stats));
	REFUSED(INVALID, ErgoptiNav_GetHookOrderStats(NULL));
	uint32_t watch = 5;
	uint64_t resets = 5;
	g_nav_state.key_ledger_resets = 17;
	REFUSED(OK, ErgoptiNav_GetKeyLedgerHealth(&watch, &resets));
	CHECK(watch == 0 && resets == 17);
	g_nav_state.desktop_watch = STOP_EVENT;
	REFUSED(OK, ErgoptiNav_GetKeyLedgerHealth(&watch, &resets));
	CHECK(watch == 1 && resets == 17);
	REFUSED(INVALID, ErgoptiNav_GetKeyLedgerHealth(NULL, &resets));
	REFUSED(INVALID, ErgoptiNav_GetKeyLedgerHealth(&watch, NULL));
	g_nav_state.last_os_error = 18;
	CHECK(ErgoptiNav_GetLastOsError() == 18 && g_depth == 0);
	finish();
}

static void a_key_asked_for(void)
{
	ready();
	g_nav_state.key_ledger.slots[0] = (ErgoptiLedger_Slot){.sc = 0x1FF, .state = ERGOPTI_LEDGER_REAL_DOWN, .sequence = 41};
	/* Its release was kept with its press: it is down as long as they are owed. */
	g_nav_state.key_ledger.slots[1] = (ErgoptiLedger_Slot){.sc = 0x1E,
		.state = ERGOPTI_LEDGER_REAL_DOWN | ERGOPTI_LEDGER_HIDDEN | ERGOPTI_LEDGER_UP_OWED, .sequence = 42};
	g_nav_state.key_ledger.overflowed = 43;
	ErgoptiNav_KeyPress press = {.struct_size = 24, .flags = 5, .press_sequence = 5, .overflowed = 5};
	REFUSED(INVALID, ErgoptiNav_QueryKeyPress(0x200, &press));
	REFUSED(INVALID, ErgoptiNav_QueryKeyPress(0x1FF, NULL));
	press.struct_size = 23;
	REFUSED(INVALID, ErgoptiNav_QueryKeyPress(0x1FF, &press));
	press.struct_size = 25;
	REFUSED(INVALID, ErgoptiNav_QueryKeyPress(0x1FF, &press));
	CHECK(press.flags == 5 && press.press_sequence == 5 && press.overflowed == 5);
	press.struct_size = 24;
	REFUSED(OK, ErgoptiNav_QueryKeyPress(0x1FF, &press));
	CHECK(press.flags == ERGOPTI_NAV_KEY_REAL_DOWN && press.press_sequence == 41 && press.overflowed == 43);
	REFUSED(OK, ErgoptiNav_QueryKeyPress(0x20, &press));
	CHECK(press.flags == 0 && press.press_sequence == 0 && press.overflowed == 43);
	g_nav_state.terminal_queued = 1;
	REFUSED(OK, ErgoptiNav_QueryKeyPress(0x1E, &press));
	CHECK(press.flags == (ERGOPTI_NAV_KEY_REAL_DOWN | ERGOPTI_NAV_KEY_HIDDEN) && press.press_sequence == 42);
	g_nav_state.terminal_queued = 0;
	CHECK(ErgoptiNav_QueryKeyPress(0x1E, &press) == OK && g_depth == 0);
	CHECK(press.flags == 0 && press.press_sequence == 0);
	finish();
}

static void a_key_tried_without_a_hook(void)
{
	make_plans();
	ready();
	uint64_t generation;
	CHECK(ErgoptiNav_PreparePlan(g_plan, 12, &generation) == OK && ErgoptiNav_CommitPlan(generation) == OK);
	g_nav_state.active_owner = shown(21, 3, 0);
	/* A bare Alt is held: the call answers at once, as if its menu were already hidden. */
	g_nav_state.menu_undisguised = 1;
	const ErgoptiNav_TestEvent two = {.vk = 0x32, .kind = ERGOPTI_NAV_EVENT_DOWN}, none = {0};
	ErgoptiNav_DispatchResult result;
	memset(&result, 0xAA, sizeof(result));
	REFUSED(INVALID, ErgoptiNav_TestDispatch(&none, &result));
	REFUSED(INVALID, ErgoptiNav_TestDispatch(&two, NULL));
	NEVER_OVER_THE_STATE(INVALID, ErgoptiNav_DispatchResult, sizeof(result), ErgoptiNav_TestDispatch(&two, out));
	CHECK(result.disposition == 0xAA);
	g_nav_state.active_plan[3].modifiers = ERGOPTI_NAV_MOD_ALT;
	const ErgoptiNav_TestEvent alt_two = {.vk = 0x32, .modifiers = ERGOPTI_NAV_MOD_ALT, .kind = ERGOPTI_NAV_EVENT_DOWN};
	CHECK(ErgoptiNav_TestDispatch(&alt_two, &result) == OK && g_depth == 0);
	CHECK(result.disposition == ERGOPTI_NAV_DISPOSITION_SUPPRESS && result.receipt_created == 1);
	CHECK(result.route_index == 3 && result.receipt_sequence == 1 && g_nav_state.active_owner.active_index == 2);
	memset(g_nav_state.receipts, 0, sizeof(g_nav_state.receipts));
	memset(g_nav_state.held_keys, 0, sizeof(g_nav_state.held_keys));
	finish();
}

/* ================================= */
/* ======= 9/ The Routes Kept ======= */
/* ================================= */

static void the_routes_of_a_layout(void)
{
	CHECK(NavEnsureInitialized());
	g_nav_test_os_modifiers_enabled = 1;
#define REGISTER(owner, generation, count) ErgoptiNav_RegisterTerminalRoutes(owner, generation, LAYOUT, ROUTES, count)
	/* A first set that is refused leaves no owner, and keeps no storage. */
	REFUSED(ERGOPTI_REPLAY_INVALID_ARGUMENT, REGISTER(0, 1, 7));
	REFUSED(ERGOPTI_REPLAY_INVALID_ARGUMENT, REGISTER(OWNER, 0, 7));
	g_nav_state.terminal_routes.generation = 4;
	REFUSED(ERGOPTI_REPLAY_INVALID_ARGUMENT, REGISTER(OWNER, 1, 7));
	g_nav_state.terminal_routes.generation = 0;
	CHECK(g_allocated == 0);
	/* What earlier keys left in doubt is settled by an accepted one alone. */
	g_nav_state.terminal_caps_uncertain = g_nav_state.terminal_routes_uncertain = 1;
	g_nav_state.terminal_modifiers_uncertain = 1;
	g_nav_state.terminal_queued = 1;
	REFUSED(ERGOPTI_NAV_TERMINAL_ROUTE_BUSY, REGISTER(OWNER, 1, 7));
	g_nav_state.terminal_queued = 0;
	REFUSED(ERGOPTI_REPLAY_INVALID_ARGUMENT, REGISTER(OWNER, 0, 7));
	CHECK(REGISTER(OWNER, 1, 7) == ERGOPTI_REPLAY_OK && g_depth == 0 && g_allocated == 1);
	const ErgoptiReplay_State *routes = &g_nav_state.terminal_routes;
	CHECK(routes->owner == OWNER && routes->generation == 1 && routes->layout_id == LAYOUT && routes->route_count == 7);
	CHECK(memcmp(routes->routes, ROUTES, sizeof(ROUTES)) == 0);
	CHECK(!g_nav_state.terminal_caps_uncertain && !g_nav_state.terminal_routes_uncertain);
	CHECK(!g_nav_state.terminal_modifiers_uncertain);
	/* A newer one takes its place, of the same owner. */
	REFUSED(ERGOPTI_REPLAY_OWNER_MISMATCH, REGISTER(NOBODY, 2, 1));
	REFUSED(ERGOPTI_REPLAY_STALE_REGISTRATION, REGISTER(OWNER, 1, 1));
	CHECK(REGISTER(OWNER, 2, 1) == ERGOPTI_REPLAY_OK && routes->generation == 2 && routes->route_count == 1);
	CHECK(g_allocated == 1);

	/* A key held through the change, wherever it is kept, and what it leaves in doubt. */
	const struct { const char *what; uint8_t active, origin, kind, bits; int32_t status; uint8_t windows; bool routes, modifiers; } rows[] = {
		{"nothing is held", 0, 0, 0, 0, 0, 0, false, false},
		{"a letter", 1, ERGOPTI_REPLAY_PHYSICAL, ERGOPTI_REPLAY_CHARACTER, 0, 0, 0, false, false},
		{"a key without a route", 1, ERGOPTI_REPLAY_PHYSICAL, 0, 0, ERGOPTI_REPLAY_UNREGISTERED, 0, true, false},
		{"what a free place held", 0, ERGOPTI_REPLAY_PHYSICAL, 0, 0, ERGOPTI_REPLAY_UNREGISTERED, 0, false, false},
		{"a Ctrl nobody saw", 0, 0, 0, 0, 0, 0x01, false, true},
		{"a Shift nobody saw", 0, 0, 0, 0, 0, 0x10, false, true},
		{"a Shift that was seen", 1, ERGOPTI_REPLAY_PHYSICAL, ERGOPTI_REPLAY_MODIFIER, 0x10, 0, 0x10, false, false},
		{"another Shift", 1, ERGOPTI_REPLAY_PHYSICAL, ERGOPTI_REPLAY_MODIFIER, 0x10, 0, 0x20, false, true},
		{"one of the two", 1, ERGOPTI_REPLAY_PHYSICAL, ERGOPTI_REPLAY_MODIFIER, 0x10, 0, 0x30, false, true},
		{"a Shift replayed", 1, ERGOPTI_REPLAY_OWNED_REPLAY, ERGOPTI_REPLAY_MODIFIER, 0x10, 0, 0x10, false, true},
		{"a Shift released", 0, ERGOPTI_REPLAY_PHYSICAL, ERGOPTI_REPLAY_MODIFIER, 0x10, 0, 0x10, false, true},
		{"what is no Shift", 1, ERGOPTI_REPLAY_PHYSICAL, ERGOPTI_REPLAY_PREFIX, 0x10, 0, 0x10, false, true},
		{"a Shift let go since", 1, ERGOPTI_REPLAY_PHYSICAL, ERGOPTI_REPLAY_MODIFIER, 0x10, 0, 0, false, false}
	};
	uint64_t generation = 3;
	for (size_t index = 0; index < COUNT(rows); ++index)
		for (uint32_t place = 0; place < 64; place += 63) {
			ROW("%s, place %u", rows[index].what, place);
			memset(g_nav_state.terminal_routes.holds, 0, sizeof(g_nav_state.terminal_routes.holds));
			ErgoptiReplay_Hold *hold = &g_nav_state.terminal_routes.holds[place];
			hold->active = rows[index].active;
			hold->origin = rows[index].origin;
			hold->status = rows[index].status;
			hold->route.kind = rows[index].kind;
			hold->route.effective_modifiers_lr = rows[index].bits;
			g_nav_test_os_modifiers = rows[index].windows;
			CHECK(REGISTER(OWNER, generation++, 1) == ERGOPTI_REPLAY_OK);
			CHECK(g_nav_state.terminal_routes_uncertain == rows[index].routes);
			CHECK(g_nav_state.terminal_modifiers_uncertain == rows[index].modifiers);
			CHECK(g_nav_state.terminal_caps_uncertain == 0);
		}
	/* What lies after the last place is no key: here, the numbers of the attempts already made. */
	memset(g_nav_state.terminal_routes.holds, 0, sizeof(g_nav_state.terminal_routes.holds));
	g_nav_state.terminal_output.attempt_id = g_nav_state.terminal_output.next_attempt_id = 0x101;
	g_nav_state.terminal_output.count = 5;
	g_nav_test_os_modifiers = 0;
	CHECK(REGISTER(OWNER, generation++, 1) == ERGOPTI_REPLAY_OK && !g_nav_state.terminal_routes_uncertain);
	uint64_t recipes[2];
	uint32_t held = 5;
	REFUSED(OK, ErgoptiNav_ListTerminalHeldRecipes(OWNER, recipes, 2, &held));
	CHECK(held == 0);
	/* Both sides of Shift, each held in its own place. */
	ErgoptiReplay_Hold *holds = g_nav_state.terminal_routes.holds;
	memset(holds, 0, sizeof(g_nav_state.terminal_routes.holds));
	holds[1].active = holds[2].active = 1;
	holds[1].origin = holds[2].origin = ERGOPTI_REPLAY_PHYSICAL;
	holds[1].route.kind = holds[2].route.kind = ERGOPTI_REPLAY_MODIFIER;
	holds[1].route.effective_modifiers_lr = 0x10;
	holds[2].route.effective_modifiers_lr = 0x20;
	g_nav_test_os_modifiers = 0x30;
	CHECK(REGISTER(OWNER, generation, 1) == ERGOPTI_REPLAY_OK && !g_nav_state.terminal_modifiers_uncertain);
	finish();
}

/* The recipes of the keys still held: each once, and all or none. */
static void the_recipes_still_held(void)
{
	ready();
	uint64_t recipes[65];
	uint32_t count = 5;
	const uint64_t untouched = 0xAAAAAAAAAAAAAAAAull;
	memset(recipes, 0xAA, sizeof(recipes));
#define LIST(owner, out, room, how_many) ErgoptiNav_ListTerminalHeldRecipes(owner, out, room, how_many)
	REFUSED(OK, LIST(OWNER, NULL, 0, &count));
	CHECK(count == 0);
	count = 5;
	REFUSED(INVALID, LIST(0, recipes, 4, &count));
	REFUSED(INVALID, LIST(OWNER, recipes, 4, NULL));
	REFUSED(INVALID, LIST(OWNER, recipes, 65, &count));
	REFUSED(INVALID, LIST(OWNER, NULL, 4, &count));
	REFUSED(NOT_YOURS, LIST(NOBODY, recipes, 4, &count));
	g_nav_state.terminal_queued = 1;
	REFUSED(BUSY, LIST(OWNER, recipes, 4, &count));
	g_nav_state.terminal_queued = 0;
	NEVER_OVER_THE_STATE(INVALID, uint64_t, 32, LIST(OWNER, out, 4, &count));
	NEVER_OVER_THE_STATE(INVALID, uint32_t, 4, LIST(OWNER, recipes, 4, out));
	CHECK(count == 5 && recipes[0] == untouched);
	g_nav_state.terminal_routes.holds[7].active = 1;
	g_nav_state.terminal_routes.holds[7].route.recipe_id = 90;
	REFUSED(OK, LIST(OWNER, recipes, 1, &count));
	CHECK(count == 1 && recipes[0] == 90 && recipes[1] == untouched);
	g_nav_state.terminal_routes.holds[7].active = 0;
	recipes[0] = untouched;
	const struct { uint32_t place; uint8_t active; uint64_t recipe; } held[] = {
		{0, 1, 91}, {1, 1, 92}, {2, 1, 91}, {3, 1, 0}, {4, 0, 93}, {62, 1, 92}, {63, 1, 94}
	};
	for (size_t index = 0; index < COUNT(held); ++index) {
		g_nav_state.terminal_routes.holds[held[index].place].active = held[index].active;
		g_nav_state.terminal_routes.holds[held[index].place].route.recipe_id = held[index].recipe;
	}
	/* Without the room for all of them, their count alone is told. */
	REFUSED(INVALID, LIST(OWNER, recipes, 2, &count));
	CHECK(count == 3 && recipes[0] == untouched);
	count = 5;
	REFUSED(OK, LIST(OWNER, recipes, 3, &count));
	CHECK(count == 3 && recipes[0] == 91 && recipes[1] == 92 && recipes[2] == 94 && recipes[3] == untouched);
	/* Every place of the keyboard, just before the routes. */
	for (uint32_t place = 0; place < 64; ++place) {
		g_nav_state.terminal_routes.holds[place].active = 1;
		g_nav_state.terminal_routes.holds[place].route.recipe_id = 100 + place;
	}
	uint64_t *close = (uint64_t *)(void *)before_the_routes(64 * 8);
	REFUSED(OK, LIST(OWNER, close, 64, &count));
	CHECK(count == 64 && close[0] == 100 && close[63] == 163);
	finish();
}

/* ================================= */
/* ======= 10/ Keys Kept Aside ======= */
/* ================================= */

static void a_capture_begins(void)
{
	ready();
	uint64_t serial = 5;
	REFUSED(INVALID, ErgoptiNav_BeginTerminalCapture(0));
	REFUSED(INVALID, ErgoptiNav_BeginTerminalCaptureOwned(0, &serial));
	REFUSED(INVALID, ErgoptiNav_BeginTerminalCaptureOwned(TOKEN, NULL));
	NEVER_OVER_THE_STATE(INVALID, uint64_t, 8, ErgoptiNav_BeginTerminalCaptureOwned(TOKEN, out));
	uint8_t *const reasons[] = {&g_nav_state.suspended, &g_nav_state.draining, &g_nav_state.transition};
	for (size_t index = 0; index < COUNT(reasons); ++index) {
		ROW("%zu", index);
		*reasons[index] = 1;
		REFUSED(BUSY, ErgoptiNav_BeginTerminalCaptureOwned(TOKEN, &serial));
		*reasons[index] = 0;
	}
	g_nav_state.running = 0;
	REFUSED(BUSY, ErgoptiNav_BeginTerminalCaptureOwned(TOKEN, &serial));
	g_nav_state.running = 1;
	/* A dead key waits: its next key belongs to it. */
	g_nav_state.terminal_routes.composition.dead_key_id = 7;
	REFUSED(BUSY, ErgoptiNav_BeginTerminalCaptureOwned(TOKEN, &serial));
	g_nav_state.terminal_routes.composition.dead_key_id = 0;
	g_nav_state.terminal_queued = 1;
	REFUSED(BUSY, ErgoptiNav_BeginTerminalCaptureOwned(TOKEN, &serial));
	g_nav_state.terminal_queued = 0;
	/* No number is ever used twice. */
	g_nav_state.terminal_capture_serial = UINT64_MAX;
	REFUSED(NOT_NOW, ErgoptiNav_BeginTerminalCaptureOwned(TOKEN, &serial));
	g_nav_state.terminal_capture_serial = UINT64_MAX - 1;
	CHECK(serial == 5);
	/* What an earlier one left is gone. */
	g_nav_state.terminal_next_sequence = 9;
	g_nav_state.terminal_replayed = 6;
	g_nav_state.terminal_last_os_error = 6;
	g_nav_state.terminal_release_kind = ERGOPTI_NAV_TERMINAL_RELEASE_ABORT;
	g_nav_state.terminal_events[8191].vk = 6;
	ACCEPTED(ErgoptiNav_BeginTerminalCaptureOwned(TOKEN, &serial),
		state->terminal_capture_serial = UINT64_MAX;
		state->terminal_capture_base_sequence = 9;
		state->terminal_token = TOKEN;
		state->terminal_phase = ERGOPTI_NAV_TERMINAL_CAPTURING;
		state->terminal_replayed = state->terminal_last_os_error = 0;
		state->terminal_release_kind = ERGOPTI_NAV_TERMINAL_RELEASE_NONE;
		state->terminal_events[8191].vk = 0);
	CHECK(serial == UINT64_MAX);
	g_nav_state.terminal_capture_serial = 3;
	CHECK(ErgoptiNav_AbortTerminalCapture(TOKEN) == OK);
	ACCEPTED(ErgoptiNav_BeginTerminalCapture(TOKEN + 1),
		state->terminal_capture_serial = 4;
		state->terminal_token = TOKEN + 1;
		state->terminal_phase = ERGOPTI_NAV_TERMINAL_CAPTURING;
		state->terminal_release_kind = ERGOPTI_NAV_TERMINAL_RELEASE_NONE);
	CHECK(ErgoptiNav_AbortTerminalCapture(TOKEN + 1) == OK);
	finish();
}

static void what_a_capture_holds(void)
{
	ready();
	g_nav_state.terminal_token = TOKEN;
	g_nav_state.terminal_capture_serial = 4;
	g_nav_state.terminal_capture_base_sequence = 20;
	g_nav_state.terminal_next_sequence = 25;
	g_nav_state.terminal_phase = ERGOPTI_NAV_TERMINAL_RELEASE_PENDING;
	g_nav_state.terminal_prefix_queued = 1;
	g_nav_state.terminal_queued = 2;
	g_nav_state.terminal_replayed = 12;
	g_nav_state.terminal_last_os_error = 13;
	g_nav_state.terminal_release_kind = ERGOPTI_NAV_TERMINAL_RELEASE_ABORT;
	const ErgoptiNav_TerminalCaptureSnapshot kept = {.token = TOKEN, .phase = 2, .queued = 2, .replayed = 12,
		.last_os_error = 13, .release_kind = 2};
	ErgoptiNav_TerminalCaptureSnapshot capture;
	ErgoptiNav_TerminalCaptureOwnedSnapshot owned;
	memset(&capture, 0xAA, sizeof(capture));
	memset(&owned, 0xAA, sizeof(owned));
	REFUSED(INVALID, ErgoptiNav_GetTerminalCapture(0, &capture));
	REFUSED(INVALID, ErgoptiNav_GetTerminalCapture(TOKEN, NULL));
	REFUSED(NOT_YOURS, ErgoptiNav_GetTerminalCapture(TOKEN + 1, &capture));
	REFUSED(INVALID, ErgoptiNav_GetTerminalCaptureOwned(0, 4, &owned));
	REFUSED(INVALID, ErgoptiNav_GetTerminalCaptureOwned(TOKEN, 0, &owned));
	REFUSED(INVALID, ErgoptiNav_GetTerminalCaptureOwned(TOKEN, 4, NULL));
	REFUSED(NOT_YOURS, ErgoptiNav_GetTerminalCaptureOwned(TOKEN, 3, &owned));
	REFUSED(NOT_YOURS, ErgoptiNav_GetTerminalCaptureOwned(TOKEN + 1, 4, &owned));
	CHECK(capture.phase == 0xAAAAAAAAu && owned.capture.phase == 0xAAAAAAAAu);
	NEVER_OVER_THE_STATE(INVALID, ErgoptiNav_TerminalCaptureSnapshot, 28, ErgoptiNav_GetTerminalCapture(TOKEN, out));
	NEVER_OVER_THE_STATE(INVALID, ErgoptiNav_TerminalCaptureOwnedSnapshot, 44,
		ErgoptiNav_GetTerminalCaptureOwned(TOKEN, 4, out));
	/* Each asks for its own size: both fit just before the routes. */
	ErgoptiNav_TerminalCaptureSnapshot *close = (void *)before_the_routes(28);
	REFUSED(OK, ErgoptiNav_GetTerminalCapture(TOKEN, close));
	CHECK(memcmp(close, &kept, 28) == 0);
	ErgoptiNav_TerminalCaptureOwnedSnapshot *close_owned = (void *)before_the_routes(44);
	REFUSED(OK, ErgoptiNav_GetTerminalCaptureOwned(TOKEN, 4, close_owned));
	CHECK(memcmp(&close_owned->capture, &kept, 28) == 0);
	CHECK(close_owned->capture_base_sequence == 20 && close_owned->captured_through_sequence == 25);

	/* One kept key is read in its place, after those a dead key keeps. */
	for (uint32_t index = 0; index < 3; ++index) {
		g_nav_state.terminal_events[index].sequence = 21 + index;
		memset(&g_nav_state.terminal_events[index].route, 0x50 + index, sizeof(g_nav_state.terminal_events[index].route));
	}
	ErgoptiNav_TerminalRouteSnapshot route;
	memset(&route, 0xAA, sizeof(route));
	REFUSED(INVALID, ErgoptiNav_PeekTerminalRoute(0, 0, &route));
	REFUSED(INVALID, ErgoptiNav_PeekTerminalRoute(TOKEN, 0, NULL));
	REFUSED(NOT_YOURS, ErgoptiNav_PeekTerminalRoute(TOKEN + 1, 0, &route));
	REFUSED(NOT_FOUND, ErgoptiNav_PeekTerminalRoute(TOKEN, 2, &route));
	REFUSED(INVALID, ErgoptiNav_PeekTerminalRouteOwned(TOKEN, 0, 0, &route));
	REFUSED(NOT_YOURS, ErgoptiNav_PeekTerminalRouteOwned(TOKEN, 3, 0, &route));
	CHECK(route.token == 0xAAAAAAAAAAAAAAAAull);
	NEVER_OVER_THE_STATE(INVALID, ErgoptiNav_TerminalRouteSnapshot, sizeof(route), ErgoptiNav_PeekTerminalRoute(TOKEN, 0, out));
	for (uint32_t index = 0; index < 2; ++index) {
		ROW("%u", index);
		unsigned char expected[168];
		memset(expected, 0x51 + index, sizeof(expected));
		REFUSED(OK, index == 0 ? ErgoptiNav_PeekTerminalRoute(TOKEN, index, &route)
			: ErgoptiNav_PeekTerminalRouteOwned(TOKEN, 4, index, &route));
		CHECK(route.token == TOKEN && route.sequence == 22 + index && memcmp(&route.route, expected, 168) == 0);
	}
	g_nav_state.terminal_prefix_queued = g_nav_state.terminal_queued = 0;
	g_nav_state.terminal_phase = ERGOPTI_NAV_TERMINAL_IDLE;
	finish();
}

/* ================================= */
/* ======= 11/ Keys Given Back ======= */
/* ================================= */

/* What a key kept becomes for Windows: its place on the keyboard, or its name without one. */
static void a_key_given_back(void)
{
	const struct { const char *what; NavTerminalKeyEdge edge; WORD vk, scan; DWORD flags; } rows[] = {
		{"a press", {.vk = 0x41, .sc = 0x1E}, 0, 0x1E, KEYEVENTF_SCANCODE},
		{"a release", {.vk = 0x41, .sc = 0x1E, .key_up = 1}, 0, 0x1E, KEYEVENTF_SCANCODE | KEYEVENTF_KEYUP},
		{"an arrow", {.vk = 0x25, .sc = 0x4B, .extended = 1}, 0, 0x4B, KEYEVENTF_SCANCODE | KEYEVENTF_EXTENDEDKEY},
		{"its release", {.vk = 0x25, .sc = 0x4B, .extended = 1, .key_up = 1}, 0, 0x4B,
			KEYEVENTF_SCANCODE | KEYEVENTF_EXTENDEDKEY | KEYEVENTF_KEYUP},
		{"the first place", {.vk = 0x1B, .sc = 1}, 0, 1, KEYEVENTF_SCANCODE},
		{"a key without a place", {.vk = 0xAD}, 0xAD, 0, 0},
		{"its release", {.vk = 0xAD, .key_up = 1}, 0xAD, 0, KEYEVENTF_KEYUP}
	};
	ready();
	CHECK(ErgoptiNav_BeginTerminalCapture(TOKEN) == OK);
	for (uint32_t index = 0; index < COUNT(rows); ++index) {
		g_nav_state.terminal_events[index] = rows[index].edge;
		g_nav_state.terminal_events[index].sequence = index + 1;
	}
	g_nav_state.terminal_queued = COUNT(rows);
	g_nav_state.terminal_last_os_error = g_nav_state.last_os_error = 6;
	soil();
	CHECK(ErgoptiNav_CommitTerminalCapture(TOKEN) == OK && g_depth == 0);
	CHECK(g_typed_count == 1 && g_typed[0].count == COUNT(rows));
	for (uint32_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		const INPUT *input = &g_typed[0].inputs[index];
		CHECK(input->type == INPUT_KEYBOARD && input->ki.wVk == rows[index].vk && input->ki.wScan == rows[index].scan);
		CHECK(input->ki.dwFlags == rows[index].flags && input->ki.time == 0);
		CHECK(input->ki.dwExtraInfo == 0x4552475054524D31ull);
	}
	CHECK(g_nav_state.terminal_phase == ERGOPTI_NAV_TERMINAL_IDLE && g_nav_state.terminal_replayed == COUNT(rows));
	CHECK(g_nav_state.terminal_release_kind == ERGOPTI_NAV_TERMINAL_RELEASE_COMMIT);
	CHECK(g_nav_state.terminal_last_os_error == 0 && g_nav_state.last_os_error == 0);
	CHECK(g_nav_state.terminal_queued == 0 && !g_nav_state.terminal_release_active);
	for (uint32_t index = 0; index < COUNT(rows); ++index) CHECK(g_nav_state.terminal_events[index].sequence == 0);
	/* Asked again, it is done already; the other way, it is too late. */
	REFUSED(OK, ErgoptiNav_CommitTerminalCapture(TOKEN));
	REFUSED(NOT_NOW, ErgoptiNav_AbortTerminalCapture(TOKEN));
	CHECK(g_typed_count == 1);
	finish();
}

/* Keys numbered from one, each by its number. */
static void keep_keys(uint32_t count)
{
	for (uint32_t index = 0; index < count; ++index)
		g_nav_state.terminal_events[index] = (NavTerminalKeyEdge){.vk = (uint16_t)(index + 1), .sequence = index + 1};
	g_nav_state.terminal_queued = count;
	g_nav_state.terminal_next_sequence = count;
}
static void given_back(int call, uint32_t first, uint32_t count)
{
	CHECK(g_typed_count > call && g_typed[call].count == count);
	for (uint32_t index = 0; index < count; ++index) CHECK(g_typed[call].inputs[index].ki.wVk == first + index);
}

/* A long typing goes out by parts of 128, in order and whole. */
static void many_keys_given_back(void)
{
	/* The first of them may wait for a dead key: they go with the others. */
	const struct { uint32_t keys, waiting; uint32_t parts[3]; } rows[] = {
		{0, 0, {0}}, {1, 0, {1}}, {127, 2, {127}}, {128, 2, {128}}, {129, 2, {128, 1}}, {300, 2, {128, 128, 44}},
		{129, 129, {128, 1}}, {300, 300, {128, 128, 44}}
	};
	ready();
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%u keys, %u waiting", rows[index].keys, rows[index].waiting);
		windows_types(ALL, ALL);
		CHECK(ErgoptiNav_BeginTerminalCapture(TOKEN) == OK);
		keep_keys(rows[index].keys);
		g_nav_state.terminal_prefix_queued = rows[index].waiting;
		g_nav_state.terminal_queued -= rows[index].waiting;
		CHECK(ErgoptiNav_AbortTerminalCapture(TOKEN) == OK && g_depth == 0);
		uint32_t first = 1;
		int call = 0;
		for (; call < 3 && rows[index].parts[call] != 0; ++call) {
			given_back(call, first, rows[index].parts[call]);
			first += rows[index].parts[call];
		}
		CHECK(g_typed_count == call && g_nav_state.terminal_replayed == rows[index].keys);
		CHECK(g_nav_state.terminal_release_kind == ERGOPTI_NAV_TERMINAL_RELEASE_ABORT);
		CHECK(g_nav_state.terminal_prefix_queued == 0 && g_nav_state.terminal_queued == 0);
	}
	finish();
}

/* Windows types a part of them: the rest stays, and goes out later from there. */
static void keys_windows_refuses(void)
{
	const struct { const char *what; UINT accepted; DWORD error; uint32_t typed; DWORD told; } rows[] = {
		{"none", 0, 5, 0, 5},
		{"the first", 1, 5, 1, 5},
		{"all but one", 4, 5, 4, 5},
		{"none, without a reason", 0, 0, 0, ERROR_WRITE_FAULT},
		{"more than there were", 6, 5, 0, 5}
	};
	ready();
	for (size_t index = 0; index < COUNT(rows); ++index)
		for (uint32_t prefix = 0; prefix < 5; prefix += 2) {
			ROW("%s, prefix %u", rows[index].what, prefix);
			windows_types(rows[index].accepted, ALL);
			g_typed_error = rows[index].error;
			CHECK(ErgoptiNav_BeginTerminalCapture(TOKEN) == OK);
			keep_keys(5);
			g_nav_state.terminal_prefix_queued = prefix;
			g_nav_state.terminal_queued = 5 - prefix;
			CHECK(ErgoptiNav_CommitTerminalCapture(TOKEN) == SYSTEM && g_depth == 0 && g_typed_count == 1);
			const uint32_t gone = rows[index].typed, prefix_gone = gone < prefix ? gone : prefix;
			CHECK(g_nav_state.terminal_phase == ERGOPTI_NAV_TERMINAL_RELEASE_PENDING && !g_nav_state.terminal_release_active);
			CHECK(g_nav_state.terminal_replayed == gone);
			CHECK(g_nav_state.terminal_prefix_queued == prefix - prefix_gone);
			CHECK(g_nav_state.terminal_queued == 5 - prefix - (gone - prefix_gone));
			CHECK(g_nav_state.terminal_last_os_error == rows[index].told && g_nav_state.last_os_error == rows[index].told);
			for (uint32_t at = 0; at < 5; ++at) CHECK(g_nav_state.terminal_events[at].vk == (at < 5 - gone ? gone + 1 + at : 0));
			/* It was given back as typed: it can no longer be taken back. */
			REFUSED(NOT_NOW, ErgoptiNav_AbortTerminalCapture(TOKEN));
			g_typed_error = 0;
			CHECK(ErgoptiNav_CommitTerminalCapture(TOKEN) == OK);
			given_back(1, gone + 1, 5 - gone);
			CHECK(g_nav_state.terminal_replayed == 5 && g_nav_state.terminal_last_os_error == 0);
			CHECK(g_nav_state.last_os_error == 0);
		}
	finish();
}

/* The caller has read some of the keys: no later one goes out. */
static void only_the_keys_already_read(void)
{
	ready();
	uint64_t serial;
	CHECK(ErgoptiNav_BeginTerminalCaptureOwned(TOKEN, &serial) == OK && serial == 1);
	keep_keys(5);
#define RELEASE(token, serial, through, committed) ErgoptiNav_ReleaseTerminalCaptureOwned(token, serial, through, committed)
	REFUSED(INVALID, RELEASE(TOKEN, 0, 3, 1));
	REFUSED(INVALID, RELEASE(TOKEN, 1, 3, 2));
	REFUSED(INVALID, RELEASE(0, 1, 3, 1));
	REFUSED(INVALID, RELEASE(TOKEN, 1, 6, 1));
	REFUSED(NOT_YOURS, RELEASE(TOKEN, 2, 3, 1));
	REFUSED(NOT_YOURS, RELEASE(TOKEN + 1, 1, 3, 1));
	/* None was read: nothing goes out, and the way is chosen all the same. */
	ACCEPTED(RELEASE(TOKEN, 1, 0, 1) == BUSY ? OK : -1,
		state->terminal_phase = ERGOPTI_NAV_TERMINAL_RELEASE_PENDING;
		state->terminal_release_kind = ERGOPTI_NAV_TERMINAL_RELEASE_COMMIT);
	CHECK(g_typed_count == 0);
	CHECK(RELEASE(TOKEN, 1, 3, 1) == BUSY && g_depth == 0);
	given_back(0, 1, 3);
	CHECK(g_typed_count == 1 && g_nav_state.terminal_queued == 2 && g_nav_state.terminal_replayed == 3);
	CHECK(g_nav_state.terminal_phase == ERGOPTI_NAV_TERMINAL_RELEASE_PENDING && !g_nav_state.terminal_release_active);
	REFUSED(NOT_NOW, RELEASE(TOKEN, 1, 5, 0));
	CHECK(RELEASE(TOKEN, 1, 5, 1) == OK);
	given_back(1, 4, 2);
	/* A legacy call reads all it has, whatever its number. */
	CHECK(ErgoptiNav_BeginTerminalCapture(TOKEN) == OK);
	keep_keys(1);
	g_nav_state.terminal_events[0].sequence = 99;
	CHECK(RELEASE(TOKEN, 2, 1, 0) == BUSY);
	CHECK(ErgoptiNav_AbortTerminalCapture(TOKEN) == OK);
	finish();
}

/* A key a text already replaced is not typed again, nor its release. */
static void a_key_already_replaced(void)
{
	enum { FREE = 0, SETTLED = 1, FORBIDDEN = 2 };
	const struct { const char *what; uint32_t prefix, queued; uint8_t first, up; uint64_t sequence; bool held; int32_t answer;
		uint32_t typed, left, replayed; } rows[] = {
		{"a key", 0, 2, FREE, 0, 1, false, OK, 2, 0, 2},
		{"a release settled", 0, 2, SETTLED, 1, 1, false, OK, 1, 0, 2},
		{"the last one read, settled", 0, 1, SETTLED, 1, 2, false, OK, 0, 0, 1},
		{"a press settled", 0, 2, SETTLED, 0, 1, false, BUSY, 0, 2, 0},
		{"a release settled but not read", 0, 2, SETTLED, 1, 3, false, BUSY, 0, 2, 0},
		{"a release settled behind a dead key", 1, 1, SETTLED, 1, 1, false, BUSY, 0, 2, 0},
		{"a repeat that needs its text", 0, 2, FORBIDDEN, 0, 1, false, BUSY, 0, 2, 0},
		{"the last release settled", 0, 1, SETTLED, 1, 1, false, OK, 0, 0, 1},
		{"the last release settled, its key still down", 0, 1, SETTLED, 1, 1, true, BUSY, 0, 0, 1},
		{"keys, a replaced one still down", 0, 2, FREE, 0, 1, true, BUSY, 2, 0, 2}
	};
	ready();
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		windows_types(ALL, ALL);
		CHECK(ErgoptiNav_BeginTerminalCapture(TOKEN) == OK);
		keep_keys(2);
		g_nav_state.terminal_prefix_queued = rows[index].prefix;
		g_nav_state.terminal_queued = rows[index].queued;
		if (rows[index].queued + rows[index].prefix == 1) memset(&g_nav_state.terminal_events[1], 0, sizeof(NavTerminalKeyEdge));
		g_nav_state.terminal_events[0].output_settled = rows[index].first == SETTLED;
		g_nav_state.terminal_events[0].raw_forbidden = rows[index].first == FORBIDDEN;
		g_nav_state.terminal_events[0].key_up = rows[index].up;
		g_nav_state.terminal_events[0].sequence = rows[index].sequence;
		g_nav_state.terminal_transformed_down[63] = rows[index].held;
		g_nav_state.terminal_last_os_error = g_nav_state.last_os_error = 6;
		CHECK(RELEASE(TOKEN, g_nav_state.terminal_capture_serial, 2, 1) == rows[index].answer && g_depth == 0);
		uint32_t went = 0;
		for (int call = 0; call < g_typed_count; ++call) went += g_typed[call].count;
		CHECK(went == rows[index].typed && g_nav_state.terminal_replayed == rows[index].replayed);
		CHECK(g_nav_state.terminal_prefix_queued + g_nav_state.terminal_queued == rows[index].left);
		CHECK(g_nav_state.terminal_phase == (rows[index].answer == OK ? ERGOPTI_NAV_TERMINAL_IDLE : ERGOPTI_NAV_TERMINAL_RELEASE_PENDING));
		CHECK(!g_nav_state.terminal_release_active);
		/* An older failure is over once every key has left. */
		if (rows[index].answer == OK) CHECK(g_nav_state.terminal_last_os_error == 0 && g_nav_state.last_os_error == 0);
		else CHECK(g_nav_state.last_os_error == 6);
		g_nav_state.terminal_transformed_down[63] = 0;
		g_nav_state.terminal_prefix_queued = g_nav_state.terminal_queued = 0;
		g_nav_state.terminal_phase = ERGOPTI_NAV_TERMINAL_IDLE;
	}
	/* A key replaced in the middle: those before it go, those after wait for it. */
	windows_types(ALL, ALL);
	CHECK(ErgoptiNav_BeginTerminalCapture(TOKEN) == OK);
	keep_keys(3);
	g_nav_state.terminal_events[1].output_settled = g_nav_state.terminal_events[1].key_up = 1;
	CHECK(ErgoptiNav_CommitTerminalCapture(TOKEN) == OK && g_typed_count == 2);
	given_back(0, 1, 1);
	given_back(1, 3, 1);
	CHECK(g_nav_state.terminal_replayed == 3);
	finish();
}

/* A Shift given back while the finger still holds it belongs to the finger afterwards. */
static void a_shift_still_held(void)
{
	ready();
	const struct { const char *what; UINT accepted; int32_t answer; uint8_t physical, replayed; } rows[] = {
		{"all given back", ALL, OK, 0x11, 0}, {"refused", 0, SYSTEM, 0x01, 0x10}
	};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		windows_types(rows[index].accepted, ALL);
		CHECK(ErgoptiNav_BeginTerminalCapture(TOKEN) == OK);
		keep_keys(1);
		g_nav_state.physical_modifiers_lr = 0x01;
		g_nav_state.terminal_replay_modifiers_lr = 0x10;
		CHECK(ErgoptiNav_CommitTerminalCapture(TOKEN) == rows[index].answer);
		CHECK(g_nav_state.physical_modifiers_lr == rows[index].physical);
		CHECK(g_nav_state.terminal_replay_modifiers_lr == rows[index].replayed);
	}
	CHECK(ErgoptiNav_CommitTerminalCapture(TOKEN) == OK);
	finish();
}

/* What happens while Windows types: the lock is free, so anything may. */
static int32_t g_meanwhile[2];
static void ask_again(void)
{
	g_meanwhile[0] = ErgoptiNav_CommitTerminalCapture(TOKEN);
	g_meanwhile[1] = ErgoptiNav_BeginTerminalCapture(TOKEN + 1);
	ErgoptiNav_TerminalCaptureSnapshot capture;
	CHECK(ErgoptiNav_GetTerminalCapture(TOKEN, &capture) == OK && capture.phase == ERGOPTI_NAV_TERMINAL_REPLAYING);
	g_while_typing = NULL;
}
static void another_token(void)
{
	g_nav_state.terminal_token = TOKEN + 1;
}
static void another_interval(void)
{
	++g_nav_state.terminal_capture_serial;
}
static void too_many_keys(void)
{
	g_nav_state.terminal_phase = ERGOPTI_NAV_TERMINAL_FAULTED;
}
static void one_more_key(void)
{
	g_nav_state.terminal_events[2] = (NavTerminalKeyEdge){.vk = 3, .sequence = 3};
	g_nav_state.terminal_queued = 3;
	g_while_typing = NULL;
}
static void finished_already(void)
{
	g_nav_state.terminal_phase = ERGOPTI_NAV_TERMINAL_IDLE;
	g_nav_state.terminal_events[2] = (NavTerminalKeyEdge){.vk = 3, .sequence = 3};
	g_nav_state.terminal_queued = 3;
}
static void finished_otherwise(void)
{
	finished_already();
	g_nav_state.terminal_release_kind = ERGOPTI_NAV_TERMINAL_RELEASE_ABORT;
}
static void taken_otherwise(void)
{
	one_more_key();
	g_nav_state.terminal_release_kind = ERGOPTI_NAV_TERMINAL_RELEASE_ABORT;
}
static void what_happens_while_it_types(void)
{
	const struct { const char *what; void (*happens)(void); UINT accepted; int32_t answer; uint32_t left, replayed; uint8_t active; int calls; } rows[] = {
		{"it is asked again", ask_again, ALL, OK, 0, 2, 0, 1},
		{"another key is kept", one_more_key, ALL, OK, 0, 3, 0, 2},
		/* The keys are those of somebody else now: neither they nor the release are ours. */
		{"another owner takes over", another_token, ALL, NOT_YOURS, 2, 0, 1, 1},
		{"another interval begins", another_interval, ALL, NOT_YOURS, 2, 0, 1, 1},
		{"the room runs out", too_many_keys, ALL, SYSTEM, 0, 2, 0, 1},
		{"the room runs out and Windows refuses", too_many_keys, 1, SYSTEM, 1, 1, 0, 1},
		{"it ends the same way", finished_already, ALL, OK, 1, 2, 0, 1},
		{"it ends the other way", finished_otherwise, ALL, NOT_NOW, 1, 2, 0, 1},
		{"the other way is chosen", taken_otherwise, ALL, NOT_NOW, 1, 2, 0, 1}
	};
	ready();
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		windows_types(rows[index].accepted, ALL);
		CHECK(ErgoptiNav_BeginTerminalCapture(TOKEN) == OK);
		keep_keys(2);
		g_nav_state.last_os_error = 6;
		g_nav_state.physical_modifiers_lr = 0;
		g_nav_state.terminal_replay_modifiers_lr = 0x10;
		g_while_typing = rows[index].happens;
		CHECK(ErgoptiNav_CommitTerminalCapture(TOKEN) == rows[index].answer && g_depth == 0);
		g_while_typing = NULL;
		CHECK(g_typed_count == rows[index].calls && g_nav_state.terminal_queued == rows[index].left);
		CHECK(g_nav_state.terminal_replayed == rows[index].replayed && g_nav_state.terminal_release_active == rows[index].active);
		/* A Shift given back is the finger's only once all ended well. */
		CHECK(g_nav_state.physical_modifiers_lr == (rows[index].answer == OK ? 0x10 : 0));
		CHECK(g_nav_state.terminal_replay_modifiers_lr == (rows[index].answer == OK ? 0 : 0x10));
		if (rows[index].happens == too_many_keys)
			CHECK(g_nav_state.terminal_phase == ERGOPTI_NAV_TERMINAL_FAULTED && g_nav_state.last_os_error == 6);
		g_nav_state.terminal_queued = g_nav_state.terminal_release_active = 0;
		g_nav_state.terminal_phase = ERGOPTI_NAV_TERMINAL_IDLE;
	}
	CHECK(g_meanwhile[0] == BUSY && g_meanwhile[1] == BUSY);
	finish();
}

/* Each reason to give nothing back. */
static void nothing_is_given_back(void)
{
	ready();
	CHECK(ErgoptiNav_BeginTerminalCapture(TOKEN) == OK);
	keep_keys(2);
	REFUSED(INVALID, ErgoptiNav_CommitTerminalCapture(0));
	REFUSED(NOT_YOURS, ErgoptiNav_CommitTerminalCapture(TOKEN + 1));
	REFUSED(INVALID, NavReleaseTerminalCaptureBound(TOKEN, 0, 9, ERGOPTI_NAV_TERMINAL_RELEASE_COMMIT, NULL, NULL));
	REFUSED(INVALID, NavReleaseTerminalCaptureBound(TOKEN, 0, 9, ERGOPTI_NAV_TERMINAL_RELEASE_NONE, NavSendTerminalInputsSystem, NULL));
	REFUSED(INVALID, NavReleaseTerminalCaptureBound(TOKEN, 0, 9, 3, NavSendTerminalInputsSystem, NULL));
	g_nav_state.terminal_release_active = 1;
	REFUSED(BUSY, ErgoptiNav_CommitTerminalCapture(TOKEN));
	g_nav_state.terminal_release_active = 0;
	g_nav_state.terminal_output.active = 1;
	REFUSED(BUSY, ErgoptiNav_CommitTerminalCapture(TOKEN));
	g_nav_state.terminal_output.active = 0;
	/* A key was lost: none of the others is typed without it. */
	g_nav_state.terminal_phase = ERGOPTI_NAV_TERMINAL_FAULTED;
	REFUSED(SYSTEM, ErgoptiNav_CommitTerminalCapture(TOKEN));
	/* Nothing is under way: a key still there is no finished release. */
	g_nav_state.terminal_phase = ERGOPTI_NAV_TERMINAL_IDLE;
	g_nav_state.terminal_release_kind = ERGOPTI_NAV_TERMINAL_RELEASE_COMMIT;
	REFUSED(NOT_NOW, ErgoptiNav_CommitTerminalCapture(TOKEN));
	g_nav_state.terminal_queued = 0;
	g_nav_state.terminal_prefix_queued = 1;
	REFUSED(NOT_NOW, ErgoptiNav_CommitTerminalCapture(TOKEN));
	g_nav_state.terminal_prefix_queued = 0;
	REFUSED(NOT_NOW, ErgoptiNav_AbortTerminalCapture(TOKEN));
	REFUSED(OK, ErgoptiNav_CommitTerminalCapture(TOKEN));
	CHECK(g_typed_count == 0);
	/* A sender that comes too late does nothing at all. */
	g_nav_state.terminal_release_active = 1;
	REFUSED(NOT_YOURS, NavReleaseTerminalCaptureOwned(TOKEN + 1, 1, 9, 1, NavSendTerminalInputsSystem, NULL));
	REFUSED(NOT_YOURS, NavReleaseTerminalCaptureOwned(TOKEN, 2, 9, 1, NavSendTerminalInputsSystem, NULL));
	g_nav_state.terminal_release_active = 0;
	finish();
}

/* ===================================== */
/* ======= 12/ A Text for a Key ======= */
/* ===================================== */

static const uint16_t AB[] = {'a', 'b'};
static ErgoptiOutput_Key planned(uint64_t sequence, const uint16_t *text, uint32_t length)
{
	ErgoptiOutput_Key output = {0};
	CHECK(ErgoptiNav_PlanTerminalOutput(OWNER, TOKEN, sequence, text, length, &output) == OK && g_depth == 0);
	CHECK(output.token == TOKEN && output.sequence == sequence && output.plan_id != 0);
	return output;
}
/* The whole text goes out: every unit accepted, the key itself not yet gone. */
static void written(const ErgoptiOutput_Key *output, uint32_t units)
{
	ErgoptiOutput_Unit copied[8];
	uint32_t count = 0;
	uint64_t attempt = 0;
	CHECK(ErgoptiNav_BeginTerminalOutputAttempt(OWNER, output, copied, 8, &count, &attempt) == OK && count == units);
	CHECK(ErgoptiNav_AcknowledgeTerminalOutput(OWNER, output, attempt, units) == OK && g_depth == 0);
}
static void replaced(uint64_t sequence, const uint16_t *text, uint32_t length)
{
	const ErgoptiOutput_Key output = planned(sequence, text, length);
	if (length != 0) written(&output, 2 * length);
	CHECK(ErgoptiNav_ConsumeTerminalOutput(OWNER, &output) == OK && g_depth == 0);
}
static void queue_is(uint32_t prefix, uint32_t queued, uint32_t replayed)
{
	CHECK(g_nav_state.terminal_prefix_queued == prefix && g_nav_state.terminal_queued == queued);
	CHECK(g_nav_state.terminal_replayed == replayed && !g_nav_state.terminal_output.active);
}

static void a_text_shown_before(void)
{
	typing();
	press(SHIFT);
	press(LETTER);
	static uint16_t text[1025];
	static ErgoptiOutput_Unit units[2049];
	for (size_t index = 0; index < COUNT(text); ++index) text[index] = 'x';
	ErgoptiNav_TerminalOutputPreview preview;
	memset(&preview, 0xAA, sizeof(preview));
#define PREVIEW(owner, token, sequence, index, text, length, out, units, room) \
	ErgoptiNav_PreviewTerminalOutput(owner, token, sequence, index, text, length, out, units, room)
	REFUSED(INVALID, PREVIEW(0, TOKEN, 3, 2, text, 2, &preview, units, 8));
	REFUSED(INVALID, PREVIEW(OWNER, 0, 3, 2, text, 2, &preview, units, 8));
	REFUSED(INVALID, PREVIEW(OWNER, TOKEN, 0, 2, text, 2, &preview, units, 8));
	REFUSED(INVALID, PREVIEW(OWNER, TOKEN, 3, 2, text, 2, NULL, units, 8));
	REFUSED(INVALID, PREVIEW(OWNER, TOKEN, 3, 2, NULL, 2, &preview, units, 8));
	REFUSED(INVALID, PREVIEW(OWNER, TOKEN, 3, 2, text, 2, &preview, NULL, 8));
	REFUSED(INVALID, PREVIEW(OWNER, TOKEN, 3, 2, text, 1025, &preview, NULL, 0));
	REFUSED(INVALID, PREVIEW(OWNER, TOKEN, 3, 2, text, 2, &preview, units, 2049));
	REFUSED(NOT_YOURS, PREVIEW(NOBODY, TOKEN, 3, 2, text, 2, &preview, units, 8));
	REFUSED(NOT_YOURS, PREVIEW(OWNER, TOKEN + 1, 3, 2, text, 2, &preview, units, 8));
	REFUSED(NOT_FOUND, PREVIEW(OWNER, TOKEN, 3, 4, text, 2, &preview, units, 8));
	REFUSED(NOT_NOW, PREVIEW(OWNER, TOKEN, 4, 2, text, 2, &preview, units, 8));
	/* Half a character is no text, and three places do not hold four units. */
	const uint16_t half = 0xD83D;
	REFUSED(NOT_NOW, PREVIEW(OWNER, TOKEN, 3, 2, &half, 1, &preview, units, 8));
	REFUSED(INVALID, PREVIEW(OWNER, TOKEN, 3, 2, text, 2, &preview, units, 3));
	CHECK(preview.owner == 0xAAAAAAAAAAAAAAAAull && units[0].kind == 0);
	NEVER_OVER_THE_STATE(INVALID, ErgoptiNav_TerminalOutputPreview, sizeof(preview),
		PREVIEW(OWNER, TOKEN, 3, 2, text, 2, out, units, 8));
	NEVER_OVER_THE_STATE(INVALID, ErgoptiOutput_Unit, 80, PREVIEW(OWNER, TOKEN, 3, 2, text, 2, &preview, out, 8));
	REFUSED(OK, PREVIEW(OWNER, TOKEN, 3, 2, AB, 2, &preview, units, 4));
	CHECK(preview.owner == OWNER && preview.token == TOKEN && preview.sequence == 3 && preview.plan_id == 1);
	CHECK(preview.unit_count == 4 && preview.reserved == 0 && preview.planner_status == ERGOPTI_OUTPUT_DIAGNOSTIC);
	CHECK(preview.dispatchable == 0 && preview.reserved_tail[0] == 0 && preview.reserved_tail[2] == 0);
	CHECK(units[0].utf16 == 'a' && !units[0].key_up && units[1].utf16 == 'a' && units[1].key_up);
	CHECK(units[2].utf16 == 'b' && units[3].utf16 == 'b' && units[3].key_up && units[4].kind == 0);
	/* The longest text, its count alone, and no text at all. */
	REFUSED(OK, PREVIEW(OWNER, TOKEN, 3, 2, text, 1024, &preview, units, 2048));
	CHECK(preview.unit_count == 2048 && units[2047].utf16 == 'x');
	REFUSED(OK, PREVIEW(OWNER, TOKEN, 3, 2, text, 3, &preview, NULL, 0));
	CHECK(preview.unit_count == 6);
	REFUSED(OK, PREVIEW(OWNER, TOKEN, 3, 2, NULL, 0, &preview, NULL, 0));
	CHECK(preview.unit_count == 0);
	/* Behind a dead key, the count begins after it. */
	g_nav_state.terminal_prefix_queued = 2;
	g_nav_state.terminal_queued = 2;
	REFUSED(OK, PREVIEW(OWNER, TOKEN, 3, 0, AB, 2, &preview, units, 4));
	CHECK(preview.sequence == 3 && preview.unit_count == 4);
	REFUSED(NOT_FOUND, PREVIEW(OWNER, TOKEN, 3, 2, AB, 2, &preview, units, 4));
	CHECK(ErgoptiNav_AbortTerminalCapture(TOKEN) == OK);
	finish();
}

static void a_text_planned(void)
{
	typing();
	press(LETTER);
	static _Alignas(16) unsigned char room[64];
	static uint16_t text[1025];
	for (size_t index = 0; index < COUNT(text); ++index) text[index] = 'x';
	ErgoptiOutput_Key output = {5, 5, 5};
#define PLAN(owner, token, sequence, text, length, out) ErgoptiNav_PlanTerminalOutput(owner, token, sequence, text, length, out)
	REFUSED(INVALID, PLAN(0, TOKEN, 1, AB, 2, &output));
	REFUSED(INVALID, PLAN(OWNER, 0, 1, AB, 2, &output));
	REFUSED(INVALID, PLAN(OWNER, TOKEN, 0, AB, 2, &output));
	REFUSED(INVALID, PLAN(OWNER, TOKEN, 1, AB, 2, NULL));
	REFUSED(INVALID, PLAN(OWNER, TOKEN, 1, NULL, 2, &output));
	REFUSED(INVALID, PLAN(OWNER, TOKEN, 1, text, 1025, &output));
	NEVER_OVER_THE_STATE(INVALID, ErgoptiOutput_Key, sizeof(output), PLAN(OWNER, TOKEN, 1, AB, 2, out));
	/* The last letter of the text lies where the answer goes. */
	ErgoptiOutput_Key *inside = (ErgoptiOutput_Key *)(void *)(room + 16);
	REFUSED(INVALID, PLAN(OWNER, TOKEN, 1, (const uint16_t *)(void *)(room + 10), 4, inside));
	REFUSED(NOT_YOURS, PLAN(NOBODY, TOKEN, 1, AB, 2, &output));
	REFUSED(NOT_YOURS, PLAN(OWNER, TOKEN + 1, 1, AB, 2, &output));
	REFUSED(NOT_NOW, PLAN(OWNER, TOKEN, 2, AB, 2, &output));
	g_nav_state.terminal_release_active = 1;
	REFUSED(BUSY, PLAN(OWNER, TOKEN, 1, AB, 2, &output));
	g_nav_state.terminal_release_active = 0;
	g_nav_state.terminal_output_test_admitted = 0;
	REFUSED(NOT_NOW, PLAN(OWNER, TOKEN, 1, AB, 2, &output));
	g_nav_state.terminal_output_test_admitted = 1;
	g_nav_state.terminal_phase = ERGOPTI_NAV_TERMINAL_RELEASE_PENDING;
	REFUSED(NOT_NOW, PLAN(OWNER, TOKEN, 1, AB, 2, &output));
	g_nav_state.terminal_phase = ERGOPTI_NAV_TERMINAL_CAPTURING;
	g_nav_state.terminal_queued = 0;
	REFUSED(NOT_NOW, PLAN(OWNER, TOKEN, 1, AB, 2, &output));
	g_nav_state.terminal_queued = 2;
	/* A letter behind a dead key belongs to it. */
	g_nav_state.terminal_prefix_queued = 1;
	g_nav_state.terminal_queued = 1;
	g_nav_state.terminal_events[1] = g_nav_state.terminal_events[0];
	REFUSED(NOT_NOW, PLAN(OWNER, TOKEN, 1, AB, 2, &output));
	g_nav_state.terminal_prefix_queued = 0;
	/* Half a character is no text; a damaged plan is not begun over. */
	const uint16_t half = 0xD83D;
	REFUSED(INVALID, PLAN(OWNER, TOKEN, 1, &half, 1, &output));
	g_nav_state.terminal_output.owner = NOBODY;
	REFUSED(INVALID, PLAN(OWNER, TOKEN, 1, AB, 2, &output));
	g_nav_state.terminal_output.owner = 0;
	CHECK(output.token == 5 && output.plan_id == 5);

	/* A text that ends just before the answer, then the longest one. */
	ACCEPTED(PLAN(OWNER, TOKEN, 1, (const uint16_t *)(void *)(room + 8), 4, inside),
		memcpy(&state->terminal_output, &g_nav_state.terminal_output, sizeof(state->terminal_output)));
	CHECK(inside->token == TOKEN && inside->sequence == 1 && inside->plan_id == 1);
	const ErgoptiOutput_State *plan = &g_nav_state.terminal_output;
	CHECK(plan->active && plan->dispatchable && plan->owner == OWNER && plan->count == 8 && plan->key.plan_id == 1);
	REFUSED(BUSY, PLAN(OWNER, TOKEN, 1, AB, 2, &output));
	CHECK(ErgoptiNav_CancelTerminalOutput(OWNER, inside) == OK && g_depth == 0);
	g_nav_state.terminal_events[0].sequence = 3;
	REFUSED(OK, (planned(3, text, 1024), g_before.terminal_output = g_nav_state.terminal_output, OK));
	CHECK(plan->count == 2048 && plan->key.plan_id == 2);
	finish();
}

/* A plan answers for the key it was made for, and no other. */
static void only_its_own_key(void)
{
	typing();
	press(LETTER);
	const ErgoptiOutput_Key output = planned(1, AB, 2);
	static NavState changed;
#define FACT(what, ...) do { \
	ROW("%s", what); \
	memcpy(&changed, &g_nav_state, sizeof(changed)); \
	__VA_ARGS__; \
	} while (0)
#define ANSWERS(answer) CHECK(NavCheckTerminalOutputLocked(&changed, OWNER, &output) == (answer))
	FACT("its key"); ANSWERS(OK);
	FACT("another owner of the routes", changed.terminal_routes.owner = NOBODY); ANSWERS(NOT_YOURS);
	FACT("another token", changed.terminal_token = TOKEN + 1); ANSWERS(NOT_YOURS);
	FACT("a release under way", changed.terminal_release_active = 1); ANSWERS(BUSY);
	FACT("no plan", changed.terminal_output.active = 0); ANSWERS(NOT_NOW);
	FACT("no key", changed.terminal_queued = 0); ANSWERS(NOT_NOW);
	FACT("another owner of the plan", changed.terminal_output.owner = NOBODY); ANSWERS(NOT_NOW);
	FACT("a plan of another token", changed.terminal_output.key.token = 1); ANSWERS(NOT_NOW);
	FACT("a plan of another key", changed.terminal_output.key.sequence = 2); ANSWERS(NOT_NOW);
	FACT("another plan", changed.terminal_output.key.plan_id = 2); ANSWERS(NOT_NOW);
	FACT("another key first", changed.terminal_events[0].sequence = 2); ANSWERS(NOT_NOW);
	FACT("another route", changed.terminal_events[0].route.route.recipe_id = 1); ANSWERS(NOT_NOW);
	FACT("a key behind a dead key", changed.terminal_prefix_queued = 1;
		changed.terminal_events[1] = changed.terminal_events[0]; changed.terminal_events[0].sequence = 9;
		changed.terminal_events[0].route.route.recipe_id = 1); ANSWERS(OK);

	/* Each call of a plan asks it first. */
	ErgoptiOutput_Key other = output;
	other.plan_id = 9;
	ErgoptiOutput_Unit units[4];
	ErgoptiOutput_Win32Input inputs[4];
	uint32_t count = 5;
	uint64_t attempt = 5;
	const ErgoptiOutput_Key *keys[] = {&other, NULL};
	for (size_t index = 0; index < 2; ++index) {
		const int32_t answer = index == 0 ? NOT_NOW : INVALID;
		ROW("%zu", index);
		REFUSED(answer, ErgoptiNav_BeginTerminalOutputAttempt(OWNER, keys[index], units, 4, &count, &attempt));
		REFUSED(answer, ErgoptiNav_SerializeTerminalOutputAttempt(OWNER, keys[index], 1, inputs, 4, &count));
		REFUSED(answer, ErgoptiNav_AcknowledgeTerminalOutput(OWNER, keys[index], 1, 1));
		REFUSED(answer, ErgoptiNav_ConsumeTerminalOutput(OWNER, keys[index]));
		REFUSED(answer, ErgoptiNav_CancelTerminalOutput(OWNER, keys[index]));
	}
	REFUSED(INVALID, ErgoptiNav_BeginTerminalOutputAttempt(0, &output, units, 4, &count, &attempt));
	REFUSED(INVALID, ErgoptiNav_BeginTerminalOutputAttempt(OWNER, &output, NULL, 4, &count, &attempt));
	REFUSED(INVALID, ErgoptiNav_BeginTerminalOutputAttempt(OWNER, &output, units, 4, NULL, &attempt));
	REFUSED(INVALID, ErgoptiNav_BeginTerminalOutputAttempt(OWNER, &output, units, 4, &count, NULL));
	REFUSED(INVALID, ErgoptiNav_SerializeTerminalOutputAttempt(0, &output, 1, inputs, 4, &count));
	REFUSED(INVALID, ErgoptiNav_SerializeTerminalOutputAttempt(OWNER, &output, 0, inputs, 4, &count));
	REFUSED(INVALID, ErgoptiNav_SerializeTerminalOutputAttempt(OWNER, &output, 1, NULL, 4, &count));
	REFUSED(INVALID, ErgoptiNav_SerializeTerminalOutputAttempt(OWNER, &output, 1, inputs, 4, NULL));
	REFUSED(INVALID, ErgoptiNav_AcknowledgeTerminalOutput(0, &output, 1, 1));
	REFUSED(INVALID, ErgoptiNav_AcknowledgeTerminalOutput(OWNER, &output, 0, 1));
	REFUSED(INVALID, ErgoptiNav_ConsumeTerminalOutput(0, &output));
	REFUSED(INVALID, ErgoptiNav_CancelTerminalOutput(0, &output));
	CHECK(count == 5 && attempt == 5);
	finish();
}

/* The answers of an attempt, laid each over another, over the key, or side by side. */
static void the_places_of_an_attempt(void)
{
	typing();
	press(LETTER);
	const ErgoptiOutput_Key output = planned(1, AB, 2);
	static _Alignas(16) unsigned char room[256];
	static ErgoptiOutput_Unit most[2049];
	uint32_t apart = 5;
	uint64_t attempt_apart = 5;
	/* Four units of ten bytes, a count of four, a number and a key of 8 and 24. */
	const struct { const char *what; size_t units, count, attempt, key; bool admitted; } rows[] = {
		{"the last unit over the key", 26, 128, 136, 64, false},
		{"the key over the first unit", 86, 128, 136, 64, false},
		{"the count over the key", 128, 84, 192, 64, false},
		{"the number over the key", 128, 192, 80, 64, false},
		{"the last unit over the count", 26, 64, 136, 192, false},
		{"the last unit over the number", 26, 136, 64, 192, false},
		{"the count over the number", 128, 68, 64, 192, false},
		{"all side by side", 24, 64, 72, 80, true}
	};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		memset(room, 0xAA, sizeof(room));
		ErgoptiOutput_Key *key = (void *)(room + rows[index].key);
		*key = output;
		unsigned char before[sizeof(room)];
		memcpy(before, room, sizeof(room));
		uint32_t *count = (void *)(room + rows[index].count);
		uint64_t *attempt = (void *)(room + rows[index].attempt);
		if (!rows[index].admitted) {
			REFUSED(INVALID, ErgoptiNav_BeginTerminalOutputAttempt(OWNER, key, (void *)(room + rows[index].units), 4, count, attempt));
			CHECK(memcmp(room, before, sizeof(room)) == 0);
			continue;
		}
		g_nav_state.terminal_release_active = 1;
		REFUSED(BUSY, ErgoptiNav_BeginTerminalOutputAttempt(OWNER, key, (void *)(room + rows[index].units), 4, count, attempt));
		g_nav_state.terminal_release_active = 0;
		CHECK(memcmp(room, before, sizeof(room)) == 0);
		ACCEPTED(ErgoptiNav_BeginTerminalOutputAttempt(OWNER, key, (void *)(room + rows[index].units), 4, count, attempt),
			state->terminal_output.attempting = 1;
			state->terminal_output.attempt_count = 4;
			state->terminal_output.attempt_id = state->terminal_output.next_attempt_id = 1);
		const ErgoptiOutput_Unit *units = (void *)(room + rows[index].units);
		CHECK(*count == 4 && *attempt == 1 && units[0].utf16 == 'a' && units[3].utf16 == 'b' && units[3].key_up == 1);
	}
	REFUSED(BUSY, ErgoptiNav_BeginTerminalOutputAttempt(OWNER, &output, most, 4, &apart, &attempt_apart));
	/* The same text as Windows takes it. */
	ErgoptiOutput_Win32Input inputs[4], kept[4];
	memset(inputs, 0xAA, sizeof(inputs));
	memcpy(kept, inputs, sizeof(kept));
	static ErgoptiOutput_Win32Input many[2049];
	REFUSED(INVALID, ErgoptiNav_SerializeTerminalOutputAttempt(OWNER, &output, 1, many, 2049, &apart));
	REFUSED(INVALID, ErgoptiNav_SerializeTerminalOutputAttempt(OWNER, &output, 1, inputs, 3, &apart));
	REFUSED(NOT_NOW, ErgoptiNav_SerializeTerminalOutputAttempt(OWNER, &output, 2, inputs, 4, &apart));
	NEVER_OVER_THE_STATE(INVALID, ErgoptiOutput_Win32Input, 160,
		ErgoptiNav_SerializeTerminalOutputAttempt(OWNER, &output, 1, out, 4, &apart));
	NEVER_OVER_THE_STATE(INVALID, uint32_t, 4, ErgoptiNav_SerializeTerminalOutputAttempt(OWNER, &output, 1, inputs, 4, out));
	g_nav_state.terminal_release_active = 1;
	REFUSED(BUSY, ErgoptiNav_SerializeTerminalOutputAttempt(OWNER, &output, 1, inputs, 4, &apart));
	REFUSED(BUSY, ErgoptiNav_AcknowledgeTerminalOutput(OWNER, &output, 1, 1));
	g_nav_state.terminal_release_active = 0;
	CHECK(apart == 5 && memcmp(inputs, kept, sizeof(kept)) == 0);
	REFUSED(OK, ErgoptiNav_SerializeTerminalOutputAttempt(OWNER, &output, 1, inputs, 4, &apart));
	CHECK(apart == 4 && inputs[0].type == 1 && inputs[0].scan == 'a' && inputs[3].scan == 'b' && inputs[3].flags == 6);
	REFUSED(OK, ErgoptiNav_SerializeTerminalOutputAttempt(OWNER, &output, 1, many, 2048, &apart));

	/* Windows took one unit: three are left, and so is the key. */
	REFUSED(INVALID, ErgoptiNav_AcknowledgeTerminalOutput(OWNER, &output, 1, 5));
	REFUSED(NOT_NOW, ErgoptiNav_AcknowledgeTerminalOutput(OWNER, &output, 2, 1));
	ACCEPTED(ErgoptiNav_AcknowledgeTerminalOutput(OWNER, &output, 1, 1),
		state->terminal_output.attempting = 0;
		state->terminal_output.attempt_count = 0;
		state->terminal_output.accepted = 1);
	REFUSED(BUSY, ErgoptiNav_ConsumeTerminalOutput(OWNER, &output));
	REFUSED(BUSY, ErgoptiNav_CancelTerminalOutput(OWNER, &output));
	NEVER_OVER_THE_STATE(INVALID, ErgoptiOutput_Unit, 40,
		ErgoptiNav_BeginTerminalOutputAttempt(OWNER, &output, out, 4, &apart, &attempt_apart));
	NEVER_OVER_THE_STATE(INVALID, uint32_t, 4,
		ErgoptiNav_BeginTerminalOutputAttempt(OWNER, &output, most, 4, out, &attempt_apart));
	NEVER_OVER_THE_STATE(INVALID, uint64_t, 8,
		ErgoptiNav_BeginTerminalOutputAttempt(OWNER, &output, most, 4, &apart, out));
	REFUSED(INVALID, ErgoptiNav_BeginTerminalOutputAttempt(OWNER, &output, most, 2049, &apart, &attempt_apart));
	REFUSED(INVALID, ErgoptiNav_BeginTerminalOutputAttempt(OWNER, &output, most, 2, &apart, &attempt_apart));
	CHECK(ErgoptiNav_BeginTerminalOutputAttempt(OWNER, &output, most, 2048, &apart, &attempt_apart) == OK);
	CHECK(apart == 3 && attempt_apart == 2 && most[0].key_up == 1 && g_depth == 0);
	finish();
}

/* A letter replaced: its press goes, and its release is settled without being typed. */
static void a_letter_replaced(void)
{
	typing();
	const uint16_t keys[] = {LETTER, DIGIT};
	uint64_t sequence = 1;
	for (size_t index = 0; index < COUNT(keys); ++index) {
		ROW("%zu", index);
		const uint32_t gone = 3 * (uint32_t)index;
		press(keys[index]);
		key(SHIFT, false);
		const ErgoptiOutput_Key output = planned(sequence, AB, 1);
		REFUSED(BUSY, ErgoptiNav_ConsumeTerminalOutput(OWNER, &output));
		written(&output, 2);
		g_nav_state.terminal_release_active = 1;
		REFUSED(BUSY, ErgoptiNav_ConsumeTerminalOutput(OWNER, &output));
		g_nav_state.terminal_release_active = 0;
		CHECK(ErgoptiNav_ConsumeTerminalOutput(OWNER, &output) == OK && g_depth == 0);
		queue_is(0, 2, gone + 1);
		CHECK(g_nav_state.terminal_events[0].sequence == sequence + 1 && g_nav_state.terminal_events[0].output_settled);
		CHECK(!g_nav_state.terminal_events[1].output_settled && g_nav_state.terminal_events[2].sequence == 0);
		replaced(sequence + 1, NULL, 0);
		queue_is(0, 1, gone + 2);
		/* A Shift is typed as it is, and its release stays its own. */
		key(SHIFT, true);
		ErgoptiOutput_Unit units[1];
		uint32_t count;
		uint64_t attempt;
		const ErgoptiOutput_Key shift = planned(sequence + 2, NULL, 0);
		CHECK(ErgoptiNav_BeginTerminalOutputAttempt(OWNER, &shift, units, 1, &count, &attempt) == OK && units[0].scan == SHIFT);
		CHECK(ErgoptiNav_AcknowledgeTerminalOutput(OWNER, &shift, attempt, 1) == OK);
		CHECK(ErgoptiNav_ConsumeTerminalOutput(OWNER, &shift) == OK);
		queue_is(0, 1, gone + 3);
		CHECK(!g_nav_state.terminal_events[0].output_settled);
		const ErgoptiOutput_Key shift_up = planned(sequence + 3, NULL, 0);
		CHECK(ErgoptiNav_BeginTerminalOutputAttempt(OWNER, &shift_up, units, 1, &count, &attempt) == OK && units[0].key_up);
		CHECK(ErgoptiNav_AcknowledgeTerminalOutput(OWNER, &shift_up, attempt, 1) == OK);
		CHECK(ErgoptiNav_ConsumeTerminalOutput(OWNER, &shift_up) == OK);
		queue_is(0, 0, gone + 4);
		g_nav_state.terminal_replayed = gone + 3;
		sequence += 4;
	}
	/* Held down, its release is still owed when it comes. */
	key(LETTER, false);
	replaced(sequence, AB, 1);
	CHECK(NavHasTransformedTerminalHoldLocked(&g_nav_state));
	key(LETTER, true);
	CHECK(g_nav_state.terminal_events[0].output_settled);
	replaced(sequence + 1, NULL, 0);
	CHECK(!NavHasTransformedTerminalHoldLocked(&g_nav_state) && g_nav_state.terminal_queued == 0);
	finish();
}

/* A letter released out of its text, after its press was typed raw, is no replaced key. */
static void a_release_is_not_a_press(void)
{
	typing();
	press(LETTER);
	key(LETTER, false);
	/* The first press goes back raw; its release is planned as empty. */
	NavConsumeTerminalOutputHeadLocked(&g_nav_state);
	const ErgoptiOutput_Key output = planned(2, NULL, 0);
	g_nav_state.terminal_events[1].down_sequence = g_nav_state.terminal_events[0].down_sequence;
	CHECK(ErgoptiNav_ConsumeTerminalOutput(OWNER, &output) == OK);
	CHECK(g_nav_state.terminal_queued == 1 && !g_nav_state.terminal_events[0].output_settled);
	CHECK(!NavHasTransformedTerminalHoldLocked(&g_nav_state));
	finish();
}

/* Dead keys wait for the letter they change: then all of them go at once. */
static void a_dead_key_and_its_letter(void)
{
	typing();
	press(DEAD);
	press(CHAINED);
	press(COMPOSED);
	/* Each stays, in case the text is given up. */
	replaced(1, NULL, 0);
	queue_is(1, 5, 0);
	replaced(2, NULL, 0);
	queue_is(2, 4, 0);
	replaced(3, NULL, 0);
	queue_is(3, 3, 0);
	replaced(4, NULL, 0);
	queue_is(4, 2, 0);
	CHECK(g_nav_state.terminal_events[0].sequence == 1 && !g_nav_state.terminal_events[0].output_settled);
	replaced(5, AB, 1);
	queue_is(0, 1, 5);
	/* Its own release is settled; those of the dead keys went with them. */
	CHECK(g_nav_state.terminal_events[0].sequence == 6 && g_nav_state.terminal_events[0].output_settled);
	CHECK(g_nav_state.terminal_events[1].sequence == 0);
	replaced(6, NULL, 0);
	queue_is(0, 0, 6);
	CHECK(ErgoptiNav_CommitTerminalCapture(TOKEN) == OK && g_typed_count == 0);

	/* Released after the letter, the dead key owes its release and nothing else. */
	CHECK(ErgoptiNav_BeginTerminalCapture(TOKEN) == OK);
	key(DEAD, false);
	key(COMPOSED, false);
	key(DEAD, true);
	key(COMPOSED, true);
	replaced(7, NULL, 0);
	queue_is(1, 3, 0);
	replaced(8, AB, 1);
	queue_is(0, 2, 2);
	CHECK(g_nav_state.terminal_events[0].output_settled && g_nav_state.terminal_events[1].output_settled);
	replaced(9, NULL, 0);
	replaced(10, NULL, 0);
	queue_is(0, 0, 4);

	/* Given up, the dead key and what follows are typed as they were. */
	press(DEAD);
	replaced(11, NULL, 0);
	queue_is(1, 1, 4);
	CHECK(ErgoptiNav_AbortTerminalCapture(TOKEN) == OK);
	CHECK(g_typed_count == 1 && g_typed[0].count == 2 && g_typed[0].inputs[0].ki.wScan == DEAD);
	finish();
}

/* The keys around a chain are not of it: a new dead key begins its own, a letter keeps its text. */
static void a_chain_and_its_neighbors(void)
{
	typing();
	press(DEAD);
	key(COMPOSED, false);
	key(DEAD, false);
	key(COMPOSED, true);
	replaced(1, NULL, 0);
	replaced(2, NULL, 0);
	replaced(3, AB, 1);
	queue_is(0, 2, 3);
	/* The next dead key is still to be written, though the text before it is done. */
	CHECK(!g_nav_state.terminal_events[0].output_settled && g_nav_state.terminal_events[1].output_settled);
	replaced(4, NULL, 0);
	queue_is(1, 1, 3);
	/* The release of a replaced key ends there: the new chain does not keep it. */
	replaced(5, NULL, 0);
	queue_is(1, 0, 4);
	CHECK(g_nav_state.terminal_events[0].sequence == 4);
	finish();
}

/* A letter leaves alone, whatever a dead key keeps before it. */
static void a_letter_leaves_alone(void)
{
	typing();
	press(LETTER);
	const ErgoptiOutput_Key output = planned(1, AB, 1);
	written(&output, 2);
	g_nav_state.terminal_events[2] = g_nav_state.terminal_events[1];
	g_nav_state.terminal_events[1] = g_nav_state.terminal_events[0];
	g_nav_state.terminal_events[0] = (NavTerminalKeyEdge){.vk = 0x99, .sequence = 90, .down_sequence = 90};
	g_nav_state.terminal_prefix_queued = 1;
	CHECK(ErgoptiNav_ConsumeTerminalOutput(OWNER, &output) == OK);
	queue_is(1, 1, 1);
	CHECK(g_nav_state.terminal_events[0].sequence == 90 && !g_nav_state.terminal_events[0].output_settled);
	CHECK(g_nav_state.terminal_events[1].sequence == 2 && g_nav_state.terminal_events[1].output_settled);
	finish();
}

/* A dead key writes nothing: a plan that says otherwise ends nothing. */
static void a_dead_key_that_writes(void)
{
	typing();
	press(DEAD);
	const ErgoptiOutput_Key output = planned(1, NULL, 0);
	g_nav_state.terminal_output.count = g_nav_state.terminal_output.accepted = 1;
	REFUSED(NOT_NOW, ErgoptiNav_ConsumeTerminalOutput(OWNER, &output));
	g_nav_state.terminal_output.count = g_nav_state.terminal_output.accepted = 0;
	CHECK(ErgoptiNav_ConsumeTerminalOutput(OWNER, &output) == OK);
	finish();
}

static void a_text_given_up(void)
{
	typing();
	press(LETTER);
	const ErgoptiOutput_Key output = planned(1, AB, 2);
	g_nav_state.terminal_release_active = 1;
	REFUSED(BUSY, ErgoptiNav_CancelTerminalOutput(OWNER, &output));
	g_nav_state.terminal_release_active = 0;
	ACCEPTED(ErgoptiNav_CancelTerminalOutput(OWNER, &output), state->terminal_output.active = 0);
	REFUSED(NOT_NOW, ErgoptiNav_CancelTerminalOutput(OWNER, &output));
	/* The key is there still, and is typed as it was. */
	CHECK(ErgoptiNav_AbortTerminalCapture(TOKEN) == OK && g_typed[0].count == 2);
	finish();
}

/* ============================= */
/* ======= 13/ The Queue ======= */
/* ============================= */

/* Three keys, the first of them kept by a dead key. */
static NavState *three_keys(void)
{
	static NavState state;
	memset(&state, 0, sizeof(state));
	for (uint32_t index = 0; index < 3; ++index) state.terminal_events[index].sequence = index + 1;
	state.terminal_prefix_queued = 1;
	state.terminal_queued = 2;
	return &state;
}
static void queue_of(const NavState *state, uint32_t prefix, uint32_t queued, uint64_t first, uint64_t second, uint64_t third)
{
	CHECK(state->terminal_prefix_queued == prefix && state->terminal_queued == queued);
	CHECK(state->terminal_events[0].sequence == first && state->terminal_events[1].sequence == second);
	CHECK(state->terminal_events[2].sequence == third && state->terminal_events[3].sequence == 0);
}
static void keys_leave_the_queue(void)
{
	NavState *state = three_keys();
	NavConsumeTerminalReplayLocked(state, 0);
	queue_of(state, 1, 2, 1, 2, 3);
	NavConsumeTerminalReplayLocked(state, 1);
	queue_of(state, 0, 2, 2, 3, 0);
	state = three_keys();
	NavConsumeTerminalReplayLocked(state, 2);
	queue_of(state, 0, 1, 3, 0, 0);
	/* Once it is empty, nothing of an older key stays anywhere in the room. */
	state = three_keys();
	state->terminal_events[8191].sequence = 9;
	NavConsumeTerminalReplayLocked(state, 3);
	queue_of(state, 0, 0, 0, 0, 0);
	CHECK(state->terminal_events[8191].sequence == 0);
	/* A full room moves up by one, to its last key. */
	for (uint32_t index = 0; index < 8192; ++index) state->terminal_events[index].sequence = index + 1;
	state->terminal_queued = 8192;
	NavConsumeTerminalReplayLocked(state, 1);
	CHECK(state->terminal_queued == 8191 && state->terminal_events[0].sequence == 2);
	CHECK(state->terminal_events[8190].sequence == 8192 && state->terminal_events[8191].sequence == 0);
	state = three_keys();
	NavConsumeTerminalReplayLocked(state, 4);
	queue_of(state, 0, 0, 0, 0, 0);
	/* The one to settle is the first after the dead key. */
	state = three_keys();
	NavConsumeTerminalOutputHeadLocked(state);
	queue_of(state, 1, 1, 1, 3, 0);
	NavConsumeTerminalOutputHeadLocked(state);
	queue_of(state, 1, 0, 1, 0, 0);
}

/* ============================== */
/* ======= 14/ Small Rules ======= */
/* ============================== */

static void two_spans(void)
{
	const struct { const char *what; uintptr_t a; size_t an; uintptr_t b; size_t bn; bool overlap; } rows[] = {
		{"apart", 100, 10, 200, 10, false},
		{"side by side", 100, 10, 110, 10, false},
		{"the other way", 110, 10, 100, 10, false},
		{"by one byte", 100, 11, 110, 10, true},
		{"by one byte, the other way", 110, 10, 100, 11, true},
		{"one inside", 100, 100, 150, 1, true},
		{"an empty one inside", 100, 100, 150, 0, false},
		{"around an empty one", 150, 0, 100, 100, false},
		{"up to the last address", UINTPTR_MAX - 10, 10, 100, 10, false},
		{"past the last address", UINTPTR_MAX - 10, 11, 100, 10, true},
		{"the second past it", 100, 10, UINTPTR_MAX - 10, 11, true},
		{"the second up to it", 100, 10, UINTPTR_MAX - 10, 10, false},
		{"an empty one past nothing", 100, 0, UINTPTR_MAX - 10, 11, true}
	};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		CHECK(NavTerminalOutputRangesOverlap((void *)rows[index].a, rows[index].an, (void *)rows[index].b, rows[index].bn)
			== rows[index].overlap);
	}
}

/* Each answer of a plan, in the words of the owner. */
static void the_words_of_a_plan(void)
{
	const struct { int32_t plan, owner; } rows[] = {
		{ERGOPTI_OUTPUT_OK, OK}, {ERGOPTI_OUTPUT_DIAGNOSTIC, NOT_NOW}, {ERGOPTI_OUTPUT_INVALID, INVALID},
		{ERGOPTI_OUTPUT_NOT_INITIALIZED, NOT_NOW}, {ERGOPTI_OUTPUT_ALREADY_INITIALIZED, NOT_NOW},
		{ERGOPTI_OUTPUT_WRONG_OWNER, NOT_YOURS}, {ERGOPTI_OUTPUT_BUSY, BUSY}, {ERGOPTI_OUTPUT_STALE, NOT_NOW},
		{ERGOPTI_OUTPUT_CAPACITY, INVALID}, {ERGOPTI_OUTPUT_DEBT, BUSY}
	};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%d", (int)rows[index].plan);
		CHECK(NavTerminalOutputStatus(rows[index].plan) == rows[index].owner);
	}
}

static const CCase tests[] = {
		{"no call without its lock", no_call_without_its_lock},
		{"a plan prepared then used", a_plan_prepared_then_used},
		{"other predictions", other_predictions},
		{"a prediction taken", a_prediction_taken},
		{"another order of profiles", another_order_of_profiles},
		{"the oldest receipt first", the_oldest_receipt_first},
		{"what is no receipt", what_is_no_receipt},
		{"a receipt painted", a_receipt_painted},
		{"whether it may stop", whether_it_may_stop},
		{"the figures of the hook", the_figures_of_the_hook},
		{"a key asked for", a_key_asked_for},
		{"a key tried without a hook", a_key_tried_without_a_hook},
		{"the routes of a layout", the_routes_of_a_layout},
		{"the recipes still held", the_recipes_still_held},
		{"a capture begins", a_capture_begins},
		{"what a capture holds", what_a_capture_holds},
		{"a key given back", a_key_given_back},
		{"many keys given back", many_keys_given_back},
		{"keys Windows refuses", keys_windows_refuses},
		{"only the keys already read", only_the_keys_already_read},
		{"a key already replaced", a_key_already_replaced},
		{"a Shift still held", a_shift_still_held},
		{"what happens while it types", what_happens_while_it_types},
		{"nothing is given back", nothing_is_given_back},
		{"a text shown before", a_text_shown_before},
		{"a text planned", a_text_planned},
		{"only its own key", only_its_own_key},
		{"the places of an attempt", the_places_of_an_attempt},
		{"a letter replaced", a_letter_replaced},
		{"a release is not a press", a_release_is_not_a_press},
		{"a dead key and its letter", a_dead_key_and_its_letter},
		{"a chain and its neighbors", a_chain_and_its_neighbors},
		{"a letter leaves alone", a_letter_leaves_alone},
		{"a dead key that writes", a_dead_key_that_writes},
		{"a text given up", a_text_given_up},
		{"keys leave the queue", keys_leave_the_queue},
		{"two spans", two_spans},
		{"the words of a plan", the_words_of_a_plan}
	};
RUN_CASES(tests)
