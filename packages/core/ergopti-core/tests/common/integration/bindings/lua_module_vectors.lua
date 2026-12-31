-- packages/core/ergopti-core/tests/common/integration/bindings/lua_module_vectors.lua

--- ==============================================================================
--- MODULE: Sums core through the Lua 5.4 C module
--- DESCRIPTION:
--- Replays sum_vectors.json through require("ergopti_core") and times one call.
---
--- USAGE: lua5.4 lua_module_vectors.lua <folder of ergopti_core.so> <sum_vectors.json> <shared Lua root>
--- ==============================================================================

local folder, vectors_path, shared_root = arg[1], arg[2], arg[3]
package.cpath = folder .. "/?.so;" .. package.cpath
package.path = shared_root .. "/?.lua;" .. package.path
local core = require("ergopti_core")
local json = require("core.text.engine.json")

local handle = assert(io.open(vectors_path, "rb"))
local vectors = json.decode(handle:read("a")).vectors
handle:close()
local failures = 0
for _, case in ipairs(vectors) do
	local got = core.sum(case.text, case.separator)
	if got ~= case.expected then
		failures = failures + 1
		print(("FAIL %q: expected %s, got %s"):format(case.text, tostring(case.expected), tostring(got)))
	end
end
print(("lua-module: %d/%d vectors pass"):format(#vectors - failures, #vectors))
local ROUNDS = 200000
local started = os.clock()
for _ = 1, ROUNDS do core.sum("Il reste 100 - 37,5 = ", ",") end
print(("lua-module: %.0f ns per call"):format((os.clock() - started) / ROUNDS * 1e9))
os.exit(failures == 0 and 0 or 1)
