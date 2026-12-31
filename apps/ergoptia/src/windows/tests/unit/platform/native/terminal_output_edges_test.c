// apps/ergoptia/src/windows/tests/unit/platform/native/terminal_output_edges_test.c
/*
 * MODULE: Edges of the Terminal Output Plan
 * DESCRIPTION:
 * A plan turns one captured key and the text composed for it into the packets
 * Windows receives. The matrices beside the source follow whole outputs; these
 * cases change one fact of a sound event at a time and state what becomes of it:
 * refused, kept as a diagnosis that types nothing, or typed, and exactly what.
 */
#include "c_cases.h"
#include "terminal_output_plan.h"
#include <stdbool.h>
#include <sys/mman.h>

enum { OWNER = 700, LAYOUT = 81, GENERATION = 5 };
#define COUNT(table) (sizeof(table) / sizeof(table[0]))
#define OK ERGOPTI_OUTPUT_OK
#define DIAGNOSTIC ERGOPTI_OUTPUT_DIAGNOSTIC
#define INVALID ERGOPTI_OUTPUT_INVALID

/* The route core asks its storage from the test that links it. */
void *ErgoptiReplay_TestAllocate(size_t bytes) { return malloc(bytes); }
void ErgoptiReplay_TestRelease(void *storage) { free(storage); }

static ErgoptiReplay_State g_routes;
static ErgoptiOutput_State g_state;
static ErgoptiOutput_Key g_key;

/* The route core the plan reads: one route, in its fifth registration. */
static void begin(void)
{
	const ErgoptiReplay_Route route = {.recipe_id = 1, .route_id = 1, .code = 0x1E, .axis = ERGOPTI_REPLAY_SCAN,
		.kind = ERGOPTI_REPLAY_CHARACTER, .target_scan = 0x30};
	if (g_routes.initialized) CHECK(ErgoptiReplay_Dispose(&g_routes, OWNER) == 0);
	CHECK(ErgoptiReplay_Initialize(&g_routes, OWNER) == 0);
	CHECK(ErgoptiReplay_Register(&g_routes, OWNER, GENERATION, LAYOUT, &route, 1) == 0);
	memset(&g_state, 0, sizeof(g_state));
	CHECK(ErgoptiOutput_Initialize(&g_state, OWNER) == OK);
}
static void end(void)
{
	CHECK(ErgoptiReplay_Dispose(&g_routes, OWNER) == 0);
}

static const uint16_t TEXT[] = {'a'};
static int32_t plan(const ErgoptiReplay_Snapshot *snapshot, uint32_t length)
{
	return ErgoptiOutput_Plan(&g_state, OWNER, 1, g_state.last_sequence + 1, &g_routes, snapshot, TEXT, length, 1, &g_key);
}

/* ================================== */
/* ======= 1/ One fact changed ======= */
/* ================================== */

static const ErgoptiReplay_Snapshot CHARACTER = {.owner = OWNER, .observed_generation = 5, .observed_layout_id = LAYOUT,
	.route_generation = 4, .route_layout_id = LAYOUT, .status = ERGOPTI_REPLAY_OK,
	.event = {.vk = 0x41, .scan = 0x1E, .source_id = 3, .origin = ERGOPTI_REPLAY_PHYSICAL},
	.route = {.recipe_id = 1, .route_id = 1, .code = 0x1E, .axis = ERGOPTI_REPLAY_SCAN,
		.kind = ERGOPTI_REPLAY_CHARACTER, .target_scan = 0x30}};
/* The first dead key of a sequence shows nothing. */
static const ErgoptiReplay_Snapshot OPENING = {.owner = OWNER, .observed_generation = 5, .observed_layout_id = LAYOUT,
	.route_generation = 4, .route_layout_id = LAYOUT, .status = ERGOPTI_REPLAY_OK,
	.composition_after = {.generation = 4, .layout_id = LAYOUT, .dead_key_id = 7},
	.event = {.vk = 0xDD, .scan = 0x1A, .source_id = 3, .origin = ERGOPTI_REPLAY_PHYSICAL},
	.route = {.recipe_id = 2, .route_id = 2, .code = 0x1A, .axis = ERGOPTI_REPLAY_SCAN,
		.kind = ERGOPTI_REPLAY_DEAD_KEY, .next_dead_key_id = 7}};
/* The same key again ends the sequence with its text. */
static const ErgoptiReplay_Snapshot CLOSING = {.owner = OWNER, .observed_generation = 5, .observed_layout_id = LAYOUT,
	.route_generation = 4, .route_layout_id = LAYOUT, .status = ERGOPTI_REPLAY_OK,
	.composition_before = {.generation = 4, .layout_id = LAYOUT, .dead_key_id = 7},
	.event = {.vk = 0xDD, .scan = 0x1A, .source_id = 3, .origin = ERGOPTI_REPLAY_PHYSICAL},
	.route = {.recipe_id = 3, .route_id = 3, .code = 0x1A, .axis = ERGOPTI_REPLAY_SCAN,
		.kind = ERGOPTI_REPLAY_DEAD_KEY, .required_dead_key_id = 7}};
/* A left Shift going down. */
static const ErgoptiReplay_Snapshot MODIFIER = {.owner = OWNER, .observed_generation = 5, .observed_layout_id = LAYOUT,
	.route_generation = 4, .route_layout_id = LAYOUT, .status = ERGOPTI_REPLAY_OK, .modifiers_lr_after = 0x10,
	.event = {.vk = 0xA0, .scan = 0x2A, .source_id = 3, .origin = ERGOPTI_REPLAY_PHYSICAL},
	.route = {.recipe_id = 4, .route_id = 4, .code = 0x2A, .axis = ERGOPTI_REPLAY_SCAN,
		.kind = ERGOPTI_REPLAY_MODIFIER, .target_scan = 0x2A, .effective_modifiers_lr = 0x10}};

#define WITH(base, ...) ({ ErgoptiReplay_Snapshot s = base; __VA_ARGS__; s; })

typedef struct Fact {
	const char *what;
	ErgoptiReplay_Snapshot snapshot;
	int32_t answer;
	uint32_t units;
} Fact;

/* Plans each row after a new start: what is refused leaves no trace at all. */
static void judged(const Fact *rows, size_t count, uint32_t length)
{
	for (size_t index = 0; index < count; ++index) {
		ROW("%s", rows[index].what);
		begin();
		static ErgoptiOutput_State before;
		before = g_state;
		int32_t answer = plan(&rows[index].snapshot, length);
		CHECK(answer == rows[index].answer);
		if (answer < 0) {
			CHECK(memcmp(&g_state, &before, sizeof(before)) == 0);
			continue;
		}
		uint32_t units = 99, dispatchable = 99;
		CHECK(ErgoptiOutput_Inspect(&g_state, OWNER, &g_key, NULL, 0, &units, &dispatchable) == OK);
		CHECK(units == rows[index].units);
		CHECK(dispatchable == (answer == OK ? 1u : 0u));
	}
	end();
}

/* Whatever the key does, these facts make its event unbelievable. */
#define UNBELIEVABLE(base) \
	{"no observed registration", WITH(base, s.observed_generation = 0), INVALID, 0}, \
	{"a registration to come", WITH(base, s.observed_generation = 6), INVALID, 0}, \
	{"no observed layout", WITH(base, s.observed_layout_id = 0), INVALID, 0}, \
	{"no source", WITH(base, s.event.source_id = 0), INVALID, 0}, \
	{"a key too high", WITH(base, s.event.vk = 256), INVALID, 0}, \
	{"no key at all", WITH(base, s.event.vk = 0; s.event.scan = 0), INVALID, 0}, \
	{"an unknown edge", WITH(base, s.event.key_up = 2), INVALID, 0}, \
	{"an unknown repeat", WITH(base, s.event.repeat = 2), INVALID, 0}, \
	{"a release that repeats", WITH(base, s.event.repeat = s.event.key_up = 1), INVALID, 0}, \
	{"another program", WITH(base, s.event.origin = ERGOPTI_REPLAY_EXTERNAL_INJECTION), INVALID, 0}, \
	{"no origin", WITH(base, s.event.origin = 0), INVALID, 0}, \
	{"a refused event", WITH(base, s.status = ERGOPTI_REPLAY_INVALID_EVENT), INVALID, 0}, \
	{"of somebody else", WITH(base, s.owner = OWNER + 1), ERGOPTI_OUTPUT_WRONG_OWNER, 0}

