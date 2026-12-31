// tools/coverage/lua/line_hook.c

/*
 * ==============================================================================
 * MODULE: Lua Line Hook
 * DESCRIPTION:
 * Records the lines and functions one Lua process runs, and writes them when the
 * process exits. line_hook.lua loads it, before the test runner.
 *
 * FEATURES & RATIONALE:
 * 1. Written in C: the same hook written in Lua made the suites eight times
 *    slower, so nobody would have run it.
 * 2. No header of the interpreters is needed: only the start of lua_Debug
 *    differs between Lua 5.4 and LuaJIT, and the build says which one it is for.
 * 3. A function is recorded when it is called, because the body of a one-line
 *    function shares its line with the statement that creates it.
 * 4. One output file per process, drawn at its end: processes that end together,
 *    or a forked one, cannot mix rows. A process ended by a signal writes none.
 * 5. The first row says which interpreter ran and from which folder, because a
 *    source is named as it was opened, often relative to that folder.
 * ==============================================================================
 */

#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

typedef struct lua_State lua_State;

typedef struct {
	int event;
	const char *name, *namewhat, *what, *source;
#ifdef HOOK_LUA54
	size_t srclen;
	int currentline, linedefined, lastlinedefined;
#else
	int currentline, nups, linedefined, lastlinedefined;
#endif
	/* The rest is the interpreter's own; more room than either needs. */
	char rest[256];
} lua_Debug;

typedef void (*lua_Hook)(lua_State *, lua_Debug *);
extern int lua_getinfo(lua_State *, const char *, lua_Debug *);
extern int lua_sethook(lua_State *, lua_Hook, int, int);

enum { EVENT_LINE = 2, MASK_CALL = 1, MASK_LINE = 4, BUCKETS = 4096 };

typedef struct {
	unsigned char *bits;
	int size;
} Set;

typedef struct Source {
	char *name;
	Set lines, functions;
	struct Source *next;
} Source;

static Source *buckets[BUCKETS];
static Source *latest;
static char *folder, *started_in;

static void out_of_memory(void) {
	fputs("lua coverage: out of memory\n", stderr);
	_exit(70);
}

static void add(Set *set, int value) {
	int at = value >> 3;
	if (value < 0) return;
	if (at >= set->size) {
		int size = at * 2 + 64;
		set->bits = realloc(set->bits, size);
		if (!set->bits) out_of_memory();
		memset(set->bits + set->size, 0, size - set->size);
		set->size = size;
	}
	set->bits[at] |= 1 << (value & 7);
}

static Source *source_of(const char *name) {
	unsigned hash = 5381;
	if (latest && strcmp(latest->name, name) == 0) return latest;
	for (const char *at = name; *at; at++) hash = hash * 33 + (unsigned char)*at;
	Source **slot = &buckets[hash % BUCKETS];
	while (*slot && strcmp((*slot)->name, name) != 0) slot = &(*slot)->next;
	if (!*slot) {
		*slot = calloc(1, sizeof(Source));
		if (!*slot || !((*slot)->name = strdup(name))) out_of_memory();
	}
	return latest = *slot;
}

static void on_event(lua_State *state, lua_Debug *activation) {
	lua_getinfo(state, "S", activation);
	/* A chunk read from a file is named by its path; any other holds its text. */
	if (activation->source[0] != '@') return;
	Source *source = source_of(activation->source);
	if (activation->event == EVENT_LINE)
		add(&source->lines, activation->currentline);
	else
		add(&source->functions, activation->linedefined);
}

static void write_set(FILE *file, const Set *set) {
	const char *separator = "";
	/* By byte: the bits of a very long file are more than an int counts. */
	for (int at = 0; at < set->size; at++)
		for (int bit = 0; bit < 8 && set->bits[at] >> bit; bit++)
			if (set->bits[at] >> bit & 1) {
				fprintf(file, "%s%d", separator, at * 8 + bit);
				separator = ",";
			}
}

__attribute__((destructor)) static void publish(void) {
	char path[4096];
	if (!folder) return;
	snprintf(path, sizeof path, "%s/XXXXXX", folder);
	int descriptor = mkstemp(path);
	FILE *file = descriptor < 0 ? NULL : fdopen(descriptor, "w");
	if (!file) {
		perror("lua coverage: no output file");
		return;
	}
#ifdef HOOK_LUA54
	fprintf(file, "lua\t%s\n", started_in);
#else
	fprintf(file, "luajit\t%s\n", started_in);
#endif
	for (int bucket = 0; bucket < BUCKETS; bucket++)
		for (Source *source = buckets[bucket]; source; source = source->next) {
			fprintf(file, "%s\t", source->name + 1);
			write_set(file, &source->lines);
			fputc('\t', file);
			write_set(file, &source->functions);
			fputc('\n', file);
		}
	fclose(file);
}

/* Called from Lua: watches the state, and every coroutine created from it. */
int watch(lua_State *state) {
	if (!folder) {
		started_in = getcwd(NULL, 0);
		/* A deleted folder has no name, and nothing relative can be opened from it. */
		if (!started_in) started_in = "/";
		folder = strdup(getenv("ERGOPTI_LUA_COVERAGE"));
	}
	lua_sethook(state, on_event, MASK_CALL | MASK_LINE, 0);
	return 0;
}
