// apps/ergoptia/src/windows/tests/unit/platform/native/lua_export_host_test.c

/*
 * MODULE: Lua Export Host Tests
 * DESCRIPTION:
 * ergopti_lua_export.c runs one shared Lua step for the layout editor's window,
 * in a state without files, processes or loaders. Its main() runs here on a real
 * Lua 5.4 and on small shared folders the test writes, so that the step answers
 * what each case needs: every bound at, below and above its limit, every refusal
 * with its code and its reason, and every failing call of the system.
 *
 * FEATURES & RATIONALE:
 * 1. The calls of the C library are replaced by name before the source is read:
 *    a file read in pieces, a stream that breaks, an output that is full.
 * 2. A reading is checked against the block it fills, so a wrong bound shows even
 *    where the file happens to be short. Leaks fail through the sanitizer.
 * 3. The path and the streams of Windows are other code: a Windows build of this
 *    file runs only their cases, which end before any Lua is needed.
 *
 * USAGE: lua_export_host_test <shared folder> <empty scratch folder> <case>
 *        lua_export_host_test.exe <case>
 */
#define _GNU_SOURCE
#include <limits.h>
#include <stdarg.h>
#include <stdint.h>
#include <sys/stat.h>
#include <unistd.h>
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <fcntl.h>
#include <io.h>
#endif
#include "lua.h"
#include "lauxlib.h"
#include "lualib.h"
#include "c_cases.h"

#define SOURCE_BOUND 4194304u

#ifndef _WIN32
static const char *shared;
static const char *scratch;
#endif

/* ============================= */
/* ======= 1/ Held calls ======= */
/* ============================= */

static struct {
	/* What left the program. */
	char said[20000];
	size_t length, room;
	int flush_fails;
	char usage[600];
	/* Its files. */
	int opened, closed;
	size_t piece;
	int broken_after;
	FILE *broken;
	/* Its memory. */
	int blocks, refused_block;
	char *block;
	size_t block_size, largest;
	/* Its Lua. */
	int no_state, refused_chunk;
	/* Its paths and streams on Windows. */
	int wide_opened;
	int modes[2], mode_answers[2];
} world;

static FILE *held_fopen(const char *path, const char *mode)
{
	FILE *file = fopen(path, mode);
	CHECK(strcmp(mode, "rb") == 0);
	if (file != NULL) world.opened++;
	return file;
}

static int held_fclose(FILE *file)
{
	CHECK(file != NULL);
	world.closed++;
	return fclose(file);
}

/* A system may give less than asked, down to one byte; nothing is asked past the block. */
static size_t held_fread(void *into, size_t size, size_t count, FILE *file)
{
	CHECK((char *)into >= world.block && size * count <= world.block_size - (size_t)((char *)into - world.block));
	if (world.broken_after > 0 && --world.broken_after == 0) {
		world.broken = file;
		return 0;
	}
	if (world.piece > 0 && size * count > world.piece) count = world.piece / size;
	return fread(into, size, count, file);
}

static int held_ferror(FILE *file)
{
	return world.broken == file;
}

static size_t held_fwrite(const void *from, size_t size, size_t count, FILE *file)
{
	size_t bytes = size * count;
	CHECK(file == stdout);
	if (bytes > world.room - world.length) bytes = world.room - world.length;
	memcpy(world.said + world.length, from, bytes);
	world.length += bytes;
	return bytes / size;
}

static int held_fflush(FILE *file)
{
	CHECK(file == stdout);
	return world.flush_fails ? EOF : 0;
}

static int held_printf(const char *format, ...)
{
	va_list rest;
	int length;
	va_start(rest, format);
	length = vsnprintf(world.said + world.length, sizeof(world.said) - world.length, format, rest);
	va_end(rest);
	world.length += (size_t)length;
	return length;
}

static int held_fprintf(FILE *file, const char *format, ...)
{
	va_list rest;
	int length;
	CHECK(file == stderr);
	va_start(rest, format);
	length = vsnprintf(world.usage, sizeof(world.usage), format, rest);
	va_end(rest);
	return length;
}

static void *held_malloc(size_t bytes)
{
	if (++world.blocks == world.refused_block) return NULL;
	if (bytes > world.largest) world.largest = bytes;
	world.block = malloc(bytes);
	world.block_size = bytes;
	return world.block;
}

