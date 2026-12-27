--- tools/prototypes/shared-core/sums/bindings/lua_everywhere_bench.lua

--- ==============================================================================
--- MODULE: Option (b) measure: one Lua engine run by every interpreter
--- DESCRIPTION:
--- Times the hotstrings calculator (calc.lua, the Lua engine closest to the
--- sums) per call under whichever interpreter runs this file: LuaJIT (Linux),
--- Lua 5.4 (Hammerspoon), LuaJ (what Android would embed).
---
--- USAGE: <lua> lua_everywhere_bench.lua <repository root>
--- ==============================================================================

local root = arg[1]
local calc = dofile(root .. "/packages/features/hotstrings/src/common/template/calc.lua")
local INTEGER_MAX = 2 ^ 53
local ROUNDS = 100000
local EXPRESSION = "100 - 37.5 * (2 + 1) / 4"

assert(calc.run(calc.parse(EXPRESSION), INTEGER_MAX) == "71.875", "calc.lua answers another result here")
for _ = 1, ROUNDS / 10 do calc.run(calc.parse(EXPRESSION), INTEGER_MAX) end
local started = os.clock()
for _ = 1, ROUNDS do calc.run(calc.parse(EXPRESSION), INTEGER_MAX) end
print(("%s: %.0f ns per call"):format(_VERSION, (os.clock() - started) / ROUNDS * 1e9))
