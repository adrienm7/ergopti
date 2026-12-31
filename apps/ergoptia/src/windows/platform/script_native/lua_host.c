/* lua_host.c
 *
 * The Lua of the Windows driver, in one program with two uses that its first
 * argument names. macOS and Linux run the same shared modules with their own Lua.
 *
 * words: one resident process that runs the word engine (the
 * dictionary.engine.words modules), so that a word is corrected, completed and
 * predicted by the same decisions on every computer and on the phones. The
 * driver starts it once, writes one request line and reads one answer line (the
 * module dictionary.engine.words.host says which) on a named pipe the host
 * serves; the tests write and read them on stdin and stdout. It stops when its
 * caller closes. Typing never waits for it: the driver reads its answers on a
 * timer. The pipe has one instance that must be the first of its name, closed to
 * remote clients, answering only the process whose id its command line gives,
 * the driver; another client is disconnected. The host ends with that process.
 *
 * export: one bounded process that runs one step of the layout editor's export
 * (layouts.engine.composer.export_step). Its JSON input comes on stdin or, as the
 * driver's process runner has no stdin, in a file named by a last argument.
 * stdout carries the result's JSON text with exit code 0, or one
 * "<code>\t<detail>" line with a non-zero exit code.
 *
 * Built against the pinned Lua 5.4 release (the pin file beside it) by the
 * Windows build; the same file builds with gcc for the local proof.
 *
 * Restricted on purpose: only the base, string, table, math and utf8 libraries
 * are linked and opened; io, os, debug, package and coroutine are not compiled
 * in, and the base library's file loaders, load and print are removed. require
 * reads <shared>/<a/b/c>.lua for a dotted lower-case module name, as text only.
 * The word engine alone also gets read_data(name), which reads <data>/<name> for
 * a name of lower-case words and slashes ending in .txt, .toml or .json, and
 * read_words(name), <words>/<name> for one lower-case word ending in .gz. The
 * process writes no file: what the user's typing taught goes back to the driver
 * as text.
 *
 * Exit codes: 0 the caller closed or the result is written, 1 the step refused
 * (its code on stdout), 2 usage, 3 the host could not run what was asked
 * (words_host or lua_export_host in its answer), 4 the pipe could not be served. */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "lua.h"
#include "lauxlib.h"
#include "lualib.h"

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <fcntl.h>
#include <io.h>
#include <stdint.h>
#endif

#ifndef LUA_HOST_FINGERPRINT
#error "LUA_HOST_FINGERPRINT names the pinned sources this host is built from"
#endif
#define HOST_STRINGIFY_(value) #value
#define HOST_STRINGIFY(value) HOST_STRINGIFY_(value)
#define HOST_FINGERPRINT HOST_STRINGIFY(LUA_HOST_FINGERPRINT)

/* What the first word of a failed answer is: the code each caller knows. */
#define WORDS_FAILURE "words_host"
#define EXPORT_FAILURE "lua_export_host"
#define EXIT_REFUSED 1
#define EXIT_USAGE 2
#define EXIT_HOST 3
#define EXIT_PIPE 4
/* A module or the layout defaults are far smaller; a dictionary or its words in context, a few megabytes. */
#define MAX_SOURCE_BYTES (4u * 1024u * 1024u)
#define MAX_DATA_BYTES (16u * 1024u * 1024u)
/* A request holds the text before the cursor, or the words learned. */
#define MAX_LINE_BYTES (4u * 1024u * 1024u)
#define MAX_MODULE_NAME 128u
#define MAX_DATA_NAME 128u
#define MAX_PATH_BYTES 4096u
#define LOADED_KEY "lua_host.loaded"
#define ROOT_KEY "lua_host.root"
#define DATA_KEY "lua_host.data"
#define WORDS_KEY "lua_host.words"
#ifdef _WIN32
#define PIPE_PREFIX L"\\\\.\\pipe\\"
#define MAX_PIPE_NAME 128u
#define PIPE_BUFFER_BYTES 65536u
#endif

/* Where the answers go: stdout, or the pipe once the driver is on it. */
static FILE *answers;
/* The code of the use asked for. */
static const char *failure_code = WORDS_FAILURE;