/* And these its route. */
#define FALSE_ROUTE(base) \
	{"no recipe", WITH(base, s.route.recipe_id = 0), INVALID, 0}, \
	{"no route number", WITH(base, s.route.route_id = 0), INVALID, 0}, \
	{"no route registration", WITH(base, s.route_generation = 0), INVALID, 0}, \
	{"no route layout", WITH(base, s.route_layout_id = 0), INVALID, 0}, \
	{"a route younger than its event", WITH(base, s.observed_generation = 3), INVALID, 0}, \
	{"no kind", WITH(base, s.route.kind = 0), INVALID, 0}, \
	{"an unknown kind", WITH(base, s.route.kind = 7), INVALID, 0}, \
	{"no code", WITH(base, s.route.code = 0), INVALID, 0}, \
	{"the code of another key", WITH(base, s.route.code ^= 1), INVALID, 0}, \
	{"no axis", WITH(base, s.route.axis = 0), INVALID, 0}, \
	{"the other axis", WITH(base, s.route.axis = ERGOPTI_REPLAY_VK), INVALID, 0}, \
	{"a target key too high", WITH(base, s.route.target_scan = 0; s.route.target_vk = 256), INVALID, 0}, \
	{"a target scan too high", WITH(base, s.route.target_scan = 512), INVALID, 0}, \
	{"two targets", WITH(base, s.route.target_scan = 1; s.route.target_vk = 1), INVALID, 0}, \
	{"a fifth modifier", WITH(base, s.route.required_modifiers = 16), INVALID, 0}

static void a_character(void)
{
	const Fact rows[] = {
		{"a character", CHARACTER, OK, 2},
		{"a digit", WITH(CHARACTER, s.route.kind = ERGOPTI_REPLAY_DIGIT), OK, 2},
		{"our own replay", WITH(CHARACTER, s.event.origin = ERGOPTI_REPLAY_OWNED_REPLAY), OK, 2},
		{"a repeat types again", WITH(CHARACTER, s.event.repeat = 1), OK, 2},
		{"the route of now", WITH(CHARACTER, s.route_generation = 5), OK, 2},
		{"the highest key", WITH(CHARACTER, s.event.vk = 255), OK, 2},
		{"by a scan only", WITH(CHARACTER, s.event.vk = 0), OK, 2},
		{"the highest scan", WITH(CHARACTER, s.event.scan = s.route.code = 511), OK, 2},
		{"a scan too high", WITH(CHARACTER, s.event.scan = s.route.code = 512), INVALID, 0},
		{"by its key", WITH(CHARACTER, s.route.axis = ERGOPTI_REPLAY_VK; s.route.code = 0x41), OK, 2},
		{"by the highest key", WITH(CHARACTER, s.route.axis = ERGOPTI_REPLAY_VK; s.route.code = s.event.vk = 255), OK, 2},
		{"by its key, without a scan", WITH(CHARACTER, s.route.axis = ERGOPTI_REPLAY_VK; s.route.code = 0x41; s.event.scan = 0), OK, 2},
		{"by the first key", WITH(CHARACTER, s.route.axis = ERGOPTI_REPLAY_VK; s.route.code = s.event.vk = 1; s.event.scan = 0), OK, 2},
		{"by the first scan", WITH(CHARACTER, s.event.scan = s.route.code = 1; s.event.vk = 0), OK, 2},
		{"its key by no axis", WITH(CHARACTER, s.route.axis = 0; s.route.code = 0x41), INVALID, 0},
		{"its key by an unknown axis", WITH(CHARACTER, s.route.axis = 3; s.route.code = 0x41), INVALID, 0},
		{"the first layout", WITH(CHARACTER, s.observed_layout_id = 1), OK, 2},
		{"by no key", WITH(CHARACTER, s.route.axis = ERGOPTI_REPLAY_VK; s.route.code = s.event.vk = 0), INVALID, 0},
		{"the highest target key", WITH(CHARACTER, s.route.target_scan = 0; s.route.target_vk = 255), OK, 2},
		{"the highest target scan", WITH(CHARACTER, s.route.target_scan = 511), OK, 2},
		{"no target", WITH(CHARACTER, s.route.target_scan = 0), OK, 2},
		{"every modifier it asked", WITH(CHARACTER, s.route.required_modifiers = 15;
			s.modifiers_lr_before = s.modifiers_lr_after = 0xFF), OK, 2},
		{"a modifier it did not ask", WITH(CHARACTER, s.modifiers_lr_before = s.modifiers_lr_after = 1), DIAGNOSTIC, 0},
		{"a modifier that is missing", WITH(CHARACTER, s.route.required_modifiers = 1), DIAGNOSTIC, 0},
		{"modifiers that changed meanwhile", WITH(CHARACTER, s.modifiers_lr_after = 1), DIAGNOSTIC, 0},
		{"a character that holds a modifier", WITH(CHARACTER, s.route.effective_modifiers_lr = 1), DIAGNOSTIC, 0},
		{"a prefix before", WITH(CHARACTER, s.prefixes_before = 1), DIAGNOSTIC, 0},
		{"a prefix after", WITH(CHARACTER, s.prefixes_after = 1), DIAGNOSTIC, 0},
		{"a prefix asked", WITH(CHARACTER, s.route.required_prefixes = 1), DIAGNOSTIC, 0},
		{"a prefix held", WITH(CHARACTER, s.route.prefix_bit = 1), DIAGNOSTIC, 0},
		{"a dead key asked", WITH(CHARACTER, s.route.required_dead_key_id = 1), DIAGNOSTIC, 0},
		{"a dead key opened", WITH(CHARACTER, s.route.next_dead_key_id = 1), DIAGNOSTIC, 0},
		{"a dead key before", WITH(CHARACTER, s.composition_before.dead_key_id = 1), DIAGNOSTIC, 0},
		{"a dead key after", WITH(CHARACTER, s.composition_after.dead_key_id = 1), DIAGNOSTIC, 0},
		{"an unsupported key with a route", WITH(CHARACTER, s.status = ERGOPTI_REPLAY_UNSUPPORTED), DIAGNOSTIC, 0},
		{"an unregistered key with a route", WITH(CHARACTER, s.status = ERGOPTI_REPLAY_UNREGISTERED), DIAGNOSTIC, 0},
		{"a prefix route", WITH(CHARACTER, s.route.kind = ERGOPTI_REPLAY_PREFIX), DIAGNOSTIC, 0},
		{"a direct digit", WITH(CHARACTER, s.route.kind = ERGOPTI_REPLAY_DIRECT_DIGIT), DIAGNOSTIC, 0},
		{"a release with a text", WITH(CHARACTER, s.event.key_up = 1), INVALID, 0},
		UNBELIEVABLE(CHARACTER), FALSE_ROUTE(CHARACTER)
	};
	judged(rows, COUNT(rows), 1);
	const Fact silent[] = {
		{"a release", WITH(CHARACTER, s.event.key_up = 1), OK, 0},
		{"a release under another modifier",
			WITH(CHARACTER, s.event.key_up = 1; s.modifiers_lr_before = s.modifiers_lr_after = 1), OK, 0},
		{"a release while a modifier changes", WITH(CHARACTER, s.event.key_up = 1; s.modifiers_lr_after = 1), DIAGNOSTIC, 0},
		{"a key that types nothing", CHARACTER, OK, 0}
	};
	judged(silent, COUNT(silent), 0);
}

/* Each side held answers to its own modifier, and to that one only. */
static void each_side_held(void)
{
	static const struct { uint8_t held, asked; } sides[] = {
		{0x01, 1}, {0x02, 1}, {0x04, 2}, {0x08, 2}, {0x10, 4}, {0x20, 4}, {0x40, 8}, {0x80, 8}
	};
	for (size_t index = 0; index < COUNT(sides); ++index)
		for (uint8_t asked = 0; asked < 16; ++asked) {
			ROW("held %02x, asked %u", sides[index].held, asked);
			begin();
			const ErgoptiReplay_Snapshot typed = WITH(CHARACTER, s.route.required_modifiers = asked;
				s.modifiers_lr_before = s.modifiers_lr_after = sides[index].held);
			CHECK(plan(&typed, 1) == (asked == sides[index].asked ? OK : DIAGNOSTIC));
		}
	end();
}

