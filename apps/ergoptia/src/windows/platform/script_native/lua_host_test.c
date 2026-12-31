/* lua_host_test.c
 *
 * Self-test of the Lua host, built from the same file and Lua objects as
 * the shipped executable and run by the build before it is published
 * (by the Windows build, and with gcc by the local proof). It proves the restriction is real: the libraries that reach files,
 * processes or the interpreter's internals are absent, require reads only a
 * dotted module name under the shared folder, as text, and runs it once.
 * Usage: lua_host_test <shared folder> <empty scratch folder>; exit 0
 * when every check holds. The scratch folder receives two tiny modules. */

#define LUA_HOST_NO_MAIN
#include "lua_host.c"

static int failures = 0;

/* Runs one Lua check in a fresh sandbox; it passes when the chunk returns true. */
static void check(const char *root, const char *label, const char *chunk)
{
	lua_State *L = new_sandbox(root, NULL, NULL);
	int passed = 0;
	if (L != NULL && luaL_loadbufferx(L, chunk, strlen(chunk), "=check", "t") == LUA_OK &&
		lua_pcall(L, 0, 1, 0) == LUA_OK)
		passed = lua_toboolean(L, -1);
	if (!passed) {
		failures++;
		fprintf(stderr, "FAIL %s%s%s\n", label, L != NULL && lua_isstring(L, -1) ? ": " : "",
			L != NULL && lua_isstring(L, -1) ? lua_tostring(L, -1) : "");
	} else {
		printf("ok   %s\n", label);
	}
	if (L != NULL) lua_close(L);
}

/* Checks what a command line ends with. */
static void check_exit(const char *label, int got, int expected)
{
	if (got != expected) {
		failures++;
		fprintf(stderr, "FAIL %s: %d\n", label, got);
	} else {
		printf("ok   %s\n", label);
	}
}

static int dump_writer(lua_State *L, const void *bytes, size_t size, void *file)
{
	(void)L;
	return fwrite(bytes, 1, size, (FILE *)file) == size ? 0 : 1;
}

/* Writes <scratch>/binary_module.lua (a precompiled chunk) and text_module.lua. */
static int write_binary_module(const char *scratch)
{
	char path[MAX_PATH_BYTES];
	FILE *file;
	int written;
	lua_State *L = luaL_newstate();
	if (L == NULL || luaL_loadstring(L, "return 42") != LUA_OK) return 0;
	snprintf(path, sizeof(path), "%s/binary_module.lua", scratch);
	file = fopen(path, "wb");
	if (file == NULL) {
		lua_close(L);
		return 0;
	}
	written = lua_dump(L, dump_writer, file, 1) == 0;
	written = fclose(file) == 0 && written;
	lua_close(L);
	snprintf(path, sizeof(path), "%s/text_module.lua", scratch);
	file = fopen(path, "wb");
	if (file == NULL) return 0;
	written = fputs("return 42\n", file) >= 0 && written;
	return fclose(file) == 0 && written;
}

int main(int argc, char **argv)
{
	const char *root;
	const char *scratch;
	if (argc != 3) {
		fprintf(stderr, "usage: lua_host_test <shared folder> <empty scratch folder>\n");
		return EXIT_USAGE;
	}
	root = argv[1];
	scratch = argv[2];
	check(root, "no io, os, debug, package or coroutine library",
		"return io == nil and os == nil and debug == nil and package == nil and coroutine == nil");
	check(root, "no file loader, load or print in the base library",
		"return dofile == nil and loadfile == nil and load == nil and print == nil");
	check(root, "string, table, math and utf8 are there",
		"return type(string.format) == 'function' and type(table.concat) == 'function'"
		" and type(math.floor) == 'function' and type(utf8.char) == 'function'");
	check(root, "require refuses a name that leaves the shared folder",
		"return not pcall(require, '..core.text.engine.json')"
		" and not pcall(require, 'core/text/engine/json')"
		" and not pcall(require, 'Core.text') and not pcall(require, 'core..text')");
	check(root, "require finds no library outside the shared folder",
		"return not pcall(require, 'io') and not pcall(require, 'os') and not pcall(require, 'debug')");
	check(root, "require runs a shared module once and returns its table",
		"local a = require('core.text.engine.json'); local b = require('core.text.engine.json')"
		" return type(a.decode) == 'function' and a == b");
	check(root, "the export step loads with its settings",
		"local ExportStep = require('layouts.engine.composer.export_step')"
		" return ExportStep.STEPS.read == true and ExportStep.STEPS.xkb == true");
	check(root, "the word engine loads with the two readers it is given",
		"local Host = require('dictionary.engine.words.host')"
		" return type(Host.new(function() end, function() end)) == 'function'");
	check(root, "a step of the export is given no file reader",
		"return read_data == nil and read_words == nil");
	{
		char *no_use[] = { "lua_host", argv[1], "read", NULL };
		char *no_step[] = { "lua_host", "export", argv[1], NULL };
		char *no_folders[] = { "lua_host", "words", argv[1], NULL };
		char *identity[] = { "lua_host", "--identity", NULL };
		check_exit("a call that names no use is a usage error", host_main(3, no_use), EXIT_USAGE);
		check_exit("an export without a step is a usage error", host_main(3, no_step), EXIT_USAGE);
		check_exit("words without its folders is a usage error", host_main(3, no_folders), EXIT_USAGE);
		check_exit("--identity answers", host_main(2, identity), 0);
	}
	/* A precompiled chunk saved as a module is refused: require loads text only. */
	if (!write_binary_module(scratch)) {
		failures++;
		fprintf(stderr, "FAIL the binary module could not be written in %s\n", scratch);
	} else {
		check(scratch, "require refuses a precompiled (binary) module",
			"local ok, problem = pcall(require, 'binary_module')"
			" return not ok and tostring(problem):find('binary', 1, true) ~= nil");
		check(scratch, "the same module as text would run",
			"return pcall(require, 'text_module') and require('text_module') == 42");
	}
	if (failures != 0) {
		fprintf(stderr, "%d check(s) failed\n", failures);
		return 1;
	}
	printf("Lua host self-test passed\n");
	return 0;
}
