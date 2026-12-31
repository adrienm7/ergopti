// tools/coverage/lua/line_hook_test.c
/*
 * MODULE: Lua Line Hook Tests
 * DESCRIPTION:
 * A line the hook forgets is reported as never run. The interpreter answers from
 * here, so each event is chosen; what one process writes is read back in full,
 * for both interpreters (this source is compiled once for each).
 */
#include "c_cases.h"
#include <dirent.h>
#include <fcntl.h>
#include <setjmp.h>
#include <stdbool.h>
#include <stdint.h>
#include "line_hook.c"

#ifdef HOOK_LUA54
#define INTERPRETER "lua"
#else
#define INTERPRETER "luajit"
#endif

static lua_State *const STATE = (lua_State *)(uintptr_t)0x40;
static const char *g_source;
static int g_line, g_defined;
static int g_hooks;

int lua_getinfo(lua_State *state, const char *what, lua_Debug *activation)
{
	CHECK(state == STATE && strcmp(what, "S") == 0);
	activation->source = g_source;
	activation->currentline = g_line;
	activation->linedefined = g_defined;
	return 1;
}
int lua_sethook(lua_State *state, lua_Hook hook, int mask, int count)
{
	/* Calls and lines, nothing counted: 1 and 4 are the interpreters' own numbers. */
	CHECK(state == STATE && hook == on_event && mask == 5 && count == 0);
	++g_hooks;
	return 1;
}

/* Memory that runs out ends the process at once: a hole in the rows would pass for unrun lines. */
static int g_blocks, g_no_block_at;
static jmp_buf g_ended;
static bool missing(void) { return ++g_blocks == g_no_block_at; }
void *__real_realloc(void *memory, size_t size);
void *__wrap_realloc(void *memory, size_t size) { return missing() ? NULL : __real_realloc(memory, size); }
void *__real_calloc(size_t count, size_t size);
void *__wrap_calloc(size_t count, size_t size) { return missing() ? NULL : __real_calloc(count, size); }
char *__real_strdup(const char *text);
char *__wrap_strdup(const char *text) { return missing() ? NULL : __real_strdup(text); }
void __wrap__exit(int status)
{
	CHECK(status == 70);
	longjmp(g_ended, 1);
}
static bool g_nowhere;
char *__real_getcwd(char *buffer, size_t size);
char *__wrap_getcwd(char *buffer, size_t size)
{
	CHECK(buffer == NULL && size == 0);
	return g_nowhere ? NULL : __real_getcwd(buffer, size);
}

static void ran(const char *source, int line)
{
	/* 2 is the interpreters' own number for a line. */
	lua_Debug activation = {.event = 2};
	g_source = source;
	g_line = line;
	g_defined = -7;
	on_event(STATE, &activation);
}
static void called(const char *source, int defined)
{
	/* The events of a call: 0 for a plain one, 4 for one in place of its caller. */
	for (int event = 0; event <= 4; event += 4) {
		lua_Debug activation = {.event = event};
		g_source = source;
		g_line = -7;
		g_defined = defined;
		on_event(STATE, &activation);
	}
}

/* What is said on the error stream, from hush() to heard(). */
static int g_voice = -1;
static FILE *g_whispers;
static void hush(void)
{
	fflush(stderr);
	g_whispers = tmpfile();
	g_voice = dup(2);
	CHECK(g_whispers != NULL && g_voice >= 0 && dup2(fileno(g_whispers), 2) == 2);
}
static const char *heard(void)
{
	static char words[256];
	fflush(stderr);
	CHECK(dup2(g_voice, 2) == 2 && close(g_voice) == 0);
	rewind(g_whispers);
	words[fread(words, 1, sizeof(words) - 1, g_whispers)] = 0;
	CHECK(fclose(g_whispers) == 0);
	return words;
}

