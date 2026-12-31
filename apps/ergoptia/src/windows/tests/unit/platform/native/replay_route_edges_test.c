// apps/ergoptia/src/windows/tests/unit/platform/native/replay_route_edges_test.c
/*
 * MODULE: Edges of the Replay Routes
 * DESCRIPTION:
 * A captured key goes out again through one route. The vectors beside the source
 * follow whole typings; these cases stand at every limit: which declaration,
 * event, owner or buffer is refused, with which answer, and that a refusal
 * changes nothing, since a route half registered would type another key.
 */
#include "c_cases.h"
#include "replay_route_core.h"
#include <stdbool.h>

enum { OWNER = 700, LAYOUT = 81 };
#define COUNT(table) (sizeof(table) / sizeof(table[0]))

/* The routes live in storage the core asks for: a test can refuse it and counts it. */
static int g_allocated;
static bool g_no_memory;
void *ErgoptiReplay_TestAllocate(size_t bytes)
{
	if (g_no_memory) return NULL;
	++g_allocated;
	return malloc(bytes);
}
void ErgoptiReplay_TestRelease(void *storage)
{
	if (storage != NULL) --g_allocated;
	free(storage);
}

static const ErgoptiReplay_Route CHARACTER = {.recipe_id = 1, .route_id = 1, .code = 0x1E,
	.axis = ERGOPTI_REPLAY_SCAN, .kind = ERGOPTI_REPLAY_CHARACTER, .target_scan = 0x30};
static const ErgoptiReplay_Route MODIFIER = {.recipe_id = 2, .route_id = 2, .code = 0xA0,
	.axis = ERGOPTI_REPLAY_VK, .kind = ERGOPTI_REPLAY_MODIFIER, .target_vk = 0xA0, .effective_modifiers_lr = 0x10};
static const ErgoptiReplay_Route PREFIX = {.recipe_id = 3, .route_id = 3, .code = 0x138,
	.axis = ERGOPTI_REPLAY_SCAN, .kind = ERGOPTI_REPLAY_PREFIX, .target_scan = 0x138, .prefix_bit = 1};
static const ErgoptiReplay_Route DEAD_KEY = {.recipe_id = 4, .route_id = 4, .code = 0x29,
	.axis = ERGOPTI_REPLAY_SCAN, .kind = ERGOPTI_REPLAY_DEAD_KEY, .target_scan = 0x1A, .next_dead_key_id = 7};
static const ErgoptiReplay_Route DIRECT_DIGIT = {.recipe_id = 5, .route_id = 5, .code = 0x02,
	.axis = ERGOPTI_REPLAY_SCAN, .kind = ERGOPTI_REPLAY_DIRECT_DIGIT};

static ErgoptiReplay_State *fresh(void)
{
	ErgoptiReplay_State *state = calloc(1, sizeof(*state));
	CHECK(state != NULL && ErgoptiReplay_Initialize(state, OWNER) == ERGOPTI_REPLAY_OK);
	return state;
}

static ErgoptiReplay_State *with_routes(const ErgoptiReplay_Route *routes, uint32_t count)
{
	ErgoptiReplay_State *state = fresh();
	CHECK(ErgoptiReplay_Register(state, OWNER, 1, LAYOUT, routes, count) == ERGOPTI_REPLAY_OK);
	return state;
}

static void finish(ErgoptiReplay_State *state)
{
	CHECK(ErgoptiReplay_Dispose(state, OWNER) == ERGOPTI_REPLAY_OK);
	static const ErgoptiReplay_State empty;
	CHECK(memcmp(state, &empty, sizeof(empty)) == 0);
	free(state);
	CHECK(g_allocated == 0);
}

/* ============================== */
/* ======= 1/ Declarations ======= */
/* ============================== */

/* One route changed in one field, and whether it may be registered. */
typedef struct Declaration {
	const char *what;
	ErgoptiReplay_Route route;
	bool admitted;
} Declaration;
#define WITH(base, ...) ({ ErgoptiReplay_Route changed = base; __VA_ARGS__; changed; })

static void registered(const char *what, ErgoptiReplay_Route route, bool admitted)
{
	ROW("%s", what);
	ErgoptiReplay_State *state = fresh();
	ErgoptiReplay_State before = *state;
	int32_t answer = ErgoptiReplay_Register(state, OWNER, 1, LAYOUT, &route, 1);
	CHECK(answer == (admitted ? ERGOPTI_REPLAY_OK : ERGOPTI_REPLAY_INVALID_REGISTRATION));
	if (!admitted) CHECK(memcmp(state, &before, sizeof(before)) == 0 && g_allocated == 0);
	else CHECK(state->route_count == 1 && memcmp(state->routes, &route, sizeof(route)) == 0);
	finish(state);
}