static lua_State *held_newstate(void)
{
	return world.no_state ? NULL : luaL_newstate();
}

static int held_load(lua_State *L, const char *text, size_t bytes, const char *name, const char *mode)
{
	if (!world.refused_chunk) return luaL_loadbufferx(L, text, bytes, name, mode);
	lua_pushstring(L, "not enough memory");
	return LUA_ERRMEM;
}

#ifdef _WIN32
/* The path must be refused when it is no UTF-8, not repaired, and -1 announces a whole text. */
static int held_wide(UINT page, DWORD flags, const char *text, int length, wchar_t *wide, int room)
{
	CHECK(page == CP_UTF8 && flags == MB_ERR_INVALID_CHARS && length == -1);
	return MultiByteToWideChar(page, flags, text, length, wide, room);
}

static FILE *held_wfopen(const wchar_t *path, const wchar_t *mode)
{
	world.wide_opened++;
	return _wfopen(path, mode);
}

static int held_setmode(int descriptor, int mode)
{
	CHECK((descriptor == 0 || descriptor == 1) && mode == _O_BINARY);
	world.modes[descriptor]++;
	return world.mode_answers[descriptor];
}

/* No case of Windows gets as far as Lua: there is none in its build. */
void no_lua_here(void)
{
	CHECK(!"a call of Lua");
}
#define NO_LUA(name) __asm__(".globl " #name "\n" #name ":\n\tjmp no_lua_here\n");
NO_LUA(luaL_checklstring) NO_LUA(luaL_checkversion_) NO_LUA(luaL_error) NO_LUA(luaL_loadbufferx) NO_LUA(luaL_newstate)
NO_LUA(luaL_optlstring) NO_LUA(luaL_requiref) NO_LUA(lua_callk) NO_LUA(lua_close) NO_LUA(lua_createtable)
NO_LUA(lua_error) NO_LUA(lua_getfield) NO_LUA(lua_isinteger) NO_LUA(lua_isstring) NO_LUA(lua_pcallk)
NO_LUA(lua_pushboolean) NO_LUA(lua_pushcclosure) NO_LUA(lua_pushfstring) NO_LUA(lua_pushlstring) NO_LUA(lua_pushnil)
NO_LUA(lua_pushstring) NO_LUA(lua_pushvalue) NO_LUA(lua_setfield) NO_LUA(lua_setglobal) NO_LUA(lua_settop)
NO_LUA(lua_toboolean) NO_LUA(lua_tointegerx) NO_LUA(lua_tolstring) NO_LUA(lua_type) NO_LUA(luaopen_base)
NO_LUA(luaopen_math) NO_LUA(luaopen_string) NO_LUA(luaopen_table) NO_LUA(luaopen_utf8)

#define MultiByteToWideChar held_wide
#define _wfopen held_wfopen
#define _setmode held_setmode
#endif

#define main host_program
#define fopen held_fopen
#define fclose held_fclose
#define fread held_fread
#undef ferror
#define ferror held_ferror
#define fwrite held_fwrite
#define fflush held_fflush
#define printf held_printf
#define fprintf held_fprintf
#define malloc held_malloc
#undef luaL_newstate
#define luaL_newstate held_newstate
#define luaL_loadbufferx held_load
#include "ergopti_lua_export.c"
#undef main
#undef fopen
#undef fclose
#undef fread
#undef ferror
#undef fwrite
#undef fflush
#undef printf
#undef fprintf
#undef malloc
#undef luaL_newstate
#undef luaL_loadbufferx
#ifdef _WIN32
#undef _wfopen
#endif

static void begin(void)
{
	memset(&world, 0, sizeof(world));
	world.room = sizeof(world.said) - 1;
	world.mode_answers[0] = world.mode_answers[1] = 0x4000;
}

#ifndef _WIN32

/* ================================== */
/* ======= 2/ A shared folder ======= */
/* ================================== */

/* Writes a file of the scratch folder, with its folders. */
static void put(const char *name, const char *bytes, size_t length)
{
	char path[PATH_MAX];
	char *slash;
	FILE *file;
	snprintf(path, sizeof(path), "%s/%s", scratch, name);
	for (slash = path + strlen(scratch) + 1; (slash = strchr(slash, '/')) != NULL; slash++) {
		*slash = '\0';
		CHECK(mkdir(path, 0700) == 0 || errno == EEXIST);
		*slash = '/';
	}
	file = fopen(path, "wb");
	CHECK(file != NULL && fwrite(bytes, 1, length, file) == length && fclose(file) == 0);
}

