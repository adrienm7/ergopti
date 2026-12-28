-- tools/prototypes/shared-core/lua_everywhere_bench.lua

--- ==============================================================================
--- MODULE: Option (b) measure: one Lua engine run by every interpreter
--- DESCRIPTION:
--- A measure of the shared-core study, kept beside it rather than in the Rust
--- core it argued against. Times the hotstrings calculator (calc.lua, the Lua
--- engine closest to the sums) per call under whichever interpreter runs this file: LuaJIT (Linux),
--- Lua 5.4 (Hammerspoon), LuaJ (what Android would embed).
---
--- USAGE: <lua> lua_everywhere_bench.lua <calc.lua of the hotstrings package>
--- ==============================================================================

local calc = dofile(arg[1])
local INTEGER_MAX = 2 ^ 53
local ROUNDS = 100000
local EXPRESSION = "100 - 37.5 * (2 + 1) / 4"

assert(calc.run(calc.parse(EXPRESSION), INTEGER_MAX) == "71.875", "calc.lua answers another result here")
for _ = 1, ROUNDS / 10 do calc.run(calc.parse(EXPRESSION), INTEGER_MAX) end
local started = os.clock()
for _ = 1, ROUNDS do calc.run(calc.parse(EXPRESSION), INTEGER_MAX) end
print(("%s: %.0f ns per call"):format(_VERSION, (os.clock() - started) / ROUNDS * 1e9))