static void a_declaration_at_each_limit(void)
{
	const Declaration rows[] = {
		{"a character", CHARACTER, true},
		{"no recipe", WITH(CHARACTER, changed.recipe_id = 0), false},
		{"no route number", WITH(CHARACTER, changed.route_id = 0), false},
		{"no code", WITH(CHARACTER, changed.code = 0), false},
		{"no kind", WITH(CHARACTER, changed.kind = 0), false},
		{"an unknown kind", WITH(CHARACTER, changed.kind = 7), false},
		{"every modifier", WITH(CHARACTER, changed.required_modifiers = 0x0F), true},
		{"a fifth modifier", WITH(CHARACTER, changed.required_modifiers = 0x10), false},
		{"the highest target scan", WITH(CHARACTER, changed.target_scan = 0x1FF), true},
		{"a target scan too high", WITH(CHARACTER, changed.target_scan = 0x200), false},
		{"the highest target key", WITH(CHARACTER, changed.target_scan = 0; changed.target_vk = 0xFF), true},
		{"a target key too high", WITH(CHARACTER, changed.target_scan = 0; changed.target_vk = 0x100), false},
		{"two targets", WITH(CHARACTER, changed.target_vk = 1; changed.target_scan = 1), false},
		{"no target", WITH(CHARACTER, changed.target_scan = 0), true},
		{"the highest scan", WITH(CHARACTER, changed.code = 0x1FF), true},
		{"a scan too high", WITH(CHARACTER, changed.code = 0x200), false},
		{"the highest key", WITH(CHARACTER, changed.axis = ERGOPTI_REPLAY_VK; changed.code = 0xFF), true},
		{"a key too high", WITH(CHARACTER, changed.axis = ERGOPTI_REPLAY_VK; changed.code = 0x100), false},
		{"no axis", WITH(CHARACTER, changed.axis = 0), false},
		{"an unknown axis", WITH(CHARACTER, changed.axis = 3), false},
		{"a character that holds a modifier", WITH(CHARACTER, changed.effective_modifiers_lr = 1), false},
		{"a character that holds a prefix", WITH(CHARACTER, changed.prefix_bit = 1), false},
		{"a character after a prefix and a dead key",
			WITH(CHARACTER, changed.required_prefixes = 3; changed.required_dead_key_id = 7), true},
		{"a character that opens a dead key", WITH(CHARACTER, changed.next_dead_key_id = 7), true},
		{"a digit", WITH(CHARACTER, changed.kind = ERGOPTI_REPLAY_DIGIT), true},

		{"a modifier", MODIFIER, true},
		{"a modifier holding none", WITH(MODIFIER, changed.effective_modifiers_lr = 0), false},
		{"a modifier with a prefix", WITH(MODIFIER, changed.prefix_bit = 1), false},
		{"a modifier under a modifier", WITH(MODIFIER, changed.required_modifiers = 1), false},
		{"a modifier under a prefix", WITH(MODIFIER, changed.required_prefixes = 1), false},
		{"a modifier after a dead key", WITH(MODIFIER, changed.required_dead_key_id = 1), false},
		{"a modifier opening a dead key", WITH(MODIFIER, changed.next_dead_key_id = 1), false},

		{"a prefix", PREFIX, true},
		{"the last prefix", WITH(PREFIX, changed.prefix_bit = 0x80000000u), true},
		{"a prefix without its bit", WITH(PREFIX, changed.prefix_bit = 0), false},
		{"a prefix of two bits", WITH(PREFIX, changed.prefix_bit = 3), false},
		{"a prefix of two far bits", WITH(PREFIX, changed.prefix_bit = 0x80000001u), false},
		{"a prefix of two high bits", WITH(PREFIX, changed.prefix_bit = 6), false},
		{"a prefix holding a modifier", WITH(PREFIX, changed.effective_modifiers_lr = 1), false},
		{"a prefix under a modifier", WITH(PREFIX, changed.required_modifiers = 1), false},
		{"a prefix under a prefix", WITH(PREFIX, changed.required_prefixes = 1), false},
		{"a prefix after a dead key", WITH(PREFIX, changed.required_dead_key_id = 1), false},
		{"a prefix opening a dead key", WITH(PREFIX, changed.next_dead_key_id = 1), false},

		{"a dead key", DEAD_KEY, true},
		{"a dead key that ends one", WITH(DEAD_KEY, changed.next_dead_key_id = 0; changed.required_dead_key_id = 7), true},
		{"a dead key about none", WITH(DEAD_KEY, changed.next_dead_key_id = 0), false},
		{"a dead key holding a modifier", WITH(DEAD_KEY, changed.effective_modifiers_lr = 1), false},

		{"the first digit key", DIRECT_DIGIT, true},
		{"the last digit key", WITH(DIRECT_DIGIT, changed.code = 0x0B), true},
		{"the key before the digits", WITH(DIRECT_DIGIT, changed.code = 0x01), false},
		{"the key after the digits", WITH(DIRECT_DIGIT, changed.code = 0x0C), false},
		{"a digit by its key", WITH(DIRECT_DIGIT, changed.axis = ERGOPTI_REPLAY_VK), false},
		{"a digit with a target key", WITH(DIRECT_DIGIT, changed.target_vk = 1), false},
		{"a digit with a target scan", WITH(DIRECT_DIGIT, changed.target_scan = 1), false},
		{"a digit under a modifier", WITH(DIRECT_DIGIT, changed.required_modifiers = 1), false},
		{"a digit under a prefix", WITH(DIRECT_DIGIT, changed.required_prefixes = 1), false},
		{"a digit holding a prefix", WITH(DIRECT_DIGIT, changed.prefix_bit = 1), false},
		{"a digit holding a modifier", WITH(DIRECT_DIGIT, changed.effective_modifiers_lr = 1), false},
		{"a digit after a dead key", WITH(DIRECT_DIGIT, changed.required_dead_key_id = 1), false},
		{"a digit opening a dead key", WITH(DIRECT_DIGIT, changed.next_dead_key_id = 1), false}
	};
	for (size_t index = 0; index < COUNT(rows); ++index)
		registered(rows[index].what, rows[index].route, rows[index].admitted);
}

/* Two routes one event could both choose are refused together. */
static void two_routes_for_one_event(void)
{
	const ErgoptiReplay_Route other = WITH(CHARACTER, changed.route_id = 9);
	const struct { const char *what; ErgoptiReplay_Route first, second; bool admitted; } rows[] = {
		{"the same selector", CHARACTER, other, false},
		{"the same number", CHARACTER, WITH(CHARACTER, changed.code = 0x20), false},
		{"another code", CHARACTER, WITH(other, changed.code = 0x20), true},
		{"another axis", CHARACTER, WITH(other, changed.axis = ERGOPTI_REPLAY_VK), true},
		{"another modifier", CHARACTER, WITH(other, changed.required_modifiers = 1), true},
		{"another prefix", CHARACTER, WITH(other, changed.required_prefixes = 1), true},
		{"another dead key", CHARACTER, WITH(other, changed.required_dead_key_id = 1), true},
		{"a prefix, then a character of its key", PREFIX,
			WITH(other, changed.code = 0x138; changed.required_modifiers = 1), false},
		{"a character, then a modifier of its key", WITH(other, changed.required_modifiers = 1),
			WITH(MODIFIER, changed.axis = ERGOPTI_REPLAY_SCAN; changed.code = 0x1E), false}
	};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		/* A first route apart from both: the pair is compared wherever it stands. */
		const ErgoptiReplay_Route routes[] = {WITH(CHARACTER, changed.route_id = 50; changed.code = 0x50),
			rows[index].first, rows[index].second};
		ErgoptiReplay_State *state = fresh();
		int32_t answer = ErgoptiReplay_Register(state, OWNER, 1, LAYOUT, routes, 3);
		CHECK(answer == (rows[index].admitted ? ERGOPTI_REPLAY_OK : ERGOPTI_REPLAY_INVALID_REGISTRATION));
		CHECK(g_allocated == (rows[index].admitted ? 1 : 0));
		finish(state);
	}
}