/* A key without a route types nothing, and nothing of a route may hang on it. */
static void a_key_without_a_route(void)
{
#define ABSENT(...) WITH(CHARACTER, s.status = ERGOPTI_REPLAY_UNREGISTERED; s.route = (ErgoptiReplay_Route){0}; __VA_ARGS__)
	const Fact rows[] = {
		{"unregistered", ABSENT(), DIAGNOSTIC, 0},
		{"unsupported", ABSENT(s.status = ERGOPTI_REPLAY_UNSUPPORTED), DIAGNOSTIC, 0},
		{"said to be sound", ABSENT(s.status = ERGOPTI_REPLAY_OK), INVALID, 0},
		{"never looked for", ABSENT(s.route_generation = 0; s.route_layout_id = 0), DIAGNOSTIC, 0},
		{"a registration without its layout", ABSENT(s.route_layout_id = 0), INVALID, 0},
		{"a layout without its registration", ABSENT(s.route_generation = 0), INVALID, 0},
		{"the registration of now", ABSENT(s.route_generation = 5), DIAGNOSTIC, 0},
		{"a registration younger than its event", ABSENT(s.observed_generation = 3), INVALID, 0},
		{"a registration to come", ABSENT(s.route_generation = 6), INVALID, 0},
		{"a recipe", ABSENT(s.route.recipe_id = 1), INVALID, 0},
		{"a route number", ABSENT(s.route.route_id = 1), INVALID, 0},
		{"a code", ABSENT(s.route.code = 1), INVALID, 0},
		{"a target key", ABSENT(s.route.target_vk = 1), INVALID, 0},
		{"a target scan", ABSENT(s.route.target_scan = 1), INVALID, 0},
		{"an axis", ABSENT(s.route.axis = 1), INVALID, 0},
		{"a kind", ABSENT(s.route.kind = 1), INVALID, 0},
		{"a modifier asked", ABSENT(s.route.required_modifiers = 1), INVALID, 0},
		{"a modifier held", ABSENT(s.route.effective_modifiers_lr = 1), INVALID, 0},
		{"a prefix asked", ABSENT(s.route.required_prefixes = 1), INVALID, 0},
		{"a prefix held", ABSENT(s.route.prefix_bit = 1), INVALID, 0},
		{"a dead key asked", ABSENT(s.route.required_dead_key_id = 1), INVALID, 0},
		{"a dead key opened", ABSENT(s.route.next_dead_key_id = 1), INVALID, 0},
		{"a scan too high", ABSENT(s.event.scan = 512), INVALID, 0},
		{"the highest scan", ABSENT(s.event.scan = 511), DIAGNOSTIC, 0},
		{"by a key only", ABSENT(s.event.scan = 0), DIAGNOSTIC, 0},
		UNBELIEVABLE(ABSENT())
	};
	judged(rows, COUNT(rows), 1);
}

/* What keeps the dead key from being sure of its sequence keeps it from typing. */
#define UNSURE_DEAD_KEY(base) \
	{"a repeat", WITH(base, s.event.repeat = 1), DIAGNOSTIC, 0}, \
	{"a target key", WITH(base, s.route.target_vk = 1), DIAGNOSTIC, 0}, \
	{"a target scan", WITH(base, s.route.target_scan = 1), DIAGNOSTIC, 0}, \
	{"a modifier held by the route", WITH(base, s.route.effective_modifiers_lr = 1), DIAGNOSTIC, 0}, \
	{"a modifier that is missing", WITH(base, s.route.required_modifiers = 1), DIAGNOSTIC, 0}, \
	{"a modifier it did not ask", WITH(base, s.modifiers_lr_before = s.modifiers_lr_after = 4), DIAGNOSTIC, 0}, \
	{"modifiers that changed meanwhile", WITH(base, s.modifiers_lr_after = 1), DIAGNOSTIC, 0}, \
	{"a prefix before", WITH(base, s.prefixes_before = 1), DIAGNOSTIC, 0}, \
	{"a prefix after", WITH(base, s.prefixes_after = 1), DIAGNOSTIC, 0}, \
	{"a prefix asked", WITH(base, s.route.required_prefixes = 1), DIAGNOSTIC, 0}, \
	{"a prefix held", WITH(base, s.route.prefix_bit = 1), DIAGNOSTIC, 0}, \
	{"unsupported", WITH(base, s.status = ERGOPTI_REPLAY_UNSUPPORTED), DIAGNOSTIC, 0}, \
	{"another kind", WITH(base, s.route.kind = ERGOPTI_REPLAY_PREFIX), DIAGNOSTIC, 0}

static void a_dead_key_opening(void)
{
#define NEXT(...) WITH(OPENING, s.route.required_dead_key_id = 6; \
	s.composition_before = (ErgoptiReplay_Composition){4, LAYOUT, 6}; __VA_ARGS__)
	const Fact rows[] = {
		{"a dead key", OPENING, OK, 0},
		{"after another", NEXT(), OK, 0},
		{"after one of an older registration", NEXT(s.composition_before.generation = 1), OK, 0},
		{"with the modifier it asked", WITH(OPENING, s.route.required_modifiers = 4;
			s.modifiers_lr_before = s.modifiers_lr_after = 0x20), OK, 0},
		{"no sequence opened", WITH(OPENING, s.route.next_dead_key_id = 0; s.composition_after.dead_key_id = 0), DIAGNOSTIC, 0},
		{"another sequence opened", WITH(OPENING, s.composition_after.dead_key_id = 8), DIAGNOSTIC, 0},
		{"opened in another registration", WITH(OPENING, s.composition_after.generation = 5), DIAGNOSTIC, 0},
		{"opened in another layout", WITH(OPENING, s.composition_after.layout_id = 1), DIAGNOSTIC, 0},
		{"a sequence nobody asked", WITH(OPENING, s.composition_before.dead_key_id = 1), DIAGNOSTIC, 0},
		{"a trace of a registration", WITH(OPENING, s.composition_before.generation = 1), DIAGNOSTIC, 0},
		{"a trace of a layout", WITH(OPENING, s.composition_before.layout_id = 1), DIAGNOSTIC, 0},
		{"after another sequence", NEXT(s.composition_before.dead_key_id = 5), DIAGNOSTIC, 0},
		{"after one of no registration", NEXT(s.composition_before.generation = 0), DIAGNOSTIC, 0},
		{"after one of a later registration", NEXT(s.composition_before.generation = 5), DIAGNOSTIC, 0},
		{"after one of another layout", NEXT(s.composition_before.layout_id = 1), DIAGNOSTIC, 0},
		UNSURE_DEAD_KEY(OPENING), UNBELIEVABLE(OPENING), FALSE_ROUTE(OPENING)
	};
	judged(rows, COUNT(rows), 0);
	const Fact spoken[] = {{"an opening that would type", OPENING, DIAGNOSTIC, 0}};
	judged(spoken, COUNT(spoken), 1);
}