static void put_text(const char *name, const char *text)
{
	put(name, text, strlen(text));
}

/* A shared folder whose step is the given body of run(settings, step, input), with this bound. */
static void share(const char *bound, const char *body)
{
	char text[2000];
	put_text("core/text/engine/json.lua", "return { decode = function(text) return { text = text } end }\n");
	put_text("layouts/data/defaults.json", "{\"some\":\"defaults\"}");
	snprintf(text, sizeof(text),
		"local M = {}\n"
		"function M.settings(defaults)\n"
		"	assert(defaults.text == '{\"some\":\"defaults\"}')\n"
		"	return { max_bytes = %s }\n"
		"end\n"
		"function M.run(settings, step, input) %s end\n"
		"return M\n", bound, body);
	put_text("layouts/engine/composer/export_step.lua", text);
}

/* The standard input of the next call. */
static void type(const char *bytes, size_t length)
{
	char path[PATH_MAX];
	put("input", bytes, length);
	snprintf(path, sizeof(path), "%s/input", scratch);
	CHECK(freopen(path, "rb", stdin) != NULL);
}

static int call(int count, const char *first, const char *second, const char *third)
{
	char name[] = "ergopti_lua_export";
	char *arguments[] = {name, (char *)first, (char *)second, (char *)third, NULL, NULL};
	int status = host_program(count, arguments);
	CHECK(world.opened == world.closed);
	world.said[world.length] = '\0';
	return status;
}

static void told(int status, int expected, const char *text)
{
	if (strcmp(world.said, text) != 0) fprintf(stderr, "« %s » instead of « %s »\n", world.said, text);
	CHECK(strcmp(world.said, text) == 0);
	CHECK(status == expected);
}

/* Runs a check in a state of the host; the check returns what it found as a text. */
static void sandboxed(const char *root, const char *chunk, const char *expected)
{
	lua_State *L = new_sandbox(root);
	CHECK(L != NULL && lua_gettop(L) == 0);
	CHECK(luaL_loadstring(L, chunk) == LUA_OK);
	if (lua_pcall(L, 0, 1, 0) != LUA_OK || strcmp(luaL_tolstring(L, -1, NULL), expected) != 0) {
		fprintf(stderr, "« %s » instead of « %s »\n", luaL_tolstring(L, -1, NULL), expected);
		CHECK(!"the check of a state");
	}
	lua_close(L);
	CHECK(world.opened == world.closed);
}

/* ============================ */
/* ======= 3/ The state ======= */
/* ============================ */

static void what_a_state_holds(void)
{
	begin();
	sandboxed(shared, "local names = {} for name in pairs(_G) do names[#names + 1] = name end table.sort(names)"
		" return table.concat(names, ' ')",
		"_G _VERSION assert collectgarbage error getmetatable ipairs math next pairs pcall rawequal rawget rawlen"
		" rawset require select setmetatable string table tonumber tostring type utf8 warn xpcall");
	sandboxed(shared, "return type(string.format) .. type(table.concat) .. type(math.floor) .. type(utf8.char)",
		"functionfunctionfunctionfunction");
	world.no_state = 1;
	CHECK(new_sandbox(shared) == NULL);
}

/* The name is copied to its exact length: looking around it is an error of its own. */
static int admits(const char *name, size_t length)
{
	char *exact = malloc(length + 1);
	int answer;
	memcpy(exact, name, length);
	exact[length] = '\0';
	answer = admitted_module(exact, length);
	free(exact);
	return answer;
}