static void a_registration_that_is_refused(void)
{
	ErgoptiReplay_State *state = with_routes(&CHARACTER, 1);
	CHECK(ErgoptiReplay_Register(state, OWNER, 5, LAYOUT, &CHARACTER, 1) == ERGOPTI_REPLAY_OK);
	ErgoptiReplay_State before = *state;
	CHECK(ErgoptiReplay_Register(state, OWNER, 0, LAYOUT, &CHARACTER, 1) == ERGOPTI_REPLAY_INVALID_ARGUMENT);
	CHECK(ErgoptiReplay_Register(state, OWNER, 6, 0, &CHARACTER, 1) == ERGOPTI_REPLAY_INVALID_ARGUMENT);
	CHECK(ErgoptiReplay_Register(state, OWNER, 6, LAYOUT, NULL, 1) == ERGOPTI_REPLAY_INVALID_ARGUMENT);
	CHECK(ErgoptiReplay_Register(state, OWNER, 5, LAYOUT, &CHARACTER, 1) == ERGOPTI_REPLAY_STALE_REGISTRATION);
	CHECK(ErgoptiReplay_Register(state, OWNER, 4, LAYOUT, &CHARACTER, 1) == ERGOPTI_REPLAY_STALE_REGISTRATION);
	g_no_memory = true;
	CHECK(ErgoptiReplay_Register(state, OWNER, 6, LAYOUT, &CHARACTER, 1) == ERGOPTI_REPLAY_CAPACITY);
	/* No route needs no storage. */
	CHECK(memcmp(state, &before, sizeof(before)) == 0 && g_allocated == 1);
	CHECK(ErgoptiReplay_Register(state, OWNER, 6, LAYOUT + 1, NULL, 0) == ERGOPTI_REPLAY_OK);
	g_no_memory = false;
	CHECK(state->routes == NULL && state->route_count == 0 && state->generation == 6 && state->layout_id == LAYOUT + 1);
	CHECK(g_allocated == 0);
	finish(state);
}

/* ======================================= */
/* ======= 2/ Owners and storage ======= */
/* ======================================= */

static void only_the_owner(void)
{
	ErgoptiReplay_State *state = with_routes(&CHARACTER, 1);
	ErgoptiReplay_State blank = {0}, stolen = *state, other = {0};
	ErgoptiReplay_Event event = {.vk = 0x41, .scan = 0x1E, .origin = ERGOPTI_REPLAY_PHYSICAL};
	ErgoptiReplay_Snapshot snapshot;
	ErgoptiReplay_NativeKeyEdge edge;
	ErgoptiReplay_State broken = *state;
	broken.storage_owner = (uintptr_t)&broken;
	broken.route_count = 0;
	ErgoptiReplay_State hollow = {0};
	CHECK(ErgoptiReplay_Initialize(&hollow, OWNER) == ERGOPTI_REPLAY_OK);
	hollow.route_count = 1;
	const struct { const char *what; ErgoptiReplay_State *state; uint64_t owner; int32_t answer; } rows[] = {
		{"no state", NULL, OWNER, ERGOPTI_REPLAY_INVALID_ARGUMENT},
		{"no owner", state, 0, ERGOPTI_REPLAY_INVALID_ARGUMENT},
		{"before its start", &blank, OWNER, ERGOPTI_REPLAY_NOT_INITIALIZED},
		{"somebody else", state, OWNER + 1, ERGOPTI_REPLAY_OWNER_MISMATCH},
		/* A plain copy shares the routes of the original: using it would free them twice. */
		{"a copy", &stolen, OWNER, ERGOPTI_REPLAY_INVALID_ARGUMENT},
		{"routes nobody counts", &broken, OWNER, ERGOPTI_REPLAY_INVALID_ARGUMENT},
		{"a count without routes", &hollow, OWNER, ERGOPTI_REPLAY_INVALID_ARGUMENT}
	};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		ErgoptiReplay_State *asked = rows[index].state;
		uint64_t owner = rows[index].owner;
		int32_t answer = rows[index].answer;
		memset(&snapshot, 0xAA, sizeof(snapshot));
		CHECK(ErgoptiReplay_Step(asked, owner, &event, &snapshot) == answer);
		CHECK(snapshot.status == answer && snapshot.owner == 0);
		/* A refusal without a place for its answer is still a refusal. */
		CHECK(ErgoptiReplay_Step(asked, owner, &event, NULL) == answer);
		CHECK(ErgoptiReplay_Register(asked, owner, 9, LAYOUT, &CHARACTER, 1) == answer);
		CHECK(ErgoptiReplay_Dispose(asked, owner) == answer);
		CHECK(ErgoptiReplay_Move(&other, asked, owner) == answer);
		memset(&edge, 0xAA, sizeof(edge));
		CHECK(ErgoptiReplay_PrepareNativeEdge(asked, owner, &snapshot, &edge) == answer);
		CHECK(edge.vk == 0 && edge.scan == 0 && edge.key_up == 0 && edge.repeat == 0);
	}
	CHECK(ErgoptiReplay_Initialize(NULL, OWNER) == ERGOPTI_REPLAY_INVALID_ARGUMENT);
	CHECK(ErgoptiReplay_Initialize(&blank, 0) == ERGOPTI_REPLAY_INVALID_ARGUMENT);
	CHECK(ErgoptiReplay_Initialize(state, OWNER) == ERGOPTI_REPLAY_ALREADY_INITIALIZED);
	finish(state);
}