static void a_dead_key_closing(void)
{
	const Fact rows[] = {
		{"the end of a sequence", CLOSING, OK, 2},
		{"of an older registration", WITH(CLOSING, s.composition_before.generation = 1), OK, 2},
		{"with the modifier it asked", WITH(CLOSING, s.route.required_modifiers = 2;
			s.modifiers_lr_before = s.modifiers_lr_after = 0x08), OK, 2},
		{"no sequence asked", WITH(CLOSING, s.route.required_dead_key_id = 0; s.composition_before.dead_key_id = 0), DIAGNOSTIC, 0},
		{"another one opened", WITH(CLOSING, s.route.next_dead_key_id = 1), DIAGNOSTIC, 0},
		{"another sequence", WITH(CLOSING, s.composition_before.dead_key_id = 6), DIAGNOSTIC, 0},
		{"of no registration", WITH(CLOSING, s.composition_before.generation = 0), DIAGNOSTIC, 0},
		{"of a later registration", WITH(CLOSING, s.composition_before.generation = 5), DIAGNOSTIC, 0},
		{"of another layout", WITH(CLOSING, s.composition_before.layout_id = 1), DIAGNOSTIC, 0},
		{"still open afterwards", WITH(CLOSING, s.composition_after.dead_key_id = 7), DIAGNOSTIC, 0},
		{"a registration left", WITH(CLOSING, s.composition_after.generation = 1), DIAGNOSTIC, 0},
		{"a layout left", WITH(CLOSING, s.composition_after.layout_id = 1), DIAGNOSTIC, 0},
		{"a release with a text", WITH(CLOSING, s.event.key_up = 1; s.composition_after = s.composition_before), DIAGNOSTIC, 0},
		UNSURE_DEAD_KEY(CLOSING), UNBELIEVABLE(CLOSING), FALSE_ROUTE(CLOSING)
	};
	judged(rows, COUNT(rows), 1);
	const Fact silent[] = {
		{"an end without a text", CLOSING, OK, 0},
		{"a release that changes nothing", WITH(CLOSING, s.event.key_up = 1; s.composition_after = s.composition_before), OK, 0},
		{"a release outside any sequence", WITH(CLOSING, s.event.key_up = 1;
			s.composition_before = (ErgoptiReplay_Composition){0}), OK, 0},
		{"a release that ends a sequence", WITH(CLOSING, s.event.key_up = 1), DIAGNOSTIC, 0},
		{"a release under a prefix", WITH(CLOSING, s.event.key_up = 1; s.composition_after = s.composition_before;
			s.prefixes_before = 1), DIAGNOSTIC, 0}
	};
	judged(silent, COUNT(silent), 0);
}

/* Each modifier goes out as itself, by its name or by its place. */
static void each_modifier(void)
{
	static const struct { uint16_t vk, scan; uint8_t side; } sides[] = {
		{0xA2, 0x01D, 0x01}, {0xA3, 0x11D, 0x02}, {0xA4, 0x038, 0x04}, {0xA5, 0x138, 0x08},
		{0xA0, 0x02A, 0x10}, {0xA1, 0x036, 0x20}, {0x5B, 0x15B, 0x40}, {0x5C, 0x15C, 0x80}
	};
	for (size_t index = 0; index < COUNT(sides); ++index)
		for (int by_scan = 0; by_scan < 2; ++by_scan)
			for (int up = 0; up < 2; ++up) {
				ROW("side %02x, by scan %d, up %d", sides[index].side, by_scan, up);
				uint8_t side = sides[index].side;
				ErgoptiReplay_Snapshot sound = WITH(MODIFIER, s.event.vk = sides[index].vk; s.event.scan = sides[index].scan;
					s.event.key_up = (uint8_t)up; s.route.effective_modifiers_lr = side;
					s.modifiers_lr_before = up ? side : 0; s.modifiers_lr_after = up ? 0 : side;
					s.route.axis = by_scan ? ERGOPTI_REPLAY_SCAN : ERGOPTI_REPLAY_VK;
					s.route.code = by_scan ? sides[index].scan : sides[index].vk;
					s.route.target_scan = by_scan ? sides[index].scan : 0; s.route.target_vk = by_scan ? 0 : sides[index].vk);
				begin();
				CHECK(plan(&sound, 0) == OK);
				ErgoptiOutput_Unit unit = {0};
				uint32_t count = 0, dispatchable = 0;
				CHECK(ErgoptiOutput_Inspect(&g_state, OWNER, &g_key, &unit, 1, &count, &dispatchable) == OK);
				CHECK(count == 1 && dispatchable == 1);
				CHECK(unit.kind == ERGOPTI_OUTPUT_NATIVE_EDGE && unit.key_up == up && unit.repeat == 0 && unit.utf16 == 0);
				CHECK(unit.scan == (by_scan ? sides[index].scan : 0) && unit.vk == (by_scan ? 0 : sides[index].vk));
				const Fact rows[] = {
					{"one that becomes another key", WITH(sound, if (by_scan) s.route.target_scan ^= 1; else s.route.target_vk ^= 1), DIAGNOSTIC, 0},
					{"the place of another side", WITH(sound, s.route.effective_modifiers_lr = side == 0x80 ? 0x01 : (uint8_t)(side << 1);
						s.modifiers_lr_before = 0; s.modifiers_lr_after = s.route.effective_modifiers_lr), DIAGNOSTIC, 0},
					{"both sides at once", WITH(sound, s.route.effective_modifiers_lr = 0xFF), DIAGNOSTIC, 0},
					{"held by another key too", WITH(sound, s.modifiers_lr_before = s.modifiers_lr_after = side), OK, 0},
					{"another side moved", WITH(sound, s.modifiers_lr_before = side; s.modifiers_lr_after = 0xFF), OK, 0}
				};
				judged(rows, COUNT(rows), 0);
			}
	const Fact rows[] = {
		{"a remapped key", WITH(MODIFIER, s.route.code = s.event.scan = 0x3A), DIAGNOSTIC, 0},
		{"a repeat of a held one", WITH(MODIFIER, s.event.repeat = 1; s.modifiers_lr_before = 0x10), OK, 0},
		{"a target nobody has", WITH(MODIFIER, s.route.required_modifiers = 1), DIAGNOSTIC, 0},
		UNBELIEVABLE(MODIFIER), FALSE_ROUTE(MODIFIER)
	};
	judged(rows, COUNT(rows), 0);
	/* A repeat that does press it goes out as a repeat. */
	ROW("a repeat that presses");
	const ErgoptiReplay_Snapshot repeated = WITH(MODIFIER, s.event.repeat = 1);
	const ErgoptiOutput_Unit wanted = {.scan = 0x2A, .kind = ERGOPTI_OUTPUT_NATIVE_EDGE, .repeat = 1};
	ErgoptiOutput_Unit unit;
	uint32_t count = 0, dispatchable = 0;
	begin();
	CHECK(plan(&repeated, 0) == OK);
	CHECK(ErgoptiOutput_Inspect(&g_state, OWNER, &g_key, &unit, 1, &count, &dispatchable) == OK);
	CHECK(count == 1 && memcmp(&unit, &wanted, sizeof(wanted)) == 0);
	const Fact spoken[] = {{"a modifier with a text", MODIFIER, INVALID, 0}};
	judged(spoken, COUNT(spoken), 1);
}

/* ======================== */
/* ======= 2/ Text ======= */
/* ======================== */

static void only_whole_characters(void)
{
	static const struct { const char *what; uint16_t text[4]; uint32_t length; bool sound; } rows[] = {
		{"before the pairs", {0xD7FF}, 1, true}, {"after the pairs", {0xE000}, 1, true},
		{"the last unit", {0xFFFF}, 1, true}, {"a zero", {0}, 1, true},
		{"the first pair", {0xD800, 0xDC00}, 2, true}, {"the last pair", {0xDBFF, 0xDFFF}, 2, true},
		{"two pairs", {0xD83D, 0xDE00, 0xD83D, 0xDE01}, 4, true}, {"a pair and a letter", {0xD83D, 0xDE00, 'a'}, 3, true},
		{"half a pair", {0xD800}, 1, false}, {"half a pair at the end", {'a', 0xDBFF}, 2, false},
		{"the second half alone", {0xDC00}, 1, false}, {"the last second half alone", {0xDFFF}, 1, false},
		{"two second halves", {0xDC00, 0xDC00}, 2, false},
		{"a pair cut by a letter", {0xD800, 'a'}, 2, false}, {"two first halves", {0xD800, 0xDBFF}, 2, false},
		{"a pair cut by the next plane", {0xD800, 0xE000}, 2, false}, {"a wrong half after a pair", {0xD83D, 0xDE00, 0xDE00}, 3, false}
	};
	for (size_t index = 0; index < COUNT(rows); ++index)
		for (int closing = 0; closing < 2; ++closing) {
			ROW("%s", rows[index].what);
			begin();
			int32_t answer = ErgoptiOutput_Plan(&g_state, OWNER, 1, 1, &g_routes, closing ? &CLOSING : &CHARACTER,
				rows[index].text, rows[index].length, 1, &g_key);
			CHECK(answer == (rows[index].sound ? OK : INVALID));
			if (!rows[index].sound) continue;
			ErgoptiOutput_Unit units[8];
			uint32_t count = 0, dispatchable = 0;
			CHECK(ErgoptiOutput_Inspect(&g_state, OWNER, &g_key, units, 8, &count, &dispatchable) == OK);
			CHECK(count == rows[index].length * 2);
			for (uint32_t unit = 0; unit < count; ++unit) {
				const ErgoptiOutput_Unit wanted = {.utf16 = rows[index].text[unit / 2], .kind = ERGOPTI_OUTPUT_UNICODE,
					.key_up = (uint8_t)(unit % 2)};
				CHECK(memcmp(&units[unit], &wanted, sizeof(wanted)) == 0);
			}
		}
	end();
}