static void names_of_modules(void)
{
	static const struct { const char *name; int admitted; } rows[] = {
		{"a", 1}, {"z", 1}, {"0", 1}, {"9", 1}, {"_", 1}, {"m5", 1}, {"a.b", 1}, {"a.b.c", 1}, {"core.text_1.z9", 1},
		{"", 0}, {".", 0}, {".a", 0}, {"a.", 0}, {"a..b", 0}, {"a...b", 0}, {"A", 0}, {"Ab", 0}, {"aB", 0}, {"`", 0}, {"{", 0},
		{"/", 0}, {":", 0}, {"^", 0}, {"a/b", 0}, {"a\\b", 0}, {"a-b", 0}, {"a b", 0}, {"\xc3\xa9", 0}, {"c:a", 0}, {"a.b/", 0}
	};
	char longest[130];
	size_t row;
	for (row = 0; row < sizeof(rows) / sizeof(rows[0]); row++) {
		ROW("name %s", rows[row].name);
		CHECK(admits(rows[row].name, strlen(rows[row].name)) == rows[row].admitted);
	}
	ROW("a name with a zero");
	CHECK(admits("a\0b", 3) == 0);
	memset(longest, 'a', sizeof(longest));
	CHECK(admits(longest, 128) == 1 && admits(longest, 129) == 0);
}

static void a_module_is_run_once(void)
{
	begin();
	put_text("deep/one_2.lua", "runs = (runs or 0) + 1 given = select('#', ...) .. ' ' .. ... return { name = ... }");
	sandboxed(scratch, "local a = require('deep.one_2') local b = require('deep.one_2')"
		" return tostring(a == b) .. a.name .. runs .. given .. select('#', require('deep.one_2'))",
		"truedeep.one_211 deep.one_21");
	CHECK(world.opened == 1);
	put_text("silent.lua", "runs = (runs or 0) + 1");
	sandboxed(scratch, "return select('#', require('silent')) .. tostring(require('silent')) .. tostring(require('silent')) .. runs",
		"1truetrue1");
	put_text("no.lua", "runs = (runs or 0) + 1 return false");
	sandboxed(scratch, "return tostring(require('no')) .. tostring(require('no')) .. runs", "falsefalse1");
	put_text("two.lua", "return 'first', 'second'");
	sandboxed(scratch, "return table.concat({ require('two') }, ' ')", "first");
	put_text("outer.lua", "return 'outer ' .. require('two')");
	sandboxed(scratch, "return require('outer')", "outer first");
}

/* Every refusal of require() reaches the script as an error that names the module. */
static void refused_modules(void)
{
	static const struct { const char *name, *said; } rows[] = {
		{"'../silent'", "module name refused: ../silent"},
		{"'os'", "module os cannot be opened"},
		{"'gone.away'", "module gone.away cannot be opened"},
		{"'broken'", "broken:2: boom"},
		{"'spelled'", "spelled:1: unexpected symbol near '='"},
		{"'compiled'", "attempt to load a binary chunk (mode is 't')"},
		{"nil", "bad argument #1 to 'require' (string expected, got nil)"}
	};
	char chunk[200], expected[200];
	size_t row;
	begin();
	put_text("broken.lua", "\nerror('boom')");
	put_text("spelled.lua", "x = = 1");
	put("compiled.lua", "\x1bLua\x54", 5);
	for (row = 0; row < sizeof(rows) / sizeof(rows[0]); row++) {
		ROW("module %d", (int)row);
		snprintf(chunk, sizeof(chunk), "local ran, why = pcall(require, %s) return tostring(ran) .. ' ' .. tostring(why)", rows[row].name);
		snprintf(expected, sizeof(expected), "false %s", rows[row].said);
		sandboxed(scratch, chunk, expected);
	}
}

/* ============================= */
/* ======= 4/ The bounds ======= */
/* ============================= */

/* A module of this many bytes returns 7; the rest is a comment. */
static void put_large(size_t bytes)
{
	char *text = malloc(bytes);
	CHECK(text != NULL);
	memset(text, 'x', bytes);
	memcpy(text, "return 7 --", 11);
	put("large.lua", text, bytes);
	free(text);
}

static void the_size_of_a_module(void)
{
	static const struct { size_t bytes, piece; int admitted; } rows[] = {
		{SOURCE_BOUND, 0, 1}, {SOURCE_BOUND, 4096, 1}, {SOURCE_BOUND, 4099, 1}, {SOURCE_BOUND - 1, 0, 1}, {11, 1, 1},
		{SOURCE_BOUND + 1, 0, 0}, {SOURCE_BOUND + 1, 4096, 0}, {SOURCE_BOUND + 1, 4099, 0}, {SOURCE_BOUND + 5000, 0, 0},
		{SOURCE_BOUND + 5000, 4096, 0}
	};
	size_t row;
	for (row = 0; row < sizeof(rows) / sizeof(rows[0]); row++) {
		ROW("size %d", (int)row);
		begin();
		world.piece = rows[row].piece;
		put_large(rows[row].bytes);
		sandboxed(scratch, "local ran, why = pcall(require, 'large') return tostring(why)",
			rows[row].admitted ? "7" : "module large is larger than its bound");
		/* The bound, and the byte that tells a file passes it. */
		CHECK(world.largest == SOURCE_BOUND + 1);
	}
	ROW("the end of a module read whole");
	begin();
	world.piece = 3;
	put_text("whole.lua", "return 'whole'");
	sandboxed(scratch, "return require('whole')", "whole");
}