/* A place that holds anything is not a new one. */
static void only_an_empty_place(void)
{
	ErgoptiReplay_Route route = CHARACTER;
	for (int field = 0; field < 6; ++field) {
		ROW("field %d", field);
		ErgoptiReplay_State used = {0};
		if (field == 0) used.owner = 1;
		if (field == 1) used.generation = 1;
		if (field == 2) used.route_count = 1;
		if (field == 3) used.routes = &route;
		if (field == 4) used.storage_owner = 1;
		if (field == 5) used.initialized = 1;
		ErgoptiReplay_State before = used;
		CHECK(ErgoptiReplay_Initialize(&used, OWNER) ==
			(field == 5 ? ERGOPTI_REPLAY_ALREADY_INITIALIZED : ERGOPTI_REPLAY_INVALID_ARGUMENT));
		ErgoptiReplay_State *source = with_routes(&CHARACTER, 1);
		CHECK(ErgoptiReplay_Move(&used, source, OWNER) == ERGOPTI_REPLAY_INVALID_ARGUMENT);
		CHECK(memcmp(&used, &before, sizeof(before)) == 0);
		finish(source);
	}
	/* What no owner left behind goes: only the facts above say the place is taken. */
	ErgoptiReplay_State dusty = {0};
	dusty.last_timestamp = 9;
	dusty.has_timestamp = 1;
	CHECK(ErgoptiReplay_Initialize(&dusty, OWNER) == ERGOPTI_REPLAY_OK);
	static ErgoptiReplay_State wanted = {.owner = OWNER, .initialized = 1};
	wanted.storage_owner = (uintptr_t)&dusty;
	CHECK(memcmp(&dusty, &wanted, sizeof(wanted)) == 0);
	ErgoptiReplay_State *source = with_routes(&CHARACTER, 1);
	ErgoptiReplay_State target = {0};
	static const ErgoptiReplay_State empty;
	CHECK(ErgoptiReplay_Move(NULL, source, OWNER) == ERGOPTI_REPLAY_INVALID_ARGUMENT);
	CHECK(ErgoptiReplay_Move(source, source, OWNER) == ERGOPTI_REPLAY_INVALID_ARGUMENT);
	CHECK(ErgoptiReplay_Move(&target, source, OWNER) == ERGOPTI_REPLAY_OK);
	CHECK(memcmp(source, &empty, sizeof(empty)) == 0);
	CHECK(target.generation == 1 && target.layout_id == LAYOUT && target.route_count == 1);
	CHECK(ErgoptiReplay_Dispose(&target, OWNER) == ERGOPTI_REPLAY_OK && g_allocated == 0);
	free(source);
}

/* An answer is never written over what the core still reads. */
static void an_answer_over_the_state(void)
{
	/* State and routes stand in the middle of a larger room, so each side can be touched. */
	ErgoptiReplay_State *room = calloc(3, sizeof(*room));
	CHECK(room != NULL && ErgoptiReplay_Initialize(&room[1], OWNER) == ERGOPTI_REPLAY_OK);
	ErgoptiReplay_State *state = &room[1];
	const ErgoptiReplay_Route routes[] = {CHARACTER, MODIFIER};
	CHECK(ErgoptiReplay_Register(state, OWNER, 1, LAYOUT, routes, 2) == ERGOPTI_REPLAY_OK);
	const struct { const char *what; uintptr_t start; size_t size; bool overlaps; } rows[] = {
		{"ends where the state starts", (uintptr_t)state - 8, 8, false},
		{"ends one byte inside", (uintptr_t)state - 8, 9, true},
		{"starts at the last byte", (uintptr_t)(state + 1) - 1, 1, true},
		{"starts just after", (uintptr_t)(state + 1), 8, false},
		{"ends where the routes start", (uintptr_t)state->routes - 8, 8, false},
		{"ends one byte inside the routes", (uintptr_t)state->routes - 8, 9, true},
		{"starts at the last byte of the routes", (uintptr_t)(state->routes + 2) - 1, 1, true},
		{"starts just after the routes", (uintptr_t)(state->routes + 2), 8, false},
		{"nowhere", 0, 8, false},
		{"nowhere, however large", 0, UINTPTR_MAX, false},
		{"up to the last address", UINTPTR_MAX - 8, 8, false},
		{"past the last address", UINTPTR_MAX - 8, 9, true}
	};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		CHECK((ErgoptiReplay_OverlapsStorage(state, (const void *)rows[index].start, rows[index].size) != 0) ==
			rows[index].overlaps);
	}
	ROW("no state");
	CHECK(ErgoptiReplay_OverlapsStorage(NULL, rows, 8) == 0);
	/* No state protects nothing, not even the first addresses. */
	CHECK(ErgoptiReplay_OverlapsStorage(NULL, (const void *)8, 8) == 0);
	CHECK(ErgoptiReplay_OverlapsStorage(NULL, (const void *)(UINTPTR_MAX - 8), 9) != 0);
	/* A state at the end of the memory: its own span wraps, so nothing is surely apart. */
	ErgoptiReplay_State before = *state;
	ErgoptiReplay_Event event = {.vk = 0x41, .scan = 0x1E, .origin = ERGOPTI_REPLAY_PHYSICAL};
	CHECK(ErgoptiReplay_Step(state, OWNER, &event, (ErgoptiReplay_Snapshot *)state) == ERGOPTI_REPLAY_INVALID_ARGUMENT);
	CHECK(memcmp(state, &before, sizeof(before)) == 0);
	ErgoptiReplay_Snapshot snapshot;
	CHECK(ErgoptiReplay_Step(state, OWNER, &event, &snapshot) == ERGOPTI_REPLAY_OK);
	before = *state;
	ErgoptiReplay_Snapshot kept = snapshot;
	CHECK(ErgoptiReplay_PrepareNativeEdge(state, OWNER, &snapshot, (ErgoptiReplay_NativeKeyEdge *)state) ==
		ERGOPTI_REPLAY_INVALID_ARGUMENT);
	CHECK(ErgoptiReplay_PrepareNativeEdge(state, OWNER, &snapshot, (ErgoptiReplay_NativeKeyEdge *)&snapshot.event) ==
		ERGOPTI_REPLAY_INVALID_ARGUMENT);
	CHECK(memcmp(state, &before, sizeof(before)) == 0 && memcmp(&snapshot, &kept, sizeof(kept)) == 0);
	/* An event said to lie past the last address is refused before anything is read or written. */
	ErgoptiReplay_NativeKeyEdge edge, untouched;
	memset(&edge, 0xAA, sizeof(edge));
	memset(&untouched, 0xAA, sizeof(untouched));
	CHECK(ErgoptiReplay_PrepareNativeEdge(state, OWNER, (const ErgoptiReplay_Snapshot *)(UINTPTR_MAX - 167), &edge) ==
		ERGOPTI_REPLAY_INVALID_ARGUMENT);
	CHECK(memcmp(&edge, &untouched, sizeof(edge)) == 0);
	/* Up to the last address it is still a place: the owner is asked, and refuses first. */
	CHECK(ErgoptiReplay_PrepareNativeEdge(state, OWNER + 1, (const ErgoptiReplay_Snapshot *)(UINTPTR_MAX - 168), &edge) ==
		ERGOPTI_REPLAY_OWNER_MISMATCH);
	CHECK(ErgoptiReplay_Dispose(state, OWNER) == ERGOPTI_REPLAY_OK);
	free(room);
}