static void the_longest_text(void)
{
	static uint16_t text[ERGOPTI_OUTPUT_MAX_UTF16 + 1];
	static ErgoptiOutput_Unit units[ERGOPTI_OUTPUT_MAX_UNITS];
	for (size_t index = 0; index < COUNT(text); ++index) text[index] = (uint16_t)('a' + index % 26);
	begin();
	CHECK(ErgoptiOutput_Plan(&g_state, OWNER, 1, 1, &g_routes, &CHARACTER, text, 1025, 1, &g_key) == ERGOPTI_OUTPUT_CAPACITY);
	CHECK(ErgoptiOutput_Plan(&g_state, OWNER, 1, 1, &g_routes, &CHARACTER, text, 1024, 1, &g_key) == OK);
	uint32_t count = 0, dispatchable = 0;
	CHECK(ErgoptiOutput_Inspect(&g_state, OWNER, &g_key, units, 2048, &count, &dispatchable) == OK);
	CHECK(count == 2048 && units[2047].utf16 == text[1023] && units[2047].key_up == 1);
	end();
}

/* ============================== */
/* ======= 3/ One plan ======= */
/* ============================== */

static void a_plan_that_is_refused(void)
{
	const ErgoptiReplay_Snapshot *sound = &CHARACTER;
	const struct { const char *what; uint64_t owner, token, sequence; const ErgoptiReplay_Snapshot *snapshot;
		const uint16_t *text; uint8_t complete; bool key; int32_t answer; } rows[] = {
		{"no owner", 0, 1, 1, sound, TEXT, 1, true, INVALID},
		{"somebody else", OWNER + 1, 1, 1, sound, TEXT, 1, true, ERGOPTI_OUTPUT_WRONG_OWNER},
		{"no token", OWNER, 0, 1, sound, TEXT, 1, true, INVALID},
		{"no sequence", OWNER, 1, 0, sound, TEXT, 1, true, INVALID},
		{"no event", OWNER, 1, 1, NULL, TEXT, 1, true, INVALID},
		{"no text", OWNER, 1, 1, sound, NULL, 1, true, INVALID},
		{"an unknown answer", OWNER, 1, 1, sound, TEXT, 2, true, INVALID},
		{"no key", OWNER, 1, 1, sound, TEXT, 1, false, INVALID}
	};
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		begin();
		static ErgoptiOutput_State before;
		before = g_state;
		CHECK(ErgoptiOutput_Plan(&g_state, rows[index].owner, rows[index].token, rows[index].sequence, &g_routes,
			rows[index].snapshot, rows[index].text, 1, rows[index].complete, rows[index].key ? &g_key : NULL) == rows[index].answer);
		CHECK(memcmp(&g_state, &before, sizeof(before)) == 0);
	}
	ROW("the routes of the plan");
	begin();
	CHECK(ErgoptiOutput_Plan(&g_state, OWNER, 1, 1, NULL, sound, TEXT, 1, 1, &g_key) == INVALID);
	ErgoptiReplay_State copy = g_routes;
	CHECK(ErgoptiOutput_Plan(&g_state, OWNER, 1, 1, &copy, sound, TEXT, 1, 1, &g_key) == INVALID);
	for (int field = 0; field < 3; ++field) {
		ErgoptiReplay_State broken = g_routes;
		broken.storage_owner = (uintptr_t)&broken;
		if (field == 0) broken.initialized = 0;
		if (field == 1) broken.owner = OWNER + 1;
		if (field == 2) broken.route_count = 0;
		CHECK(ErgoptiOutput_Plan(&g_state, OWNER, 1, 1, &broken, sound, TEXT, 1, 1, &g_key) == INVALID);
	}
	/* The answers may not fall on what the plan reads. */
	CHECK(ErgoptiOutput_Plan((ErgoptiOutput_State *)&g_routes, OWNER, 1, 1, &g_routes, sound, TEXT, 1, 1, &g_key) == INVALID);
	CHECK(ErgoptiOutput_Plan(&g_state, OWNER, 1, 1, &g_routes, sound, TEXT, 1, 1, (ErgoptiOutput_Key *)&g_routes) == INVALID);
	/* Without its cohort, a sound plan is only told. */
	CHECK(ErgoptiOutput_Plan(&g_state, OWNER, 1, 1, &g_routes, sound, TEXT, 1, 0, &g_key) == DIAGNOSTIC);
	end();
}

/* One plan at a time, each younger than the last. */
static void one_plan_after_another(void)
{
	begin();
	CHECK(ErgoptiOutput_Plan(&g_state, OWNER, 9, 10, &g_routes, &CHARACTER, TEXT, 1, 1, &g_key) == OK);
	CHECK(g_key.token == 9 && g_key.sequence == 10 && g_key.plan_id == 1);
	ErgoptiOutput_Key first = g_key, key = {0};
	CHECK(ErgoptiOutput_Plan(&g_state, OWNER, 9, 11, &g_routes, &CHARACTER, TEXT, 1, 1, &key) == ERGOPTI_OUTPUT_BUSY);
	CHECK(ErgoptiOutput_Cancel(&g_state, OWNER, &first) == OK);
	CHECK(ErgoptiOutput_Cancel(&g_state, OWNER, &first) == ERGOPTI_OUTPUT_STALE);
	CHECK(ErgoptiOutput_Plan(&g_state, OWNER, 9, 10, &g_routes, &CHARACTER, TEXT, 1, 1, &key) == ERGOPTI_OUTPUT_STALE);
	CHECK(ErgoptiOutput_Plan(&g_state, OWNER, 9, 9, &g_routes, &CHARACTER, TEXT, 1, 1, &key) == ERGOPTI_OUTPUT_STALE);
	CHECK(ErgoptiOutput_Plan(&g_state, OWNER, 9, 11, &g_routes, &CHARACTER, TEXT, 1, 1, &key) == OK);
	CHECK(key.plan_id == 2 && key.sequence == 11);
	/* Each part of the key counts. */
	for (int part = 0; part < 3; ++part) {
		ErgoptiOutput_Key wrong = key;
		if (part == 0) ++wrong.token;
		if (part == 1) ++wrong.sequence;
		if (part == 2) ++wrong.plan_id;
		CHECK(ErgoptiOutput_Cancel(&g_state, OWNER, &wrong) == ERGOPTI_OUTPUT_STALE);
	}
	CHECK(ErgoptiOutput_Cancel(&g_state, OWNER, NULL) == INVALID);
	CHECK(ErgoptiOutput_Cancel(&g_state, OWNER + 1, &key) == ERGOPTI_OUTPUT_WRONG_OWNER);
	CHECK(ErgoptiOutput_Cancel(&g_state, 0, &key) == INVALID);
	CHECK(ErgoptiOutput_Cancel(NULL, OWNER, &key) == INVALID);
	CHECK(ErgoptiOutput_Cancel(&g_state, OWNER, &key) == OK);
	/* The last number is never given twice. */
	g_state.next_plan_id = UINT64_MAX;
	CHECK(ErgoptiOutput_Plan(&g_state, OWNER, 9, 12, &g_routes, &CHARACTER, TEXT, 1, 1, &key) == ERGOPTI_OUTPUT_STALE);
	g_state.next_plan_id = UINT64_MAX - 1;
	CHECK(ErgoptiOutput_Plan(&g_state, OWNER, 9, 12, &g_routes, &CHARACTER, TEXT, 1, 1, &key) == OK);
	CHECK(key.plan_id == UINT64_MAX);
	end();
}