static void a_module_that_cannot_be_read(void)
{
	int reading;
	put_text("whole.lua", "return 'whole'");
	for (reading = 1; reading <= 2; reading++) {
		ROW("reading %d", reading);
		begin();
		world.piece = 5;
		world.broken_after = reading;
		sandboxed(scratch, "local ran, why = pcall(require, 'whole') return tostring(why)", "module whole cannot be read");
		CHECK(world.opened == 1);
	}
	ROW("a break at the bound");
	begin();
	world.broken_after = 2;
	put_large(SOURCE_BOUND);
	sandboxed(scratch, "local ran, why = pcall(require, 'large') return tostring(why)", "module large cannot be read");
	ROW("no memory");
	begin();
	world.refused_block = 1;
	sandboxed(scratch, "local ran, why = pcall(require, 'whole') return tostring(why)", "module whole out of memory");
	CHECK(world.opened == 1);
}

/* The scratch folder under a longer name of this many characters: « /./. » changes nothing. */
static const char *padded(size_t length)
{
	static char root[PATH_MAX + 10];
	size_t used = strlen(scratch);
	CHECK(length > used + 2 && length < sizeof(root));
	strcpy(root, scratch);
	if ((length - used) % 2 == 1) root[used++] = '/';
	for (; used < length; used += 2) memcpy(root + used, "/.", 2);
	root[length] = '\0';
	return root;
}

static void the_length_of_a_path(void)
{
	/* « /whole.lua » and its end take eleven of the 4096 characters. */
	put_text("whole.lua", "return 'whole'");
	begin();
	ROW("the longest module path");
	sandboxed(padded(4096 - 11), "return require('whole')", "whole");
	ROW("one character more");
	sandboxed(padded(4096 - 10), "local ran, why = pcall(require, 'whole') return tostring(why)", "module path too long: whole");
	ROW("the longest shared folder");
	share("10", "return true, 'in ' .. input");
	type("time", 4);
	begin();
	/* « /layouts/data/defaults.json » and its end take 28: the modules' longer names are refused after it. */
	told(call(3, padded(4096 - 28), "read", NULL), 3,
		"lua_export_host\tergopti_lua_export:3: module path too long: layouts.engine.composer.export_step\n");
	ROW("one character more");
	begin();
	told(call(3, padded(4096 - 27), "read", NULL), 3, "lua_export_host\tthe shared folder path is too long\n");
	CHECK(world.opened == 0);
}

/* ========================= */
/* ======= 5/ A step ======= */
/* ========================= */

static void a_whole_step(void)
{
	char path[PATH_MAX];
	const char *text = "return true, step .. #input .. input .. settings.max_bytes";
	share("20", text);
	ROW("its input typed");
	begin();
	type("a\0b\r\n", 5);
	CHECK(call(3, scratch, "read", NULL) == 0);
	CHECK(world.length == 12 && memcmp(world.said, "read5a\0b\r\n20", 12) == 0);
	ROW("its input in a file");
	begin();
	type("typed", 5);
	put_text("given", "from a file");
	snprintf(path, sizeof(path), "%s/given", scratch);
	told(call(4, scratch, "xkb", path), 0, "xkb11from a file20");
	ROW("no input");
	begin();
	type("", 0);
	told(call(3, scratch, "read", NULL), 0, "read020");
	ROW("an empty result");
	share("20", "return true, ''");
	begin();
	type("a", 1);
	told(call(3, scratch, "read", NULL), 0, "");
	ROW("a step of one letter in a folder of one letter");
	CHECK(chdir(scratch) == 0);
	put_text("s/core/text/engine/json.lua", "return { decode = function(text) return text end }");
	put_text("s/layouts/data/defaults.json", "");
	put_text("s/layouts/engine/composer/export_step.lua",
		"return { settings = function() return { max_bytes = 1 } end, run = function(_, step, input) return true, step .. input end }");
	begin();
	type("i", 1);
	told(call(3, "s", "r", NULL), 0, "ri");
	put_text("g", "f");
	begin();
	told(call(4, "s", "r", "g"), 0, "rf");
}