/* ========================= */
/* ======= 3/ Events ======= */
/* ========================= */

#define PRESS(...) ((ErgoptiReplay_Event){.vk = 0x41, .scan = 0x1E, .origin = ERGOPTI_REPLAY_PHYSICAL, __VA_ARGS__})

static void an_event_at_each_limit(void)
{
	const struct { const char *what; ErgoptiReplay_Event event; int32_t answer; } rows[] = {
		{"a press", PRESS(), ERGOPTI_REPLAY_OK},
		{"the highest key", PRESS(.vk = 0xFF), ERGOPTI_REPLAY_OK},
		{"a key too high", PRESS(.vk = 0x100), ERGOPTI_REPLAY_INVALID_EVENT},
		{"the highest scan", PRESS(.scan = 0x1FF), ERGOPTI_REPLAY_UNREGISTERED},
		{"a scan too high", PRESS(.scan = 0x200), ERGOPTI_REPLAY_INVALID_EVENT},
		{"no key", PRESS(.vk = 0), ERGOPTI_REPLAY_OK},
		{"no scan", PRESS(.scan = 0), ERGOPTI_REPLAY_UNREGISTERED},
		{"neither", PRESS(.vk = 0, .scan = 0), ERGOPTI_REPLAY_INVALID_EVENT},
		{"a release of nothing", PRESS(.key_up = 1), ERGOPTI_REPLAY_ORPHAN_EDGE},
		{"a repeat of nothing", PRESS(.repeat = 1), ERGOPTI_REPLAY_ORPHAN_EDGE},
		{"an unknown edge", PRESS(.key_up = 2), ERGOPTI_REPLAY_INVALID_EVENT},
		{"an unknown repeat", PRESS(.repeat = 2), ERGOPTI_REPLAY_INVALID_EVENT},
		{"a release that repeats", PRESS(.key_up = 1, .repeat = 1), ERGOPTI_REPLAY_INVALID_EVENT},
		{"no origin", PRESS(.origin = 0), ERGOPTI_REPLAY_INVALID_EVENT},
		{"our own replay", PRESS(.origin = ERGOPTI_REPLAY_OWNED_REPLAY), ERGOPTI_REPLAY_OK},
		{"another program", PRESS(.origin = ERGOPTI_REPLAY_EXTERNAL_INJECTION), ERGOPTI_REPLAY_UNSUPPORTED},
		{"a weaker program", PRESS(.origin = ERGOPTI_REPLAY_LOWER_INTEGRITY), ERGOPTI_REPLAY_UNSUPPORTED},
		{"an unknown origin", PRESS(.origin = 5), ERGOPTI_REPLAY_INVALID_EVENT}
	};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		ErgoptiReplay_State *state = with_routes(&CHARACTER, 1);
		ErgoptiReplay_State before = *state;
		ErgoptiReplay_Snapshot snapshot;
		memset(&snapshot, 0xAA, sizeof(snapshot));
		int32_t answer = rows[index].answer;
		CHECK(ErgoptiReplay_Step(state, OWNER, &rows[index].event, &snapshot) == answer);
		CHECK(snapshot.status == answer);
		CHECK((snapshot.owner == OWNER) == (answer != ERGOPTI_REPLAY_INVALID_EVENT));
		if (answer != ERGOPTI_REPLAY_OK && answer != ERGOPTI_REPLAY_UNREGISTERED) {
			CHECK(memcmp(state, &before, sizeof(before)) == 0);
			CHECK(snapshot.route.route_id == 0 && snapshot.route_generation == 0);
		} else {
			CHECK(snapshot.observed_generation == 1 && snapshot.observed_layout_id == LAYOUT);
			CHECK(snapshot.route_generation == 1 && snapshot.route_layout_id == LAYOUT);
			CHECK(snapshot.route.route_id == (answer == ERGOPTI_REPLAY_OK ? 1u : 0u));
			CHECK(snapshot.event.vk == rows[index].event.vk && snapshot.event.scan == rows[index].event.scan);
		}
		finish(state);
	}
	ErgoptiReplay_State *state = with_routes(&CHARACTER, 1);
	ErgoptiReplay_Snapshot snapshot;
	ErgoptiReplay_Event event = PRESS();
	CHECK(ErgoptiReplay_Step(state, OWNER, NULL, &snapshot) == ERGOPTI_REPLAY_INVALID_ARGUMENT);
	CHECK(snapshot.status == ERGOPTI_REPLAY_INVALID_ARGUMENT);
	CHECK(ErgoptiReplay_Step(state, OWNER, &event, NULL) == ERGOPTI_REPLAY_INVALID_ARGUMENT);
	finish(state);
}

static int32_t pressed(ErgoptiReplay_State *state, ErgoptiReplay_Event event, ErgoptiReplay_Snapshot *snapshot)
{
	return ErgoptiReplay_Step(state, OWNER, &event, snapshot);
}

/* Time may stand still between two keys, never go back. */
static void an_older_event(void)
{
	ErgoptiReplay_State *state = with_routes(&CHARACTER, 1);
	ErgoptiReplay_Snapshot snapshot;
	CHECK(pressed(state, PRESS(.timestamp = 50), &snapshot) == ERGOPTI_REPLAY_OK);
	CHECK(pressed(state, PRESS(.timestamp = 49, .key_up = 1), &snapshot) == ERGOPTI_REPLAY_STALE_EVENT);
	CHECK(snapshot.owner == OWNER && snapshot.event.timestamp == 49);
	CHECK(pressed(state, PRESS(.timestamp = 50, .key_up = 1), &snapshot) == ERGOPTI_REPLAY_OK);
	CHECK(pressed(state, PRESS(.timestamp = 51), &snapshot) == ERGOPTI_REPLAY_OK);
	CHECK(pressed(state, PRESS(.timestamp = 50, .key_up = 1), &snapshot) == ERGOPTI_REPLAY_STALE_EVENT);
	/* A refused event does not move the time. */
	CHECK(pressed(state, PRESS(.timestamp = 900, .origin = ERGOPTI_REPLAY_EXTERNAL_INJECTION), &snapshot) ==
		ERGOPTI_REPLAY_UNSUPPORTED);
	CHECK(pressed(state, PRESS(.timestamp = 51, .key_up = 1), &snapshot) == ERGOPTI_REPLAY_OK);
	finish(state);
}

