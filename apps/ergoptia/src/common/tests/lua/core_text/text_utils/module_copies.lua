--- common/tests/lua/core_text/text_utils/module_copies.lua

--- ==============================================================================
--- MODULE: Text Utilities Module Copies
--- DESCRIPTION:
--- Private copies of utils_core.lua loaded over a chosen utf8 library or other
--- case data, shared by the contracts of this folder. The utf8 global and the
--- package cache are left as they were found.
--- ==============================================================================

local M = {}

local MODULE = "core.text.engine.utils_core"
local CASE_DATA = "core.text._generated.unicode_case_data"
local Compat = require("core.lifecycle.engine.compat.utf8")

--- Loads a private copy of the module.
--- @param library any Value of the `utf8` global during the load.
--- @param case_data table|nil Replacement for the generated case data.
--- @return table copy
local function load_copy(library, case_data)
	local saved_library = rawget(_G, "utf8")
	local saved_module, saved_data = package.loaded[MODULE], package.loaded[CASE_DATA]
	rawset(_G, "utf8", library)
	package.loaded[MODULE] = nil
	if case_data then package.loaded[CASE_DATA] = case_data end
	local ok, result = pcall(require, MODULE)
	package.loaded[MODULE], package.loaded[CASE_DATA] = saved_module, saved_data
	rawset(_G, "utf8", saved_library)
	if not ok then error(result, 0) end
	return result
end

--- Loads a private copy while `utf8` holds the given value.
--- @param library any
--- @return table copy
function M.load_under(library) return load_copy(library, nil) end

--- Loads a private copy over other case data, or over the generated data.
--- @param case_data table|nil
--- @return table copy
function M.over_case_data(case_data) return load_copy(rawget(_G, "utf8"), case_data) end

--- Builds a complete utf8 library with some functions replaced.
--- @param overrides table Function name to replacement.
--- @return table library
function M.host_library(overrides)
	local library = {}
	for _, name in ipairs({ "len", "offset", "codes", "char", "codepoint" }) do
		library[name] = overrides[name] or Compat[name]
	end
	return library
end

--- Fails with the number 1, which would pass for a length or a byte position in
--- a caller that ignored the failure flag of its protected call.
function M.raises() error(1, 0) end

--- Answers nil, as a utf8 function does for a character it cannot find.
function M.finds_nothing() return nil end

-- The interpreter's own library (native on Lua 5.4, the installed shim on
-- LuaJIT), and the shim a load without a utf8 global must fall back to.
M.host = M.load_under(rawget(_G, "utf8"))
M.shim = M.load_under(nil)

--- Runs a check against each library.
--- @param check function Called with the module copy and the library name.
function M.on_both(check)
	check(M.host, "host")
	check(M.shim, "shim")
end

return M