/* The host reads one byte past the bound, so that the step itself can refuse it, and no more. */
static void the_length_of_an_input(void)
{
	static const struct { size_t bytes, piece; const char *seen; } rows[] = {
		{9, 0, "9"}, {10, 0, "10"}, {11, 0, "11"}, {12, 0, "11"}, {900, 0, "11"},
		{10, 10, "10"}, {11, 10, "11"}, {12, 5, "11"}, {900, 4, "11"}, {3, 1, "3"}, {900, 1, "11"}
	};
	char input[900];
	size_t row;
	memset(input, 'i', sizeof(input));
	share("10", "return true, tostring(#input)");
	for (row = 0; row < sizeof(rows) / sizeof(rows[0]); row++) {
		char path[PATH_MAX];
		ROW("input %d", (int)row);
		begin();
		world.piece = rows[row].piece;
		type(input, rows[row].bytes);
		told(call(3, scratch, "read", NULL), 0, rows[row].seen);
		CHECK(world.block_size == 12);
		begin();
		world.piece = rows[row].piece;
		snprintf(path, sizeof(path), "%s/input", scratch);
		told(call(4, scratch, "read", path), 0, rows[row].seen);
	}
}

/* What the step answers beside a result, with the exit code of a refusal or of the host. */
static void every_answer_of_a_step(void)
{
	static const struct { const char *bound, *body; int status; const char *said; } rows[] = {
		{"10", "return false, 'export', 'the reason'", 1, "export\tthe reason\n"},
		{"10", "return false, 'export'", 1, "export\t\n"},
		{"10", "return false", 1, "lua_export_host\t\n"},
		{"10", "return nil, nil, 'the reason'", 1, "lua_export_host\tthe reason\n"},
		{"10", "return true, 12", 0, "12"},
		{"10", "return true", 3, "lua_export_host\tthe result cannot be written\n"},
		{"10", "return true, {}", 3, "lua_export_host\tthe result cannot be written\n"},
		{"10", "error('boom', 0)", 3, "lua_export_host\tboom\n"},
		{"10", "error()", 3, "lua_export_host\tunknown failure\n"},
		{"1", "return true, 'one'", 0, "one"},
		{"0", "return true, 'none'", 3, "lua_export_host\tthe export step settings are refused\n"},
		{"-1", "return true, 'none'", 3, "lua_export_host\tthe export step settings are refused\n"},
		{"10.5", "return true, 'none'", 3, "lua_export_host\tthe export step settings are refused\n"},
		{"'10'", "return true, 'none'", 3, "lua_export_host\tthe export step settings are refused\n"},
		{"nil", "return true, 'none'", 3, "lua_export_host\tthe export step settings are refused\n"}
	};
	size_t row;
	for (row = 0; row < sizeof(rows) / sizeof(rows[0]); row++) {
		ROW("answer %d", (int)row);
		share(rows[row].bound, rows[row].body);
		begin();
		type("i", 1);
		told(call(3, scratch, "read", NULL), rows[row].status, rows[row].said);
	}
}

/* Shared modules that cannot give the step its settings. */
static void settings_that_fail(void)
{
	static const struct { const char *module, *said; } rows[] = {
		{"return { settings = function() return nil, 'no table' end }", "lua_export_host\tno table\n"},
		{"return { settings = function() error('boom', 0) end }", "lua_export_host\tboom\n"},
		{"return { settings = function() error({}) end }", "lua_export_host\tthe export step settings are refused\n"},
		{"return {}", "lua_export_host\tergopti_lua_export:4: attempt to call a nil value (field 'settings')\n"},
		{"return nil +", "lua_export_host\tlayouts.engine.composer.export_step:1: unexpected symbol near <eof>\n"}
	};
	size_t row;
	for (row = 0; row < sizeof(rows) / sizeof(rows[0]); row++) {
		ROW("settings %d", (int)row);
		share("10", "return true, ''");
		put_text("layouts/engine/composer/export_step.lua", rows[row].module);
		begin();
		type("i", 1);
		told(call(3, scratch, "read", NULL), 3, rows[row].said);
	}
	ROW("no defaults");
	begin();
	told(call(3, "nowhere", "read", NULL), 3, "lua_export_host\tthe layout defaults cannot be read\n");
}

