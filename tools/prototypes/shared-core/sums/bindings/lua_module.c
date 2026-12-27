// tools/prototypes/shared-core/sums/bindings/lua_module.c

// ==============================================================================
// MODULE: Sums core as a Lua 5.4 C module (macOS driver, Hammerspoon)
// DESCRIPTION:
// require("ergopti_core").sum(text, separator) returns the result or nil.
// Hammerspoon runs Lua 5.4 without FFI, so this module is how the macOS driver
// reaches the core: a dylib signed and notarized inside the app bundle.
// ==============================================================================

#include <lauxlib.h>
#include <lua.h>
#include <stdint.h>

int32_t ergopti_sum(const uint8_t *text, size_t length, uint32_t separator, uint8_t *out, size_t capacity);

enum { CAPACITY = 64, NO_RESULT = -1 };

static int sum(lua_State *state) {
	size_t length = 0;
	const char *text = luaL_checklstring(state, 1, &length);
	const char *separator = luaL_checkstring(state, 2);
	uint8_t out[CAPACITY];
	int32_t written = ergopti_sum((const uint8_t *)text, length, (uint8_t)separator[0], out, CAPACITY);
	if (written == NO_RESULT) {
		lua_pushnil(state);
		return 1;
	}
	if (written < 0) return luaL_error(state, "the sums core refused the call: %d", (int)written);
	lua_pushlstring(state, (const char *)out, (size_t)written);
	return 1;
}

int luaopen_ergopti_core(lua_State *state) {
	static const luaL_Reg functions[] = { { "sum", sum }, { NULL, NULL } };
	luaL_newlib(state, functions);
	return 1;
}