/* Which release belongs to which press. */
static void a_release_finds_its_press(void)
{
	const struct { const char *what; ErgoptiReplay_Event down, up; bool same; } rows[] = {
		{"the same key", PRESS(), PRESS(), true},
		{"the layout changed its name", PRESS(), PRESS(.vk = 0x42), true},
		{"another scan", PRESS(), PRESS(.scan = 0x1F), false},
		{"a scan lost", PRESS(), PRESS(.scan = 0), false},
		{"a scan found", PRESS(.scan = 0), PRESS(), false},
		{"the first scan", PRESS(.scan = 1), PRESS(.scan = 1), true},
		{"by name alone", PRESS(.scan = 0), PRESS(.scan = 0), true},
		{"another name alone", PRESS(.scan = 0), PRESS(.scan = 0, .vk = 0x42), false},
		{"another origin", PRESS(), PRESS(.origin = ERGOPTI_REPLAY_OWNED_REPLAY), false},
		{"another source", PRESS(.source_id = 3), PRESS(.source_id = 4), false},
		{"its own source", PRESS(.source_id = 3), PRESS(.source_id = 3), true}
	};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		ErgoptiReplay_State *state = with_routes(&CHARACTER, 1);
		ErgoptiReplay_Snapshot snapshot;
		ErgoptiReplay_Event again = rows[index].up, up = rows[index].up, repeat = rows[index].up;
		CHECK(pressed(state, rows[index].down, &snapshot) >= 0);
		up.key_up = repeat.repeat = 1;
		CHECK((pressed(state, repeat, &snapshot) == ERGOPTI_REPLAY_ORPHAN_EDGE) == !rows[index].same);
		/* A key held already cannot go down again without its repeat. */
		if (rows[index].same) CHECK(pressed(state, again, &snapshot) == ERGOPTI_REPLAY_INVALID_EVENT);
		CHECK((pressed(state, up, &snapshot) == ERGOPTI_REPLAY_ORPHAN_EDGE) == !rows[index].same);
		if (rows[index].same) CHECK(pressed(state, up, &snapshot) == ERGOPTI_REPLAY_ORPHAN_EDGE);
		finish(state);
	}
}

/* What a press leaves behind is what its release will read. */
static void a_press_is_kept_whole(void)
{
	ErgoptiReplay_State *state = with_routes(&CHARACTER, 1);
	ErgoptiReplay_Snapshot snapshot;
	CHECK(pressed(state, PRESS(.timestamp = 50, .source_id = 3), &snapshot) == ERGOPTI_REPLAY_OK);
	const ErgoptiReplay_Hold *hold = &state->holds[0];
	CHECK(hold->active == 1 && hold->origin == ERGOPTI_REPLAY_PHYSICAL && hold->source_id == 3);
	CHECK(hold->vk == 0x41 && hold->scan == 0x1E && hold->status == ERGOPTI_REPLAY_OK);
	CHECK(hold->generation == 1 && hold->layout_id == LAYOUT);
	CHECK(memcmp(&hold->route, &CHARACTER, sizeof(CHARACTER)) == 0);
	CHECK(state->has_timestamp == 1 && state->last_timestamp == 50);
	finish(state);
}

/* A free place counts for nothing, whatever it still holds, and is emptied before its next use. */
static void a_free_place_holds_nothing(void)
{
	ErgoptiReplay_State *state = with_routes(&CHARACTER, 1);
	ErgoptiReplay_Snapshot snapshot;
	state->holds[0].route = WITH(MODIFIER, changed.prefix_bit = 1);
	CHECK(pressed(state, PRESS(.scan = 0x60), &snapshot) == ERGOPTI_REPLAY_UNREGISTERED);
	CHECK(snapshot.modifiers_lr_before == 0 && snapshot.prefixes_before == 0);
	static const ErgoptiReplay_Route none;
	CHECK(memcmp(&snapshot.route, &none, sizeof(none)) == 0);
	CHECK(memcmp(&state->holds[0].route, &none, sizeof(none)) == 0);
	finish(state);
}

/* A refused event moves nothing: its answer shows the same keys held before and after. */
static void a_refusal_shows_what_is_held(void)
{
	const ErgoptiReplay_Route routes[] = {DEAD_KEY, MODIFIER, PREFIX};
	ErgoptiReplay_State *state = with_routes(routes, 3);
	ErgoptiReplay_Snapshot snapshot;
	CHECK(pressed(state, PRESS(.timestamp = 50, .scan = 0x29), &snapshot) == ERGOPTI_REPLAY_OK);
	CHECK(pressed(state, PRESS(.timestamp = 50, .vk = 0xA0, .scan = 0x2A), &snapshot) == ERGOPTI_REPLAY_OK);
	CHECK(pressed(state, PRESS(.timestamp = 50, .vk = 0xA5, .scan = 0x138), &snapshot) == ERGOPTI_REPLAY_OK);
	const struct { const char *what; ErgoptiReplay_Event event; int32_t answer; } rows[] = {
		{"an older event", PRESS(.timestamp = 49), ERGOPTI_REPLAY_STALE_EVENT},
		{"another program", PRESS(.timestamp = 50, .origin = ERGOPTI_REPLAY_EXTERNAL_INJECTION), ERGOPTI_REPLAY_UNSUPPORTED},
		{"a release of nothing", PRESS(.timestamp = 50, .key_up = 1), ERGOPTI_REPLAY_ORPHAN_EDGE},
		{"a key down twice", PRESS(.timestamp = 50, .scan = 0x29), ERGOPTI_REPLAY_INVALID_EVENT}
	};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		CHECK(pressed(state, rows[index].event, &snapshot) == rows[index].answer);
		CHECK(snapshot.modifiers_lr_before == 0x10 && snapshot.modifiers_lr_after == 0x10);
		CHECK(snapshot.prefixes_before == 1 && snapshot.prefixes_after == 1);
		CHECK(snapshot.composition_before.dead_key_id == 7 && snapshot.composition_after.dead_key_id == 7);
		CHECK(snapshot.composition_after.generation == 1 && snapshot.composition_after.layout_id == LAYOUT);
	}
	finish(state);
}