static void every_failing_call(void)
{
	char path[PATH_MAX];
	share("10", "return true, 'result'");
	type("i", 1);
	ROW("no state");
	begin();
	world.no_state = 1;
	told(call(3, scratch, "read", NULL), 3, "lua_export_host\tno Lua state\n");
	ROW("no chunk");
	begin();
	world.refused_chunk = 1;
	told(call(3, scratch, "read", NULL), 3, "lua_export_host\tnot enough memory\n");
	ROW("no memory for the defaults");
	begin();
	world.refused_block = 1;
	told(call(3, scratch, "read", NULL), 3, "lua_export_host\tthe layout defaults cannot be read\n");
	ROW("no memory for the input");
	begin();
	/* The defaults and the two modules come first. */
	world.refused_block = 4;
	told(call(3, scratch, "read", NULL), 3, "lua_export_host\tthe step's input cannot be read\n");
	ROW("an input that breaks");
	begin();
	/* Each of the three files is read once and found at its end once. */
	world.broken_after = 7;
	told(call(3, scratch, "read", NULL), 3, "lua_export_host\tthe step's input cannot be read\n");
	ROW("an input file that breaks");
	begin();
	world.broken_after = 7;
	snprintf(path, sizeof(path), "%s/input", scratch);
	told(call(4, scratch, "read", path), 3, "lua_export_host\tthe step's input cannot be read\n");
	ROW("no input file");
	begin();
	told(call(4, scratch, "read", "nowhere"), 3, "lua_export_host\tthe step's input cannot be read\n");
	ROW("an output that is full");
	begin();
	type("i", 1);
	world.room = 5;
	told(call(3, scratch, "read", NULL), 3, "resullua_export_host\tthe result cannot be written\n");
	ROW("an output that does not leave");
	begin();
	type("i", 1);
	world.flush_fails = 1;
	told(call(3, scratch, "read", NULL), 3, "resultlua_export_host\tthe result cannot be written\n");
	ROW("a failure without a reason");
	begin();
	told(host_failure(NULL), 3, "lua_export_host\tunknown failure\n");
}

/* ============================== */
/* ======= 6/ The command ======= */
/* ============================== */

static void the_command_line(void)
{
	static const struct { int count; const char *first, *second, *third; int usage; } rows[] = {
		{1, NULL, NULL, NULL, 1}, {2, "folder", NULL, NULL, 1}, {2, "", NULL, NULL, 1}, {2, "--identify", NULL, NULL, 1},
		{5, "folder", "read", "file", 1}, {3, "", "read", NULL, 1}, {3, "folder", "", NULL, 1}, {4, "folder", "read", "", 1},
		{4, "", "read", "file", 1}, {4, "folder", "", "file", 1},
		{3, "--identity", "read", NULL, 0}, {3, "folder", "read", NULL, 0}, {4, "folder", "read", "file", 0}
	};
	char identity[200];
	size_t row;
	for (row = 0; row < sizeof(rows) / sizeof(rows[0]); row++) {
		int status;
		ROW("command %d", (int)row);
		begin();
		status = call(rows[row].count, rows[row].first, rows[row].second, rows[row].third);
		if (rows[row].usage) {
			told(status, 2, "");
			CHECK(strncmp(world.usage, "usage: ergopti_lua_export ", 26) == 0);
		} else {
			told(status, 3, "lua_export_host\tthe layout defaults cannot be read\n");
			CHECK(world.usage[0] == '\0');
		}
	}
	ROW("the identity");
	begin();
	snprintf(identity, sizeof(identity),
		"{\"schema_version\":1,\"host\":\"ergopti_lua_export\",\"lua_release\":\"%s\",\"source_fingerprint\":\"test\"}\n", LUA_RELEASE);
	told(call(2, "--identity", NULL, NULL), 0, identity);
}

/* The modules the application ships, and a step they refuse by themselves. */
static void the_shipped_step(void)
{
	begin();
	type("{}", 2);
	CHECK(call(3, shared, "other", NULL) == 1);
	CHECK(strstr(world.said, "\tthe export step is not read or xkb\n") != NULL);
	begin();
	type("[]", 2);
	CHECK(call(3, shared, "read", NULL) == 1);
	CHECK(strstr(world.said, "\tthe export step's input is not a JSON object\n") != NULL);
}