/* The protocol is the shared module's: the host only carries lines. */
static const char WORDS_DRIVER[] =
	"local Host = require('dictionary.engine.words.host')\n"
	"return Host.new(...)\n";

/* The step runner: the shared modules do the work, the host only carries bytes. */
static const char EXPORT_DRIVER[] =
	"local defaults_text = ...\n"
	"local Json = require('core.text.engine.json')\n"
	"local ExportStep = require('layouts.engine.composer.export_step')\n"
	"local settings, problem = ExportStep.settings(Json.decode(defaults_text))\n"
	"if not settings then error(problem, 0) end\n"
	"return settings.max_bytes, function(step, input)\n"
	"  return ExportStep.run(settings, step, input)\n"
	"end\n";

/* Opens a UTF-8 path; Windows needs the wide form for a non-ASCII profile folder. */
static FILE *open_utf8(const char *path)
{
#ifdef _WIN32
	wchar_t wide[MAX_PATH_BYTES];
	if (MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path, -1, wide, (int)MAX_PATH_BYTES) == 0)
		return NULL;
	return _wfopen(wide, L"rb");
#else
	return fopen(path, "rb");
#endif
}

/* Reads a whole file of at most bound bytes; NULL with a reason on failure. */
static char *read_file(const char *path, size_t bound, size_t *length, const char **reason)
{
	FILE *file = open_utf8(path);
	char *bytes;
	size_t used = 0;
	size_t got;
	if (file == NULL) {
		*reason = "cannot be opened";
		return NULL;
	}
	bytes = (char *)malloc(bound + 1u);
	if (bytes == NULL) {
		fclose(file);
		*reason = "out of memory";
		return NULL;
	}
	while ((got = fread(bytes + used, 1, bound + 1u - used, file)) > 0) {
		used += got;
		if (used > bound) break;
	}
	if (ferror(file) || used > bound) {
		fclose(file);
		free(bytes);
		*reason = used > bound ? "is larger than its bound" : "cannot be read";
		return NULL;
	}
	fclose(file);
	*length = used;
	return bytes;
}