/* As many keys as the hand can hold, and one more. */
static void every_place_is_used(void)
{
	ErgoptiReplay_State *state = with_routes(&CHARACTER, 1);
	ErgoptiReplay_Snapshot snapshot;
	for (uint16_t key = 1; key <= 64; ++key)
		CHECK(pressed(state, PRESS(.scan = 0x100 + key), &snapshot) == ERGOPTI_REPLAY_UNREGISTERED);
	CHECK(pressed(state, PRESS(), &snapshot) == ERGOPTI_REPLAY_CAPACITY);
	CHECK(snapshot.route.route_id == 0);
	/* The first and the last places are released like the others. */
	CHECK(pressed(state, PRESS(.scan = 0x140, .key_up = 1), &snapshot) == ERGOPTI_REPLAY_UNREGISTERED);
	CHECK(pressed(state, PRESS(), &snapshot) == ERGOPTI_REPLAY_OK);
	CHECK(pressed(state, PRESS(.scan = 0x140), &snapshot) == ERGOPTI_REPLAY_CAPACITY);
	CHECK(pressed(state, PRESS(.key_up = 1), &snapshot) == ERGOPTI_REPLAY_OK && snapshot.route.route_id == 1);
	CHECK(pressed(state, PRESS(.scan = 0x101, .key_up = 1), &snapshot) == ERGOPTI_REPLAY_UNREGISTERED);
	finish(state);
}

/* Each side of each modifier opens the routes asking for it, and those only. */
static void each_side_of_a_modifier(void)
{
	static const struct { uint8_t held, asked; } sides[] = {
		{0x01, 1}, {0x02, 1}, {0x04, 2}, {0x08, 2}, {0x10, 4}, {0x20, 4}, {0x40, 8}, {0x80, 8},
		{0x03, 1}, {0x0C, 2}, {0x30, 4}, {0xC0, 8}, {0xFF, 15}, {0x55, 15}, {0xAA, 15}
	};
	for (size_t index = 0; index < COUNT(sides); ++index)
		for (uint8_t asked = 0; asked < 16; ++asked) {
			ROW("held %02x, asked %u", sides[index].held, asked);
			const ErgoptiReplay_Route routes[] = {WITH(MODIFIER, changed.effective_modifiers_lr = sides[index].held),
				WITH(CHARACTER, changed.required_modifiers = asked)};
			ErgoptiReplay_State *state = with_routes(routes, 2);
			ErgoptiReplay_Snapshot snapshot;
			CHECK(pressed(state, PRESS(.vk = 0xA0, .scan = 0x2A), &snapshot) == ERGOPTI_REPLAY_OK);
			CHECK(snapshot.modifiers_lr_before == 0 && snapshot.modifiers_lr_after == sides[index].held);
			CHECK((pressed(state, PRESS(), &snapshot) == ERGOPTI_REPLAY_OK) == (asked == sides[index].asked));
			finish(state);
		}
}

/* A key with a route by its scan never falls back to one by its name. */
static void the_scan_goes_first(void)
{
	const ErgoptiReplay_Route routes[] = {
		WITH(CHARACTER, changed.route_id = 8; changed.axis = ERGOPTI_REPLAY_VK; changed.code = 0x41),
		WITH(CHARACTER, changed.route_id = 9; changed.required_modifiers = 1)
	};
	ErgoptiReplay_State *state = with_routes(routes, 2);
	ErgoptiReplay_Snapshot snapshot;
	CHECK(pressed(state, PRESS(), &snapshot) == ERGOPTI_REPLAY_UNREGISTERED);
	CHECK(pressed(state, PRESS(.scan = 0x1F), &snapshot) == ERGOPTI_REPLAY_OK && snapshot.route.route_id == 8);
	/* A scan with the number of that key is another key. */
	CHECK(pressed(state, PRESS(.vk = 0x99, .scan = 0x41), &snapshot) == ERGOPTI_REPLAY_UNREGISTERED);
	finish(state);
}

/* What waits after a dead key belongs to the layout that opened it. */
static void a_dead_key_under_another_layout(void)
{
	const ErgoptiReplay_Route routes[] = {DEAD_KEY, CHARACTER,
		WITH(CHARACTER, changed.route_id = 9; changed.required_dead_key_id = 7), PREFIX};
	ErgoptiReplay_State *state = with_routes(routes, 4);
	ErgoptiReplay_Snapshot snapshot;
	CHECK(pressed(state, PRESS(.scan = 0x29), &snapshot) == ERGOPTI_REPLAY_OK);
	CHECK(snapshot.composition_before.dead_key_id == 0 && snapshot.composition_after.dead_key_id == 7);
	CHECK(snapshot.composition_after.generation == 1 && snapshot.composition_after.layout_id == LAYOUT);
	/* Its own repeat would open it twice. */
	CHECK(pressed(state, PRESS(.scan = 0x29, .repeat = 1), &snapshot) == ERGOPTI_REPLAY_UNSUPPORTED);
	CHECK(snapshot.route.route_id == 0);
	CHECK(ErgoptiReplay_Register(state, OWNER, 2, LAYOUT + 1, routes, 4) == ERGOPTI_REPLAY_OK);
	ErgoptiReplay_State before = *state;
	CHECK(pressed(state, PRESS(), &snapshot) == ERGOPTI_REPLAY_UNSUPPORTED);
	CHECK(memcmp(state, &before, sizeof(before)) == 0);
	/* A key that only holds, and one without a route, do not touch it. */
	CHECK(pressed(state, PRESS(.vk = 0xA5, .scan = 0x138), &snapshot) == ERGOPTI_REPLAY_OK);
	CHECK(snapshot.composition_after.dead_key_id == 7);
	CHECK(pressed(state, PRESS(.scan = 0x138, .repeat = 1), &snapshot) == ERGOPTI_REPLAY_OK);
	CHECK(pressed(state, PRESS(.scan = 0x60), &snapshot) == ERGOPTI_REPLAY_UNREGISTERED);
	CHECK(snapshot.composition_after.dead_key_id == 7);
	CHECK(pressed(state, PRESS(.scan = 0x60, .repeat = 1), &snapshot) == ERGOPTI_REPLAY_UNREGISTERED);
	CHECK(pressed(state, PRESS(.vk = 0xA5, .scan = 0x138, .key_up = 1), &snapshot) == ERGOPTI_REPLAY_OK);
	/* The release keeps the generation of its press. */
	CHECK(pressed(state, PRESS(.scan = 0x29, .key_up = 1), &snapshot) == ERGOPTI_REPLAY_OK);
	CHECK(snapshot.route.route_id == 4 && snapshot.route_generation == 1 && snapshot.route_layout_id == LAYOUT);
	CHECK(snapshot.observed_generation == 2 && snapshot.observed_layout_id == LAYOUT + 1);
	/* Back under its own layout, it ends as it should. */
	CHECK(ErgoptiReplay_Register(state, OWNER, 3, LAYOUT, routes, 4) == ERGOPTI_REPLAY_OK);
	CHECK(pressed(state, PRESS(), &snapshot) == ERGOPTI_REPLAY_OK && snapshot.route.route_id == 9);
	CHECK(snapshot.composition_after.dead_key_id == 0 && snapshot.composition_after.generation == 0);
	finish(state);
}