static void only_a_new_state(void)
{
	static ErgoptiOutput_State state;
	CHECK(ErgoptiOutput_Initialize(NULL, OWNER) == INVALID);
	CHECK(ErgoptiOutput_Initialize(&state, 0) == INVALID);
	for (int field = 0; field < 5; ++field) {
		ROW("field %d", field);
		memset(&state, 0, sizeof(state));
		if (field == 0) state.owner = 1;
		if (field == 1) state.active = 1;
		if (field == 2) state.next_plan_id = 1;
		if (field == 3) state.last_sequence = 1;
		if (field == 4) state.initialized = 1;
		CHECK(ErgoptiOutput_Initialize(&state, OWNER) == (field == 4 ? ERGOPTI_OUTPUT_ALREADY_INITIALIZED : INVALID));
	}
	memset(&state, 0, sizeof(state));
	state.count = 5;
	uint32_t count, dispatchable;
	ErgoptiOutput_Key key = {0};
	CHECK(ErgoptiOutput_Inspect(&state, OWNER, &key, NULL, 0, &count, &dispatchable) == ERGOPTI_OUTPUT_NOT_INITIALIZED);
	CHECK(ErgoptiOutput_Initialize(&state, OWNER) == OK);
	static const ErgoptiOutput_State wanted = {.owner = OWNER, .initialized = 1};
	CHECK(memcmp(&state, &wanted, sizeof(wanted)) == 0);
	/* No plan yet: even a key of zeros opens nothing. */
	CHECK(ErgoptiOutput_Inspect(&state, OWNER, &key, NULL, 0, &count, &dispatchable) == ERGOPTI_OUTPUT_STALE);
}

/* ================================= */
/* ======= 4/ Sending, once ======= */
/* ================================= */

static const uint16_t WORD[] = {'o', 'k'};
static void ready(void)
{
	begin();
	CHECK(ErgoptiOutput_Plan(&g_state, OWNER, 1, 1, &g_routes, &CHARACTER, WORD, 2, 1, &g_key) == OK);
}

/* A new plan owes nothing to the attempts of the one before. */
static void a_plan_starts_without_an_attempt(void)
{
	ErgoptiOutput_Unit units[4];
	uint32_t count = 0;
	uint64_t attempt = 0;
	ErgoptiReplay_Event edge;
	ready();
	CHECK(ErgoptiOutput_BeginAttempt(&g_state, OWNER, &g_key, units, 4, &count, &attempt) == OK);
	CHECK(ErgoptiOutput_Acknowledge(&g_state, OWNER, &g_key, attempt, 4) == OK);
	CHECK(ErgoptiOutput_Consume(&g_state, OWNER, &g_key, &edge) == OK);
	CHECK(g_state.attempt_id == 1 && g_state.accepted == 4 && g_state.active == 0);
	/* Even one left open would not keep the next key waiting. */
	g_state.attempting = 1;
	g_state.attempt_count = 4;
	CHECK(ErgoptiOutput_Plan(&g_state, OWNER, 2, 2, &g_routes, &CHARACTER, WORD, 1, 1, &g_key) == OK);
	CHECK(g_state.active == 1 && g_state.dispatchable == 1 && g_state.attempting == 0);
	CHECK(g_state.attempt_id == 0 && g_state.attempt_count == 0 && g_state.accepted == 0 && g_state.count == 2);
	/* The number of the attempts goes on. */
	CHECK(ErgoptiOutput_BeginAttempt(&g_state, OWNER, &g_key, units, 4, &count, &attempt) == OK);
	CHECK(attempt == 2 && count == 2);
	end();
}

/* Only the owner of the plan of now may send it: a refusal hands out nothing. */
static void who_may_send(void)
{
	ready();
	static ErgoptiOutput_State before, blank;
	const ErgoptiOutput_Key old = {g_key.token, g_key.sequence, g_key.plan_id + 1};
	const struct { const char *what; ErgoptiOutput_State *state; uint64_t owner; const ErgoptiOutput_Key *key; int32_t answer; } rows[] = {
		{"no state", NULL, OWNER, &g_key, INVALID},
		{"before its start", &blank, OWNER, &g_key, ERGOPTI_OUTPUT_NOT_INITIALIZED},
		{"no owner", &g_state, 0, &g_key, INVALID},
		{"somebody else", &g_state, OWNER + 1, &g_key, ERGOPTI_OUTPUT_WRONG_OWNER},
		{"no key", &g_state, OWNER, NULL, INVALID},
		{"another plan", &g_state, OWNER, &old, ERGOPTI_OUTPUT_STALE}
	};
	before = g_state;
	for (size_t index = 0; index < COUNT(rows); ++index) {
		ROW("%s", rows[index].what);
		ErgoptiOutput_Unit units[4];
		memset(units, 0xAA, sizeof(units));
		uint32_t count = 99;
		uint64_t attempt = 99;
		CHECK(ErgoptiOutput_BeginAttempt(rows[index].state, rows[index].owner, rows[index].key, units, 4, &count, &attempt) ==
			rows[index].answer);
		CHECK(count == 99 && attempt == 99 && units[0].utf16 == 0xAAAA);
		CHECK(memcmp(&g_state, &before, sizeof(before)) == 0);
	}
	end();
}

static void only_what_is_left_is_sent(void)
{
	ErgoptiOutput_Unit units[4];
	uint32_t count = 99;
	uint64_t attempt = 99;
	ErgoptiReplay_Event edge;
	ready();
	CHECK(ErgoptiOutput_BeginAttempt(&g_state, OWNER, &g_key, units, 3, &count, &attempt) == ERGOPTI_OUTPUT_CAPACITY);
	CHECK(ErgoptiOutput_BeginAttempt(&g_state, OWNER, &g_key, NULL, 4, &count, &attempt) == INVALID);
	CHECK(ErgoptiOutput_BeginAttempt(&g_state, OWNER, &g_key, units, 4, NULL, &attempt) == INVALID);
	CHECK(ErgoptiOutput_BeginAttempt(&g_state, OWNER, &g_key, units, 4, &count, NULL) == INVALID);
	CHECK(count == 99 && attempt == 99);
	CHECK(ErgoptiOutput_Acknowledge(&g_state, OWNER, &g_key, 0, 0) == ERGOPTI_OUTPUT_STALE);
	CHECK(ErgoptiOutput_Consume(&g_state, OWNER, &g_key, &edge) == ERGOPTI_OUTPUT_DEBT);
	CHECK(ErgoptiOutput_BeginAttempt(&g_state, OWNER, &g_key, units, 4, &count, &attempt) == OK);
	CHECK(count == 4 && attempt == 1 && units[0].utf16 == 'o' && units[3].utf16 == 'k');
	CHECK(ErgoptiOutput_BeginAttempt(&g_state, OWNER, &g_key, units, 4, &count, &attempt) == ERGOPTI_OUTPUT_BUSY);
	/* Nothing sent yet, but it may be on its way. */
	CHECK(ErgoptiOutput_Cancel(&g_state, OWNER, &g_key) == ERGOPTI_OUTPUT_DEBT);
	CHECK(ErgoptiOutput_Acknowledge(&g_state, OWNER, &g_key, 1, 5) == INVALID);
	CHECK(ErgoptiOutput_Acknowledge(&g_state, OWNER, &g_key, 2, 1) == ERGOPTI_OUTPUT_STALE);
	CHECK(ErgoptiOutput_Acknowledge(&g_state, OWNER, &g_key, 1, 1) == OK);
	CHECK(ErgoptiOutput_Acknowledge(&g_state, OWNER, &g_key, 1, 1) == ERGOPTI_OUTPUT_STALE);
	CHECK(ErgoptiOutput_Cancel(&g_state, OWNER, &g_key) == ERGOPTI_OUTPUT_DEBT);
	CHECK(ErgoptiOutput_Consume(&g_state, OWNER, &g_key, &edge) == ERGOPTI_OUTPUT_DEBT);
	CHECK(ErgoptiOutput_BeginAttempt(&g_state, OWNER, &g_key, units, 2, &count, &attempt) == ERGOPTI_OUTPUT_CAPACITY);
	CHECK(ErgoptiOutput_BeginAttempt(&g_state, OWNER, &g_key, units, 3, &count, &attempt) == OK);
	/* The letter was pressed: its release comes first. */
	CHECK(count == 3 && attempt == 2 && units[0].utf16 == 'o' && units[0].key_up == 1 && units[1].utf16 == 'k');
	CHECK(ErgoptiOutput_Acknowledge(&g_state, OWNER, &g_key, 2, 0) == OK);
	CHECK(ErgoptiOutput_BeginAttempt(&g_state, OWNER, &g_key, units, 3, &count, &attempt) == OK && attempt == 3 && count == 3);
	CHECK(ErgoptiOutput_Consume(&g_state, OWNER, &g_key, &edge) == ERGOPTI_OUTPUT_DEBT);
	CHECK(ErgoptiOutput_Acknowledge(&g_state, OWNER, &g_key, 3, 3) == OK);
	CHECK(ErgoptiOutput_BeginAttempt(&g_state, OWNER, &g_key, units, 4, &count, &attempt) == ERGOPTI_OUTPUT_DEBT);
	CHECK(ErgoptiOutput_Consume(&g_state, OWNER, &g_key, NULL) == INVALID);
	CHECK(ErgoptiOutput_Consume(&g_state, OWNER, &g_key, &edge) == OK);
	CHECK(edge.vk == 0x41 && edge.scan == 0x1E && edge.source_id == 3);
	CHECK(ErgoptiOutput_Consume(&g_state, OWNER, &g_key, &edge) == ERGOPTI_OUTPUT_STALE);
	/* The last attempt number is never given twice. */
	ready();
	g_state.next_attempt_id = UINT64_MAX;
	CHECK(ErgoptiOutput_BeginAttempt(&g_state, OWNER, &g_key, units, 4, &count, &attempt) == ERGOPTI_OUTPUT_STALE);
	end();
}

