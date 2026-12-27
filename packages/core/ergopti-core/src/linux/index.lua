-- packages/core/ergopti-core/src/linux/index.lua

--- ==============================================================================
--- MODULE: Shared core sums, LuaJIT FFI adapter (Linux driver)
--- DESCRIPTION:
--- Opens the shared core's library and answers the sum a text ends with, from
--- the one Rust implementation. The engine is not here: this file only passes
--- bytes to `ergopti_sum` and back.
---
--- FEATURES & RATIONALE:
--- 1. Explicit ownership: `open` returns a new handle; nothing is global, so a
---    second owner opens its own and none is initialized twice by accident.
--- 2. Fails fast: a library of another interface version is refused at open,
---    and a refused call raises instead of reading as « no sum ».
--- ==============================================================================

local ffi = require("ffi")

local M = {}

ffi.cdef([[
	uint32_t ergopti_core_abi_version(void);
	int32_t ergopti_sum(const uint8_t *text, size_t length, uint32_t separator, uint8_t *out, size_t capacity);
]])

local ABI_VERSION = 1 -- system-api: the version of the core's C interface (lib.rs) this adapter speaks
-- Longer than any result the core gives (24 signs and a minus).
local CAPACITY = 64 -- system-api: the core's C interface writes at most this many bytes (lib.rs)
local NO_RESULT = -1 -- system-api: the core's C interface status for no sum (lib.rs)

--- Opens the core at this path.
--- @param library_path string The shared library (libergopti_core.so).
--- @return table handle With `sum(text, separator)`.
function M.open(library_path)
	local core = ffi.load(library_path)
	local version = core.ergopti_core_abi_version()
	if version ~= ABI_VERSION then
		error(("the shared core speaks interface %d, this adapter %d"):format(version, ABI_VERSION))
	end
	local out = ffi.new("uint8_t[?]", CAPACITY)
	local handle = {}
	--- The result of the sum the text ends with, or nil when it ends with none.
	--- @param text string What is written before the caret.
	--- @param separator string The decimal sign when the sum has none: "," or ".".
	--- @return string|nil
	function handle.sum(text, separator)
		local written = core.ergopti_sum(text, #text, separator:byte(), out, CAPACITY)
		if written == NO_RESULT then return nil end
		if written < 0 then error("the shared core refused the call: " .. tostring(written)) end
		return ffi.string(out, written)
	end
	return handle
end

return M