#else

/* ============================= */
/* ======= 7/ On Windows ======= */
/* ============================= */

/* The profile folder of a user may hold any letter; the bytes of a file are not translated. */
static void a_path_of_windows(void)
{
	static const char bytes[] = "a\r\nb\n\x1a" "c";
	wchar_t folder[MAX_PATH], path[MAX_PATH + 40];
	char name[4 * MAX_PATH], read[20], longest[MAX_PATH_BYTES + 1];
	FILE *file;
	CHECK(GetTempPathW(MAX_PATH, folder) > 0);
	swprintf(path, MAX_PATH + 40, L"%ls\x00e9\x6f22-%lu", folder, GetCurrentProcessId());
	CHECK((WideCharToMultiByte)(CP_UTF8, 0, path, -1, name, sizeof(name), NULL, NULL) > 0);
	file = _wfopen(path, L"wb");
	CHECK(file != NULL && fwrite(bytes, 1, 8, file) == 8 && fclose(file) == 0);
	begin();
	file = open_utf8(name);
	CHECK(file != NULL && world.wide_opened == 1);
	CHECK(fread(read, 1, sizeof(read), file) == 8 && memcmp(read, bytes, 8) == 0);
	CHECK(fclose(file) == 0 && DeleteFileW(path));
	CHECK(open_utf8(name) == NULL && world.wide_opened == 2);
	ROW("the empty path is for Windows to refuse");
	begin();
	CHECK(open_utf8("") == NULL && world.wide_opened == 1);
	ROW("no UTF-8");
	begin();
	CHECK(open_utf8("a\xff") == NULL && world.wide_opened == 0);
	ROW("a path too long");
	memset(longest, 'a', MAX_PATH_BYTES);
	longest[MAX_PATH_BYTES] = '\0';
	begin();
	CHECK(open_utf8(longest) == NULL && world.wide_opened == 0);
	longest[MAX_PATH_BYTES - 1] = '\0';
	CHECK(open_utf8(longest) == NULL && world.wide_opened == 1);
}

static void the_streams_of_windows(void)
{
	char name[] = "ergopti_lua_export", identity[] = "--identity";
	char *arguments[] = {name, identity, NULL};
	int stream;
	begin();
	CHECK(host_program(2, arguments) == 0);
	CHECK(world.modes[0] == 1 && world.modes[1] == 1 && world.said[0] == '{');
	for (stream = 0; stream < 2; stream++) {
		ROW("stream %d", stream);
		begin();
		world.mode_answers[stream] = -1;
		CHECK(host_program(2, arguments) == 3);
		CHECK(strcmp(world.said, "lua_export_host\tbinary streams refused\n") == 0);
	}
}
#endif

static const CCase tests[] = {
#ifndef _WIN32
		{"what a state holds", what_a_state_holds},
		{"names of modules", names_of_modules},
		{"a module is run once", a_module_is_run_once},
		{"refused modules", refused_modules},
		{"the size of a module", the_size_of_a_module},
		{"a module that cannot be read", a_module_that_cannot_be_read},
		{"the length of a path", the_length_of_a_path},
		{"a whole step", a_whole_step},
		{"the length of an input", the_length_of_an_input},
		{"every answer of a step", every_answer_of_a_step},
		{"settings that fail", settings_that_fail},
		{"every failing call", every_failing_call},
		{"the command line", the_command_line},
		{"the shipped step", the_shipped_step}
#else
		{"a path of Windows", a_path_of_windows},
		{"the streams of Windows", the_streams_of_windows}
#endif
	};

int main(int argc, char **argv)
{
	size_t index;
#ifndef _WIN32
	if (argc != 4) return 2;
	shared = argv[1];
	scratch = argv[2];
#endif
	for (index = 0; argc > 1 && index < sizeof(tests) / sizeof(tests[0]); index++)
		if (strcmp(tests[index].name, argv[argc - 1]) == 0) {
			tests[index].run();
			printf("PASS %s\n", tests[index].name);
			return 0;
		}
	fprintf(stderr, "unknown case: %s\n", argc > 1 ? argv[argc - 1] : "none");
	return 2;
}