/* A diagnosis is looked at, and nothing else. */
static void a_diagnosis_is_never_sent(void)
{
	ErgoptiOutput_Unit units[4];
	ErgoptiOutput_Win32Input packets[4];
	uint32_t count = 99, dispatchable = 99;
	uint64_t attempt = 99;
	ErgoptiReplay_Event edge;
	begin();
	CHECK(ErgoptiOutput_Plan(&g_state, OWNER, 1, 1, &g_routes, &CHARACTER, WORD, 2, 0, &g_key) == DIAGNOSTIC);
	CHECK(ErgoptiOutput_BeginAttempt(&g_state, OWNER, &g_key, units, 4, &count, &attempt) == DIAGNOSTIC);
	CHECK(ErgoptiOutput_SerializeAttempt(&g_state, OWNER, &g_key, 1, packets, 4, &count) == DIAGNOSTIC);
	CHECK(ErgoptiOutput_Acknowledge(&g_state, OWNER, &g_key, 1, 0) == DIAGNOSTIC);
	CHECK(ErgoptiOutput_Consume(&g_state, OWNER, &g_key, &edge) == DIAGNOSTIC);
	CHECK(count == 99 && attempt == 99);
	CHECK(ErgoptiOutput_Inspect(&g_state, OWNER, &g_key, units, 3, &count, &dispatchable) == ERGOPTI_OUTPUT_CAPACITY);
	CHECK(count == 4 && dispatchable == 0);
	CHECK(ErgoptiOutput_Inspect(&g_state, OWNER, &g_key, NULL, 1, &count, &dispatchable) == INVALID);
	CHECK(ErgoptiOutput_Inspect(&g_state, OWNER, &g_key, units, 4, NULL, &dispatchable) == INVALID);
	CHECK(ErgoptiOutput_Inspect(&g_state, OWNER, &g_key, units, 4, &count, NULL) == INVALID);
	CHECK(ErgoptiOutput_Inspect(&g_state, OWNER, &g_key, units, 4, &count, &dispatchable) == OK);
	CHECK(units[2].utf16 == 'k' && units[2].kind == ERGOPTI_OUTPUT_UNICODE);
	CHECK(ErgoptiOutput_Cancel(&g_state, OWNER, &g_key) == OK);
	end();
}

/* What each retained unit becomes for Windows. */
static void the_packets(void)
{
	const ErgoptiOutput_Unit sound[] = {
		{.kind = ERGOPTI_OUTPUT_UNICODE, .utf16 = 0x20AC}, {.kind = ERGOPTI_OUTPUT_UNICODE, .utf16 = 0x20AC, .key_up = 1},
		{.kind = ERGOPTI_OUTPUT_NATIVE_EDGE, .vk = 0xFF}, {.kind = ERGOPTI_OUTPUT_NATIVE_EDGE, .vk = 0xA0, .key_up = 1},
		{.kind = ERGOPTI_OUTPUT_NATIVE_EDGE, .scan = 0x2A}, {.kind = ERGOPTI_OUTPUT_NATIVE_EDGE, .scan = 0x1FF, .key_up = 1},
		{.kind = ERGOPTI_OUTPUT_NATIVE_EDGE, .scan = 0x2A, .repeat = 1}
	};
	static const struct { uint16_t vk, scan; uint32_t flags; } wanted[] = {
		{0, 0x20AC, 4}, {0, 0x20AC, 6}, {0xFF, 0, 0}, {0xA0, 0, 2}, {0, 0x2A, 8}, {0, 0xFF, 11}, {0, 0x2A, 8}
	};
	const ErgoptiOutput_Unit unsound[] = {
		{.kind = 0, .utf16 = 'a'}, {.kind = 3, .vk = 1}, {.kind = ERGOPTI_OUTPUT_UNICODE, .vk = 1}, {.kind = ERGOPTI_OUTPUT_UNICODE, .scan = 1},
		{.kind = ERGOPTI_OUTPUT_UNICODE, .key_up = 2}, {.kind = ERGOPTI_OUTPUT_UNICODE, .repeat = 2},
		{.kind = ERGOPTI_OUTPUT_UNICODE, .key_up = 1, .repeat = 1}, {.kind = ERGOPTI_OUTPUT_UNICODE, .reserved = 1},
		{.kind = ERGOPTI_OUTPUT_NATIVE_EDGE}, {.kind = ERGOPTI_OUTPUT_NATIVE_EDGE, .utf16 = 1, .vk = 1},
		{.kind = ERGOPTI_OUTPUT_NATIVE_EDGE, .vk = 256}, {.kind = ERGOPTI_OUTPUT_NATIVE_EDGE, .scan = 512 + 1},
		{.kind = ERGOPTI_OUTPUT_NATIVE_EDGE, .scan = 0x100}, {.kind = ERGOPTI_OUTPUT_NATIVE_EDGE, .vk = 1, .scan = 1}
	};
	ErgoptiOutput_Unit units[8];
	uint32_t count = 0;
	uint64_t attempt = 0;
	ready();
	/* The plan never makes all of these itself: they stand where it keeps its own. */
	memcpy(g_state.units, sound, sizeof(sound));
	g_state.count = COUNT(sound);
	CHECK(ErgoptiOutput_BeginAttempt(&g_state, OWNER, &g_key, units, 8, &count, &attempt) == OK);
	ErgoptiOutput_Win32Input packets[8];
	memset(packets, 0xAA, sizeof(packets));
	count = 99;
	CHECK(ErgoptiOutput_SerializeAttempt(&g_state, OWNER, &g_key, attempt, packets, 7, &count) == OK);
	CHECK(count == 7);
	for (size_t index = 0; index < COUNT(wanted); ++index) {
		ROW("packet %zu", index);
		const ErgoptiOutput_Win32Input packet = {.type = 1, .vk = wanted[index].vk, .scan = wanted[index].scan,
			.flags = wanted[index].flags, .extra_info = 0x4552475054524D31ull};
		CHECK(memcmp(&packets[index], &packet, sizeof(packet)) == 0);
	}
	ROW("past the last");
	CHECK(packets[7].type == 0xAAAAAAAAu);
	/* What was sent already is not sent again. */
	CHECK(ErgoptiOutput_Acknowledge(&g_state, OWNER, &g_key, attempt, 5) == OK);
	CHECK(ErgoptiOutput_BeginAttempt(&g_state, OWNER, &g_key, units, 8, &count, &attempt) == OK);
	CHECK(ErgoptiOutput_SerializeAttempt(&g_state, OWNER, &g_key, attempt, packets, 2, &count) == OK && count == 2);
	CHECK(packets[0].flags == 11 && packets[1].flags == 8);
	for (size_t index = 0; index < COUNT(unsound); ++index) {
		ROW("unsound %zu", index);
		/* One unit alone is false, the first or the last: nothing of the other goes out. */
		for (int place = 5; place < 7; ++place) {
			g_state.units[5] = sound[5];
			g_state.units[6] = sound[6];
			g_state.units[place] = unsound[index];
			memset(packets, 0xAA, sizeof(packets));
			count = 99;
			CHECK(ErgoptiOutput_SerializeAttempt(&g_state, OWNER, &g_key, attempt, packets, 2, &count) == INVALID);
			CHECK(count == 99 && packets[0].type == 0xAAAAAAAAu && packets[1].type == 0xAAAAAAAAu);
		}
	}
	end();
}