static char g_folder[4096];
/* What the process left in the folder: one file, whole. */
static char *published(void)
{
	static char text[65536];
	DIR *scan = opendir(g_folder);
	CHECK(scan != NULL);
	int files = 0;
	for (struct dirent *entry; (entry = readdir(scan)) != NULL;) {
		if (entry->d_name[0] == '.') continue;
		char path[8192];
		snprintf(path, sizeof(path), "%s/%s", g_folder, entry->d_name);
		FILE *file = fopen(path, "r");
		CHECK(file != NULL);
		text[fread(text, 1, sizeof(text) - 1, file)] = 0;
		CHECK(fclose(file) == 0 && unlink(path) == 0);
		++files;
	}
	CHECK(closedir(scan) == 0 && files == 1);
	return text;
}
/* The row of one source, or NULL. */
static const char *row_of(const char *text, const char *source)
{
	static char row[32768];
	for (const char *line = strchr(text, '\n'); line != NULL; line = strchr(line + 1, '\n'))
		if (strncmp(line + 1, source, strlen(source)) == 0 && line[1 + strlen(source)] == '\t') {
			const char *start = line + 2 + strlen(source);
			size_t length = strcspn(start, "\n");
			memcpy(row, start, length);
			row[length] = 0;
			return row;
		}
	return NULL;
}
static void begin(void)
{
	CHECK(setenv("ERGOPTI_LUA_COVERAGE", g_folder, 1) == 0);
	CHECK(watch(STATE) == 0 && g_hooks == 1);
}

static void what_a_process_writes(void)
{
	begin();
	ran("@lib/a.lua", 3);
	ran("@lib/a.lua", 3);
	ran("@lib/a.lua", 1);
	ran("@lib/b.lua", 9);
	ran("@lib/a.lua", 7);
	ran("@lib/a.lua", 8);
	called("@lib/a.lua", 0);
	called("@lib/a.lua", 5);
	called("@lib/c.lua", 2);
	/* A text run by load has no file to be told of. */
	ran("return 1", 1);
	called("=stdin", 1);
	/* The interpreter says -1 where it knows no line. */
	ran("@lib/b.lua", -1);
	publish();
	const char *text = published();
	char first[8192];
	char *here = __real_getcwd(NULL, 0);
	snprintf(first, sizeof(first), INTERPRETER "\t%s\n", here);
	free(here);
	CHECK(strncmp(text, first, strlen(first)) == 0);
	CHECK(strcmp(row_of(text, "lib/a.lua"), "1,3,7,8\t0,5") == 0);
	CHECK(strcmp(row_of(text, "lib/b.lua"), "9\t") == 0);
	CHECK(strcmp(row_of(text, "lib/c.lua"), "\t2") == 0);
	int rows = 0;
	for (const char *at = text; *at; ++at) rows += *at == '\n';
	CHECK(rows == 4);
}

/* A set grows with the last line it meets, and keeps those it had. */
static void long_files(void)
{
	begin();
	static const int lines[] = {0, 7, 8, 511, 512, 513, 1535, 1536, 9000, 100000};
	char wanted[256] = "";
	for (size_t index = 0; index < sizeof(lines) / sizeof(lines[0]); ++index) {
		ran("@long.lua", lines[index]);
		snprintf(wanted + strlen(wanted), sizeof(wanted) - strlen(wanted), "%s%d", index ? "," : "", lines[index]);
	}
	strcat(wanted, "\t");
	/* Back at the top: the set neither shrinks nor starts again. */
	ran("@long.lua", 0);
	publish();
	CHECK(strcmp(row_of(published(), "long.lua"), wanted) == 0);
}

/* More sources than buckets: some share one, and none takes the lines of another. */
static void many_sources(void)
{
	begin();
	char name[64];
	for (int round = 0; round < 2; ++round)
		for (int source = 0; source < 1000; ++source) {
			snprintf(name, sizeof(name), "@%d.lua", source);
			ran(name, source + round);
		}
	/* Two names of one bucket: 33 times a letter is the next one's. */
	ran("@Ba", 1);
	ran("@AB", 2);
	ran("@Ba", 3);
	/* Bytes above the letters of English. */
	ran("@\xC3\xA9.lua", 4);
	publish();
	const char *text = published();
	for (int source = 0; source < 1000; ++source) {
		snprintf(name, sizeof(name), "%d.lua", source);
		char wanted[32];
		snprintf(wanted, sizeof(wanted), "%d,%d\t", source, source + 1);
		CHECK(strcmp(row_of(text, name), wanted) == 0);
	}
	CHECK(strcmp(row_of(text, "Ba"), "1,3\t") == 0 && strcmp(row_of(text, "AB"), "2\t") == 0);
	CHECK(strcmp(row_of(text, "\xC3\xA9.lua"), "4\t") == 0);
}