/* A module name the host admits: dotted lower-case words, nothing that leaves the folder. */
static int admitted_module(const char *name, size_t length)
{
	size_t index;
	if (length == 0 || length > MAX_MODULE_NAME || name[0] == '.' || name[length - 1] == '.') return 0;
	for (index = 0; index < length; index++) {
		char c = name[index];
		if (c == '.') {
			if (name[index + 1] == '.') return 0;
		} else if (!((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_')) {
			return 0;
		}
	}
	return 1;
}

/* A folder the host reads files of: its registry key, what its files end with, whether it has folders inside. */
typedef struct {
	const char *key;
	const char *const *suffixes;
	int nested;
} folder_rule;

static const char *const DATA_SUFFIXES[] = { ".txt", ".toml", ".json", NULL };
static const char *const WORDS_SUFFIXES[] = { ".gz", NULL };
static const folder_rule DATA_FOLDER = { DATA_KEY, DATA_SUFFIXES, 1 };
static const folder_rule WORDS_FOLDER = { WORDS_KEY, WORDS_SUFFIXES, 0 };

/* The length of the suffix of the folder a name ends with; 0 for another one. */
static size_t admitted_suffix(const folder_rule *folder, const char *name, size_t length)
{
	const char *const *suffix;
	for (suffix = folder->suffixes; *suffix != NULL; suffix++) {
		size_t suffix_length = strlen(*suffix);
		if (length > suffix_length && strcmp(name + length - suffix_length, *suffix) == 0) return suffix_length;
	}
	return 0;
}

/* A file name the host admits: lower-case words, parted by single slashes where the folder has some inside. */
static int admitted_file(const folder_rule *folder, const char *name, size_t length)
{
	size_t index, stem;
	size_t suffix = admitted_suffix(folder, name, length);
	if (suffix == 0 || length > MAX_DATA_NAME || name[0] == '/') return 0;
	stem = length - suffix;
	for (index = 0; index < stem; index++) {
		char c = name[index];
		if (c == '/') {
			if (!folder->nested || name[index + 1] == '/' || index + 1 == stem) return 0;
		} else if (!((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_' || c == '-')) {
			return 0;
		}
	}
	return 1;
}

/* Joins a root folder and a relative name into path; 0 when it does not fit. */
static int joined(char *path, size_t size, const char *root, size_t root_length, const char *name, size_t length)
{
	if (root_length + 1u + length + 1u > size) return 0;
	memcpy(path, root, root_length);
	path[root_length] = '/';
	memcpy(path + root_length + 1u, name, length);
	path[root_length + 1u + length] = '\0';
	return 1;
}

/* require(name): <shared>/<name with dots as slashes>.lua, run once, as text only. */
static int host_require(lua_State *L)
{
	size_t length = 0;
	const char *name = luaL_checklstring(L, 1, &length);
	const char *root;
	char relative[MAX_MODULE_NAME + 5u];
	char path[MAX_PATH_BYTES];
	size_t root_length = 0, index;
	char *source;
	size_t source_length = 0;
	const char *reason = NULL;
	if (!admitted_module(name, length)) return luaL_error(L, "module name refused: %s", name);
	lua_getfield(L, LUA_REGISTRYINDEX, LOADED_KEY);
	lua_getfield(L, -1, name);
	if (!lua_isnil(L, -1)) return 1;
	lua_pop(L, 1);
	for (index = 0; index < length; index++) relative[index] = name[index] == '.' ? '/' : name[index];
	memcpy(relative + length, ".lua", 5u);
	lua_getfield(L, LUA_REGISTRYINDEX, ROOT_KEY);
	root = lua_tolstring(L, -1, &root_length);
	if (!joined(path, sizeof(path), root, root_length, relative, length + 4u))
		return luaL_error(L, "module path too long: %s", name);
	lua_pop(L, 1);
	source = read_file(path, MAX_SOURCE_BYTES, &source_length, &reason);
	if (source == NULL) return luaL_error(L, "module %s %s", name, reason);
	lua_pushfstring(L, "@%s", name);
	if (luaL_loadbufferx(L, source, source_length, lua_tostring(L, -1), "t") != LUA_OK) {
		free(source);
		return lua_error(L);
	}
	free(source);
	lua_pushstring(L, name);
	lua_call(L, 1, 1);
	if (lua_isnil(L, -1)) {
		lua_pop(L, 1);
		lua_pushboolean(L, 1);
	}
	lua_pushvalue(L, -1);
	lua_setfield(L, -4, name);
	return 1;
}

/* The bytes of a file of a folder, or nil and why: a refused name, a path too long, an unread file. */
static int read_from(lua_State *L, const folder_rule *folder)
{
	size_t length = 0, root_length = 0, bytes_length = 0;
	const char *name = luaL_checklstring(L, 1, &length);
	const char *root;
	const char *reason = NULL;
	char path[MAX_PATH_BYTES];
	char *bytes;
	if (!admitted_file(folder, name, length)) {
		lua_pushnil(L);
		lua_pushfstring(L, "data name refused: %s", name);
		return 2;
	}
	lua_getfield(L, LUA_REGISTRYINDEX, folder->key);
	root = lua_tolstring(L, -1, &root_length);
	if (!joined(path, sizeof(path), root, root_length, name, length)) {
		lua_pushnil(L);
		lua_pushfstring(L, "data path too long: %s", name);
		return 2;
	}
	lua_pop(L, 1);
	bytes = read_file(path, MAX_DATA_BYTES, &bytes_length, &reason);
	if (bytes == NULL) {
		lua_pushnil(L);
		lua_pushfstring(L, "%s %s", name, reason);
		return 2;
	}
	lua_pushlstring(L, bytes, bytes_length);
	free(bytes);
	return 1;
}

/* read_data(name): a file of the data shipped with the driver. */
static int host_read_data(lua_State *L)
{
	return read_from(L, &DATA_FOLDER);
}

/* read_words(name): a file of the words this computer downloaded. */
static int host_read_words(lua_State *L)
{
	return read_from(L, &WORDS_FOLDER);
}

/* A state with only the admitted libraries and this host's require; no data nor words folder outside the word engine. */
static lua_State *new_sandbox(const char *root, const char *data, const char *words)
{
	static const luaL_Reg libraries[] = {
		{ LUA_GNAME, luaopen_base },
		{ LUA_STRLIBNAME, luaopen_string },
		{ LUA_TABLIBNAME, luaopen_table },
		{ LUA_MATHLIBNAME, luaopen_math },
		{ LUA_UTF8LIBNAME, luaopen_utf8 },
		{ NULL, NULL }
	};
	static const char *const removed[] = { "dofile", "loadfile", "load", "print", NULL };
	const luaL_Reg *library;
	const char *const *global;
	lua_State *L = luaL_newstate();
	if (L == NULL) return NULL;
	for (library = libraries; library->func != NULL; library++) {
		luaL_requiref(L, library->name, library->func, 1);
		lua_pop(L, 1);
	}
	for (global = removed; *global != NULL; global++) {
		lua_pushnil(L);
		lua_setglobal(L, *global);
	}
	lua_newtable(L);
	lua_setfield(L, LUA_REGISTRYINDEX, LOADED_KEY);
	lua_pushstring(L, root);
	lua_setfield(L, LUA_REGISTRYINDEX, ROOT_KEY);
	if (data != NULL && words != NULL) {
		lua_pushstring(L, data);
		lua_setfield(L, LUA_REGISTRYINDEX, DATA_KEY);
		lua_pushstring(L, words);
		lua_setfield(L, LUA_REGISTRYINDEX, WORDS_KEY);
	}
	lua_pushcfunction(L, host_require);
	lua_setglobal(L, "require");
	return L;
}

/* The identity the driver and the build compare with the committed JSON. */
static void write_identity(void)
{
	printf("{\"schema_version\":1,\"host\":\"lua_host\",\"lua_release\":\"%s\","
		"\"source_fingerprint\":\"%s\"}\n", LUA_RELEASE, HOST_FINGERPRINT);
}

static int host_failure(const char *detail)
{
	fprintf(answers, "%s\t%s\n", failure_code, detail != NULL ? detail : "unknown failure");
	fflush(answers);
	return EXIT_HOST;
}

/* Reads one line without its line break into a growing buffer; -1 at the end, -2 for one over its bound. */
static long read_line(FILE *stream, char **buffer, size_t *size)
{
	size_t used = 0;
	int c;
	while ((c = fgetc(stream)) != EOF && c != '\n') {
		if (used + 1u >= *size) {
			size_t larger = *size * 2u;
			char *grown;
			if (larger > MAX_LINE_BYTES + 1u) return -2;
			grown = (char *)realloc(*buffer, larger);
			if (grown == NULL) return -2;
			*buffer = grown;
			*size = larger;
		}
		(*buffer)[used++] = (char)c;
	}
	if (c == EOF && used == 0) return -1;
	if (used > 0 && (*buffer)[used - 1] == '\r') used--;
	(*buffer)[used] = '\0';
	return (long)used;
}

/* Answers each line with the handler the shared module made, until the caller closes. */
static int serve(lua_State *L, FILE *requests)
{
	size_t size = 4096u;
	char *line = (char *)malloc(size);
	long length = 0;
	if (line == NULL) return host_failure("out of memory");
	while ((length = read_line(requests, &line, &size)) >= 0) {
		size_t answer_length = 0;
		const char *answer;
		lua_pushvalue(L, -1);
		lua_pushlstring(L, line, (size_t)length);
		if (lua_pcall(L, 1, 1, 0) != LUA_OK) {
			/* An engine failure answers its line: the driver logs it and goes on without a correction. */
			const char *message = lua_tostring(L, -1);
			fprintf(answers, "%s\t%s\n", failure_code, message != NULL ? message : "unknown failure");
			lua_pop(L, 1);
		} else {
			answer = lua_tolstring(L, -1, &answer_length);
			if (answer == NULL || fwrite(answer, 1, answer_length, answers) != answer_length) {
				free(line);
				return host_failure("the answer cannot be written");
			}
			fputc('\n', answers);
			lua_pop(L, 1);
		}
		if (fflush(answers) != 0) {
			free(line);
			return EXIT_HOST;
		}
	}
	free(line);
	return length == -1 ? 0 : host_failure("a request is larger than its bound");
}

/* Answers the requests with the engine of the shared folder, over the two folders of its files. */
static int run_words(FILE *requests, char *const *folders)
{
	int status;
	lua_State *L = new_sandbox(folders[0], folders[1], folders[2]);
	if (L == NULL) return host_failure("no Lua state");
	if (luaL_loadbufferx(L, WORDS_DRIVER, sizeof(WORDS_DRIVER) - 1u, "=words_host", "t") != LUA_OK) {
		status = host_failure(lua_tostring(L, -1));
		lua_close(L);
		return status;
	}
	lua_pushcfunction(L, host_read_data);
	lua_pushcfunction(L, host_read_words);
	if (lua_pcall(L, 2, 1, 0) != LUA_OK || !lua_isfunction(L, -1)) {
		status = host_failure(lua_isstring(L, -1) ? lua_tostring(L, -1) : "the word engine is refused");
		lua_close(L);
		return status;
	}
	status = serve(L, requests);
	lua_close(L);
	return status;
}

#ifdef _WIN32
/* The pipe path of a name of lower-case letters, digits and hyphens; 0 for another name. */
static int pipe_path(wchar_t *path, const char *name)
{
	size_t prefix = sizeof(PIPE_PREFIX) / sizeof(wchar_t) - 1u;
	size_t index;
	memcpy(path, PIPE_PREFIX, sizeof(PIPE_PREFIX));
	for (index = 0; name[index] != '\0'; index++) {
		char c = name[index];
		if (index == MAX_PIPE_NAME || !((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-')) return 0;
		path[prefix + index] = (wchar_t)c;
	}
	path[prefix + index] = L'\0';
	return index > 0;
}

/* Ends the host with the driver, even one that dies before it reaches the pipe. */
static DWORD WINAPI follow_driver(LPVOID driver)
{
	WaitForSingleObject((HANDLE)driver, INFINITE);
	ExitProcess(0);
}

static int pipe_failure(const char *step)
{
	fprintf(stderr, "lua_host: %s: Windows error %lu\n", step, (unsigned long)GetLastError());
	return EXIT_PIPE;
}

/* Waits for the driver on the pipe; 0 when it cannot be served. Another client is disconnected. */
static int driver_connected(HANDLE pipe, DWORD driver_id)
{
	for (;;) {
		ULONG client = 0;
		if (!ConnectNamedPipe(pipe, NULL)) {
			DWORD error = GetLastError();
			/* A client may come between the creation and the wait, and leave before it too. */
			if (error == ERROR_NO_DATA) {
				if (!DisconnectNamedPipe(pipe)) return 0;
				continue;
			}
			if (error != ERROR_PIPE_CONNECTED) return 0;
		}
		if (GetNamedPipeClientProcessId(pipe, &client) && client == driver_id) return 1;
		if (!DisconnectNamedPipe(pipe)) return 0;
	}
}

/* Serves the driver, and it alone, on a pipe of that name until it closes it. */
static int serve_pipe(const char *name, const char *driver_text, char *const *folders)
{
	wchar_t path[sizeof(PIPE_PREFIX) / sizeof(wchar_t) + MAX_PIPE_NAME];
	char *end = NULL;
	unsigned long driver_id = strtoul(driver_text, &end, 10);
	HANDLE driver, watcher, pipe;
	/* Initialized: MSVC /W4 /WX (C4701) cannot follow a local through the function that fills it. */
	HANDLE writing = NULL;
	FILE *requests;
	int reading_fd, writing_fd;
	if (!pipe_path(path, name) || driver_id == 0 || *end != '\0') {
		fprintf(stderr, "lua_host: the pipe name or the driver id is refused\n");
		return EXIT_USAGE;
	}
	driver = OpenProcess(SYNCHRONIZE, FALSE, (DWORD)driver_id);
	if (driver == NULL) return pipe_failure("the driver cannot be followed");
	watcher = CreateThread(NULL, 0, follow_driver, driver, 0, NULL);
	if (watcher == NULL) return pipe_failure("the driver cannot be followed");
	CloseHandle(watcher);
	pipe = CreateNamedPipeW(path, PIPE_ACCESS_DUPLEX | FILE_FLAG_FIRST_PIPE_INSTANCE,
		PIPE_TYPE_BYTE | PIPE_READMODE_BYTE | PIPE_WAIT | PIPE_REJECT_REMOTE_CLIENTS,
		1, PIPE_BUFFER_BYTES, PIPE_BUFFER_BYTES, 0, NULL);
	if (pipe == INVALID_HANDLE_VALUE) return pipe_failure("the pipe cannot be created");
	if (!driver_connected(pipe, (DWORD)driver_id)) return pipe_failure("the driver cannot be served");
	/* A stream for each way: C would ask for a seek between a read and a write on one stream. */
	if (!DuplicateHandle(GetCurrentProcess(), pipe, GetCurrentProcess(), &writing, 0, FALSE, DUPLICATE_SAME_ACCESS))
		return pipe_failure("the answers cannot be written");
	reading_fd = _open_osfhandle((intptr_t)pipe, _O_RDONLY | _O_BINARY);
	writing_fd = _open_osfhandle((intptr_t)writing, _O_BINARY);
	requests = reading_fd == -1 ? NULL : _fdopen(reading_fd, "rb");
	answers = writing_fd == -1 ? NULL : _fdopen(writing_fd, "wb");
	if (requests == NULL || answers == NULL) return pipe_failure("the pipe cannot be read");
	return run_words(requests, folders);
}
#endif

/* Reads a stream up to bound + 1 bytes: the step itself refuses an input over its bound. */
static char *read_input(FILE *stream, size_t bound, size_t *length)
{
	char *bytes = (char *)malloc(bound + 2u);
	size_t used = 0;
	size_t got;
	if (bytes == NULL) return NULL;
	while (used <= bound && (got = fread(bytes + used, 1, bound + 1u - used, stream)) > 0) used += got;
	if (ferror(stream)) {
		free(bytes);
		return NULL;
	}
	*length = used;
	return bytes;
}

/* Runs one export step over its input, and writes its result. */
static int run_export(const char *root, const char *step, const char *input_path)
{
	char defaults_path[MAX_PATH_BYTES];
	char *defaults;
	size_t defaults_length = 0;
	const char *reason = NULL;
	char *input;
	/* Initialized: MSVC /W4 /WX (C4701) cannot see that the stream == NULL path,
	 * which skips read_input, returns before input_length is read. */
	size_t input_length = 0;
	lua_Integer bound;
	int status;
	lua_State *L;
	if (strlen(root) + sizeof("/layouts/data/defaults.json") > sizeof(defaults_path))
		return host_failure("the shared folder path is too long");
	snprintf(defaults_path, sizeof(defaults_path), "%s/layouts/data/defaults.json", root);
	defaults = read_file(defaults_path, MAX_SOURCE_BYTES, &defaults_length, &reason);
	if (defaults == NULL) return host_failure("the layout defaults cannot be read");
	L = new_sandbox(root, NULL, NULL);
	if (L == NULL) {
		free(defaults);
		return host_failure("no Lua state");
	}
	if (luaL_loadbufferx(L, EXPORT_DRIVER, sizeof(EXPORT_DRIVER) - 1u, "=lua_host", "t") != LUA_OK) {
		free(defaults);
		status = host_failure(lua_tostring(L, -1));
		lua_close(L);
		return status;
	}
	lua_pushlstring(L, defaults, defaults_length);
	free(defaults);
	if (lua_pcall(L, 1, 2, 0) != LUA_OK || !lua_isinteger(L, -2) || lua_tointeger(L, -2) <= 0) {
		status = host_failure(lua_isstring(L, -1) ? lua_tostring(L, -1) : "the export step settings are refused");
		lua_close(L);
		return status;
	}
	bound = lua_tointeger(L, -2);
	if (input_path != NULL) {
		FILE *stream = open_utf8(input_path);
		input = stream == NULL ? NULL : read_input(stream, (size_t)bound, &input_length);
		if (stream != NULL) fclose(stream);
	} else {
		input = read_input(stdin, (size_t)bound, &input_length);
	}
	if (input == NULL) {
		lua_close(L);
		return host_failure("the step's input cannot be read");
	}
	lua_pushstring(L, step);
	lua_pushlstring(L, input, input_length);
	free(input);
	if (lua_pcall(L, 2, 3, 0) != LUA_OK) {
		status = host_failure(lua_tostring(L, -1));
		lua_close(L);
		return status;
	}
	if (lua_toboolean(L, -3)) {
		size_t output_length = 0;
		const char *output = lua_tolstring(L, -2, &output_length);
		if (output == NULL || fwrite(output, 1, output_length, stdout) != output_length || fflush(stdout) != 0) {
			lua_close(L);
			return host_failure("the result cannot be written");
		}
		lua_close(L);
		return 0;
	}
	printf("%s\t%s\n", luaL_optstring(L, -2, failure_code), luaL_optstring(L, -1, ""));
	lua_close(L);
	return EXIT_REFUSED;
}

/* Whether a command line ends with its three folders, from that argument on. */
static int three_folders(int argc, char **argv, int first)
{
	return argc == first + 3 && argv[first][0] != '\0' && argv[first + 1][0] != '\0' && argv[first + 2][0] != '\0';
}

static int host_main(int argc, char **argv)
{
	answers = stdout;
#ifdef _WIN32
	/* Binary streams: the UTF-8 bytes pass unchanged, with no CRLF translation. */
	if (_setmode(_fileno(stdin), _O_BINARY) == -1 || _setmode(_fileno(stdout), _O_BINARY) == -1)
		return host_failure("binary streams refused");
#endif
	if (argc == 2 && strcmp(argv[1], "--identity") == 0) {
		write_identity();
		return 0;
	}
	if (argc > 1 && strcmp(argv[1], "words") == 0) {
#ifdef _WIN32
		if (argc > 2 && strcmp(argv[2], "--pipe") == 0 && three_folders(argc, argv, 5))
			return serve_pipe(argv[3], argv[4], argv + 5);
#endif
		if (three_folders(argc, argv, 2)) return run_words(stdin, argv + 2);
	}
	if (argc > 1 && strcmp(argv[1], "export") == 0) {
		failure_code = EXPORT_FAILURE;
		if ((argc == 4 || argc == 5) && argv[2][0] != '\0' && argv[3][0] != '\0' && (argc == 4 || argv[4][0] != '\0'))
			return run_export(argv[2], argv[3], argc == 5 ? argv[4] : NULL);
	}
	fprintf(stderr, "usage: lua_host words <shared folder> <data folder> <words folder> < requests\n"
		"       lua_host words --pipe <name> <driver process id> <shared folder> <data folder> <words folder>\n"
		"       lua_host export <shared folder> <read|xkb> [<input file>] < input.json\n"
		"       lua_host --identity\n");
	return EXIT_USAGE;
}

#ifndef LUA_HOST_NO_MAIN
#ifdef _WIN32
/* The arguments in UTF-8, as every path here: the narrow ones of main lose the letters outside the system code page. */
int wmain(int argc, wchar_t **wide)
{
	int index;
	char **argv = (char **)malloc(((size_t)argc + 1u) * sizeof(char *));
	if (argv == NULL) return EXIT_HOST;
	for (index = 0; index < argc; index++) {
		int size = WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, wide[index], -1, NULL, 0, NULL, NULL);
		argv[index] = size > 0 ? (char *)malloc((size_t)size) : NULL;
		if (argv[index] == NULL ||
			WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, wide[index], -1, argv[index], size, NULL, NULL) == 0)
			return EXIT_USAGE;
	}
	argv[argc] = NULL;
	return host_main(argc, argv);
}
#else
int main(int argc, char **argv)
{
	return host_main(argc, argv);
}
#endif
#endif