static void packets_that_are_refused(void)
{
	ErgoptiOutput_Unit units[4];
	/* Room on each side of the packets and of the state, to touch their ends. */
	static struct { ErgoptiOutput_Win32Input before[4]; ErgoptiOutput_State state; ErgoptiOutput_Win32Input after[4]; } room;
	ErgoptiOutput_Win32Input packets[5];
	uint32_t count = 0;
	uint64_t attempt = 0;
	ready();
	ErgoptiOutput_State *state = &room.state;
	*state = g_state;
	CHECK(ErgoptiOutput_SerializeAttempt(state, OWNER, &g_key, 0, packets, 4, &count) == ERGOPTI_OUTPUT_STALE);
	CHECK(ErgoptiOutput_BeginAttempt(state, OWNER, &g_key, units, 4, &count, &attempt) == OK);
#define SERIALIZED(packets, capacity, count) ErgoptiOutput_SerializeAttempt(state, OWNER, &g_key, attempt, packets, capacity, count)
	CHECK(ErgoptiOutput_SerializeAttempt(state, OWNER + 1, &g_key, attempt, packets, 4, &count) == ERGOPTI_OUTPUT_WRONG_OWNER);
	CHECK(ErgoptiOutput_SerializeAttempt(state, OWNER, &g_key, 0, packets, 4, &count) == ERGOPTI_OUTPUT_STALE);
	CHECK(ErgoptiOutput_SerializeAttempt(state, OWNER, &g_key, attempt + 1, packets, 4, &count) == ERGOPTI_OUTPUT_STALE);
	CHECK(SERIALIZED(NULL, 4, &count) == INVALID);
	CHECK(SERIALIZED(packets, 4, NULL) == INVALID);
	CHECK(SERIALIZED(packets, 3, &count) == ERGOPTI_OUTPUT_CAPACITY);
	CHECK(SERIALIZED(packets, 2049, &count) == INVALID);
	CHECK(SERIALIZED(packets, 2048, &count) == OK);
	/* Next to the state on either side, but not over it. */
	CHECK(SERIALIZED(room.before, 4, &count) == OK);
	CHECK(SERIALIZED(room.after, 4, &count) == OK);
	CHECK(SERIALIZED((ErgoptiOutput_Win32Input *)((char *)room.before + 8), 4, &count) == INVALID);
	CHECK(SERIALIZED((ErgoptiOutput_Win32Input *)((char *)(state + 1) - 8), 4, &count) == INVALID);
	CHECK(SERIALIZED((ErgoptiOutput_Win32Input *)state, 4, &count) == INVALID);
	CHECK(SERIALIZED(packets, 4, (uint32_t *)&state->count) == INVALID);
	CHECK(SERIALIZED(packets, 4, (uint32_t *)&g_key) == INVALID);
	CHECK(SERIALIZED((ErgoptiOutput_Win32Input *)&g_key, 4, &count) == INVALID);
	CHECK(SERIALIZED(packets, 4, (uint32_t *)&packets[3]) == INVALID);
	/* The four packets it writes, not the room it was given. */
	CHECK(SERIALIZED(packets, 5, (uint32_t *)&packets[4]) == OK);
	CHECK(SERIALIZED((ErgoptiOutput_Win32Input *)(UINTPTR_MAX - 15), 4, &count) == INVALID);
	CHECK(SERIALIZED(packets, 4, (uint32_t *)(UINTPTR_MAX - 1)) == INVALID);
	/* A state that contradicts itself sends nothing. */
	for (int field = 0; field < 4; ++field) {
		ROW("field %d", field);
		*state = g_state;
		CHECK(ErgoptiOutput_BeginAttempt(state, OWNER, &g_key, units, 4, &count, &attempt) == OK);
		if (field == 0) state->count = state->attempt_count = 2049;
		if (field == 1) state->accepted = 4, state->attempt_count = 0;
		if (field == 2) state->attempt_count = 3;
		if (field == 3) state->accepted = 5, state->attempt_count = (uint32_t)-1;
		CHECK(SERIALIZED(packets, 2048, &count) == INVALID);
	}
	ROW("the most units");
	*state = g_state;
	state->count = 2048;
	static ErgoptiOutput_Unit many[2048];
	static ErgoptiOutput_Win32Input packed[2048];
	for (int index = 0; index < 2048; ++index) state->units[index] = g_state.units[0];
	CHECK(ErgoptiOutput_BeginAttempt(state, OWNER, &g_key, many, 2048, &count, &attempt) == OK);
	CHECK(SERIALIZED(packed, 2048, &count) == OK && count == 2048);
	end();
}

/* A state may stand anywhere the host gives memory, at its lowest addresses too. */
static void a_state_in_low_memory(void)
{
	ErgoptiOutput_Unit units[4];
	ErgoptiOutput_Win32Input packets[4];
	uint32_t count = 0;
	uint64_t attempt = 0;
	/* The kernel says how low: some hosts keep more of the first pages for themselves. */
	static const uintptr_t lowest[] = {0x1000, 0x10000};
	void *room = MAP_FAILED;
	for (size_t index = 0; index < COUNT(lowest) && room == MAP_FAILED; ++index)
		room = mmap((void *)lowest[index], sizeof(ErgoptiOutput_State), PROT_READ | PROT_WRITE,
			MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED_NOREPLACE, -1, 0);
	CHECK(room != MAP_FAILED);
	ErgoptiOutput_State *state = room;
	ready();
	*state = g_state;
	CHECK(ErgoptiOutput_BeginAttempt(state, OWNER, &g_key, units, 4, &count, &attempt) == OK);
	CHECK(SERIALIZED(packets, 4, &count) == OK && count == 4 && packets[0].scan == 'o' && packets[3].scan == 'k');
	CHECK(munmap(room, sizeof(ErgoptiOutput_State)) == 0);
	end();
}

static const CCase tests[] = {
		{"a character", a_character},
		{"each side held", each_side_held},
		{"a key without a route", a_key_without_a_route},
		{"a dead key opening", a_dead_key_opening},
		{"a dead key closing", a_dead_key_closing},
		{"each modifier", each_modifier},
		{"only whole characters", only_whole_characters},
		{"the longest text", the_longest_text},
		{"a plan that is refused", a_plan_that_is_refused},
		{"one plan after another", one_plan_after_another},
		{"only a new state", only_a_new_state},
		{"a plan starts without an attempt", a_plan_starts_without_an_attempt},
		{"who may send", who_may_send},
		{"only what is left is sent", only_what_is_left_is_sent},
		{"a diagnosis is never sent", a_diagnosis_is_never_sent},
		{"the packets", the_packets},
		{"packets that are refused", packets_that_are_refused},
		{"a state in low memory", a_state_in_low_memory}
	};
RUN_CASES(tests)
