-- packages/core/ergopti-core/tests/common/integration/bindings/luajit_ffi.lua

--- ==============================================================================
--- MODULE: Shared core sums through the Linux adapter (LuaJIT FFI)
--- DESCRIPTION:
--- Replays sum_vectors.json through the core's Linux adapter, the one the Linux
--- driver requires, then times one call per key.
---
--- USAGE: luajit luajit_ffi.lua <libergopti_core.so> <sum_vectors.json> <shared Lua root> <adapter folder>
--- ==============================================================================

local library_path, vectors_path, shared_root, adapter_folder = arg[1], arg[2], arg[3], arg[4]
package.path = adapter_folder .. "/?.lua;" .. shared_root .. "/?.lua;" .. package.path
local json = require("core.text.engine.json")
local sums = require("index").open(library_path)

local handle = assert(io.open(vectors_path, "rb"))
local vectors = json.decode(handle:read("*a")).vectors
handle:close()
local failures = 0
for _, case in ipairs(vectors) do
	local got = sums.sum(case.text, case.separator)
	if got ~= case.expected then
		failures = failures + 1
		print(("FAIL %q: expected %s, got %s"):format(case.text, tostring(case.expected), tostring(got)))
	end
end
print(("luajit-ffi: %d/%d vectors pass"):format(#vectors - failures, #vectors))

local ROUNDS = 200000
local started = os.clock()
for _ = 1, ROUNDS do sums.sum("Il reste 100 - 37,5 = ", ",") end
print(("luajit-ffi: %.0f ns per call"):format((os.clock() - started) / ROUNDS * 1e9))
os.exit(failures == 0 and 0 or 1)