/* The first bucket is written as the last one is. */
static void the_ends_of_the_table(void)
{
	begin();
	static Source first = {.name = "@first.lua"}, last = {.name = "@last.lua"};
	buckets[0] = &first;
	buckets[BUCKETS - 1] = &last;
	publish();
	const char *text = published();
	CHECK(strcmp(row_of(text, "first.lua"), "\t") == 0 && strcmp(row_of(text, "last.lua"), "\t") == 0);
	buckets[0] = buckets[BUCKETS - 1] = NULL;
}

/* A file so long that its bits are more than an int counts loses none of its lines. */
static void the_longest_file(void)
{
	begin();
	ran("@far.lua", 1073741568);
	ran("@far.lua", 2);
	publish();
	CHECK(strcmp(row_of(published(), "far.lua"), "2,1073741568\t") == 0);
}

static void where_it_writes(void)
{
	/* Never watched: nothing is written, and nothing said. */
	hush();
	publish();
	CHECK(strcmp(heard(), "") == 0);
	DIR *scan = opendir(g_folder);
	int entries = 0;
	while (readdir(scan) != NULL) ++entries;
	CHECK(closedir(scan) == 0 && entries == 2);
	/* The folder is the first one told; each state gets its hook. */
	begin();
	char *kept = started_in;
	CHECK(setenv("ERGOPTI_LUA_COVERAGE", "/nowhere", 1) == 0);
	CHECK(watch(STATE) == 0 && g_hooks == 2 && started_in == kept);
	/* Two processes of one folder leave two files: each name is new. */
	publish();
	publish();
	scan = opendir(g_folder);
	entries = 0;
	while (readdir(scan) != NULL) ++entries;
	CHECK(closedir(scan) == 0 && entries == 4);
	/* A folder that went away is said, and stops nothing. */
	char *before = folder;
	folder = "/nowhere/at/all";
	hush();
	publish();
	CHECK(strcmp(heard(), "lua coverage: no output file: No such file or directory\n") == 0);
	folder = before;
}

/* A program started without a standard input: its file gets the number 0. */
static void without_an_input(void)
{
	begin();
	ran("@lib/a.lua", 3);
	CHECK(close(0) == 0);
	publish();
	CHECK(open("/dev/null", O_RDONLY) == 0);
	CHECK(strcmp(row_of(published(), "lib/a.lua"), "3\t") == 0);
}

static void started_from_nowhere(void)
{
	g_nowhere = true;
	begin();
	publish();
	CHECK(strcmp(published(), INTERPRETER "\t/\n") == 0);
	started_in = NULL;
}

static void out_of_room(void)
{
	/* The set of a source, then the source itself and its name. */
	for (int at = 1; at <= 3; ++at) {
		ROW("block %d", at);
		char name[32];
		snprintf(name, sizeof(name), "@out-%d.lua", at);
		g_blocks = 0;
		g_no_block_at = at;
		/* It outlives the jump out of the hook. */
		volatile bool ended = false;
		hush();
		if (setjmp(g_ended) == 0) ran(name, 1);
		else ended = true;
		CHECK(strcmp(heard(), "lua coverage: out of memory\n") == 0);
		CHECK(ended);
		g_no_block_at = 0;
		latest = NULL;
		/* What stopped half way is forgotten, or the next look would read no name. */
		for (int bucket = 0; bucket < BUCKETS; ++bucket)
			if (buckets[bucket] != NULL) {
				free(buckets[bucket]->name);
				free(buckets[bucket]);
				buckets[bucket] = NULL;
			}
	}
}

static const CCase tests[] = {
		{"what a process writes", what_a_process_writes},
		{"long files", long_files},
		{"many sources", many_sources},
		{"the ends of the table", the_ends_of_the_table},
		{"the longest file", the_longest_file},
		{"where it writes", where_it_writes},
		{"without an input", without_an_input},
		{"started from nowhere", started_from_nowhere},
		{"out of room", out_of_room}
	};

int main(int argc, char **argv)
{
	if (argc != 3) return 2;
	snprintf(g_folder, sizeof(g_folder), "%s", argv[1]);
	for (size_t index = 0; index < sizeof(tests) / sizeof(tests[0]); ++index)
		if (strcmp(tests[index].name, argv[2]) == 0) {
			tests[index].run();
			printf("PASS %s\n", tests[index].name);
			/* The hook writes once more as the process ends: not into the scratch folder. */
			free(folder);
			folder = NULL;
			free(started_in);
			return 0;
		}
	return 2;
}