/* ================================ */
/* ======= 4/ The key sent ======= */
/* ================================ */

static void the_key_that_goes_out(void)
{
	ErgoptiReplay_State *state = with_routes(&CHARACTER, 1);
	CHECK(ErgoptiReplay_Register(state, OWNER, 5, LAYOUT, &CHARACTER, 1) == ERGOPTI_REPLAY_OK);
	ErgoptiReplay_Snapshot sound = {.owner = OWNER, .status = ERGOPTI_REPLAY_OK, .route_generation = 5,
		.route_layout_id = LAYOUT, .event = PRESS(), .route = CHARACTER};
#define SNAPSHOT(...) ({ ErgoptiReplay_Snapshot changed = sound; __VA_ARGS__; changed; })
	const struct { const char *what; ErgoptiReplay_Snapshot snapshot; int32_t answer; } rows[] = {
		{"a press", sound, ERGOPTI_REPLAY_OK},
		{"a release", SNAPSHOT(changed.event.key_up = 1), ERGOPTI_REPLAY_OK},
		{"a repeat", SNAPSHOT(changed.event.repeat = 1), ERGOPTI_REPLAY_OK},
		{"by its key", SNAPSHOT(changed.route.target_scan = 0; changed.route.target_vk = 0x42), ERGOPTI_REPLAY_OK},
		{"our own replay", SNAPSHOT(changed.event.origin = ERGOPTI_REPLAY_OWNED_REPLAY), ERGOPTI_REPLAY_OK},
		{"an older registration", SNAPSHOT(changed.route_generation = 1), ERGOPTI_REPLAY_OK},
		{"of somebody else", SNAPSHOT(changed.owner = OWNER + 1), ERGOPTI_REPLAY_OWNER_MISMATCH},
		{"without a route", SNAPSHOT(changed.status = ERGOPTI_REPLAY_UNREGISTERED), ERGOPTI_REPLAY_UNREGISTERED},
		{"unsupported", SNAPSHOT(changed.status = ERGOPTI_REPLAY_UNSUPPORTED), ERGOPTI_REPLAY_UNSUPPORTED},
		{"of a refused event", SNAPSHOT(changed.status = ERGOPTI_REPLAY_INVALID_EVENT), ERGOPTI_REPLAY_INVALID_ARGUMENT},
		{"with a false route", SNAPSHOT(changed.route.recipe_id = 0), ERGOPTI_REPLAY_INVALID_ARGUMENT},
		{"of no registration", SNAPSHOT(changed.route_generation = 0), ERGOPTI_REPLAY_INVALID_ARGUMENT},
		{"of no layout", SNAPSHOT(changed.route_layout_id = 0), ERGOPTI_REPLAY_INVALID_ARGUMENT},
		{"of a registration to come", SNAPSHOT(changed.route_generation = 6), ERGOPTI_REPLAY_INVALID_ARGUMENT},
		{"an unknown edge", SNAPSHOT(changed.event.key_up = 2), ERGOPTI_REPLAY_INVALID_ARGUMENT},
		{"an unknown repeat", SNAPSHOT(changed.event.repeat = 2), ERGOPTI_REPLAY_INVALID_ARGUMENT},
		{"a release that repeats", SNAPSHOT(changed.event.repeat = changed.event.key_up = 1), ERGOPTI_REPLAY_INVALID_ARGUMENT},
		{"another program", SNAPSHOT(changed.event.origin = ERGOPTI_REPLAY_EXTERNAL_INJECTION), ERGOPTI_REPLAY_INVALID_ARGUMENT},
		{"no target", SNAPSHOT(changed.route.target_scan = 0), ERGOPTI_REPLAY_UNSUPPORTED}
	};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		ErgoptiReplay_NativeKeyEdge edge;
		memset(&edge, 0xAA, sizeof(edge));
		const ErgoptiReplay_Snapshot *snapshot = &rows[index].snapshot;
		CHECK(ErgoptiReplay_PrepareNativeEdge(state, OWNER, snapshot, &edge) == rows[index].answer);
		bool sent = rows[index].answer == ERGOPTI_REPLAY_OK;
		CHECK(edge.vk == (sent ? snapshot->route.target_vk : 0) && edge.scan == (sent ? snapshot->route.target_scan : 0));
		CHECK(edge.key_up == (sent ? snapshot->event.key_up : 0) && edge.repeat == (sent ? snapshot->event.repeat : 0));
	}
	ErgoptiReplay_NativeKeyEdge edge;
	CHECK(ErgoptiReplay_PrepareNativeEdge(state, OWNER, NULL, &edge) == ERGOPTI_REPLAY_INVALID_ARGUMENT);
	CHECK(ErgoptiReplay_PrepareNativeEdge(state, OWNER, &sound, NULL) == ERGOPTI_REPLAY_INVALID_ARGUMENT);
	finish(state);
}

static const CCase tests[] = {
		{"a declaration at each limit", a_declaration_at_each_limit},
		{"two routes for one event", two_routes_for_one_event},
		{"a registration that is refused", a_registration_that_is_refused},
		{"only the owner", only_the_owner},
		{"only an empty place", only_an_empty_place},
		{"an answer over the state", an_answer_over_the_state},
		{"an event at each limit", an_event_at_each_limit},
		{"an older event", an_older_event},
		{"a release finds its press", a_release_finds_its_press},
		{"a press is kept whole", a_press_is_kept_whole},
		{"a free place holds nothing", a_free_place_holds_nothing},
		{"a refusal shows what is held", a_refusal_shows_what_is_held},
		{"every place is used", every_place_is_used},
		{"each side of a modifier", each_side_of_a_modifier},
		{"the scan goes first", the_scan_goes_first},
		{"a dead key under another layout", a_dead_key_under_another_layout},
		{"the key that goes out", the_key_that_goes_out}
	};
RUN_CASES(tests)
