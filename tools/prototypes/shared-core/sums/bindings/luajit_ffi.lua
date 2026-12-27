--- tools/prototypes/shared-core/sums/bindings/luajit_ffi.lua

--- ==============================================================================
--- MODULE: Sums core through LuaJIT FFI (Linux driver)
--- DESCRIPTION:
--- Loads the shared core's shared library and replays sum_vectors.json, then
--- times one call per key, the way the Linux driver would call it.
---
--- USAGE: luajit luajit_ffi.lua <libergopti_core.so> <sum_vectors.json> <repository root>
--- ==============================================================================

local ffi = require("ffi")
local library_path, vectors_path, root = arg[1], arg[2], arg[3]
package.path = root .. "/apps/ergoptia/src/_shared/?.lua;" .. package.path
local json = require("core.text.engine.json")

ffi.cdef([[
	uint32_t ergopti_core_abi_version(void);
	int32_t ergopti_sum(const uint8_t *text, size_t length, uint32_t separator, uint8_t *out, size_t capacity);
]])
local ABI_VERSION = 1
local CAPACITY = 64
local core = ffi.load(library_path)
assert(core.ergopti_core_abi_version() == ABI_VERSION, "the core speaks another interface")
local out = ffi.new("uint8_t[?]", CAPACITY)

--- The result of the sum the text ends with, or nil.
local function sum_of(text, separator)
	local written = core.ergopti_sum(text, #text, separator:byte(), out, CAPACITY)
	if written == -1 then return nil end
	assert(written >= 0, "the core refused the call: " .. tostring(written))
	return ffi.string(out, written)
end

local handle = assert(io.open(vectors_path, "rb"))
local vectors = json.decode(handle:read("*a")).vectors
handle:close()
local failures = 0
for _, case in ipairs(vectors) do
	local expected = case.expected
	local got = sum_of(case.text, case.separator)
	if got ~= expected then
		failures = failures + 1
		print(("FAIL %q: expected %s, got %s"):format(case.text, tostring(expected), tostring(got)))
	end
end
print(("luajit-ffi: %d/%d vectors pass"):format(#vectors - failures, #vectors))

local ROUNDS = 200000
local text = "Il reste 100 - 37,5 = "
local started = os.clock()
for _ = 1, ROUNDS do sum_of(text, ",") end
print(("luajit-ffi: %.0f ns per call"):format((os.clock() - started) / ROUNDS * 1e9))
os.exit(failures == 0 and 0 or 1)
