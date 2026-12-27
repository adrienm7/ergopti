-- tools/prototypes/shared-core/core-tap-hold/tests/luajit/run_contracts.lua

--- ==============================================================================
--- MODULE: Core Contracts Under LuaJIT
--- DESCRIPTION:
--- Replays the drivers' own shared Lua contracts through the core's LuaJIT
--- adapters, unchanged: the proof the adapters keep every promise of the Lua
--- machines they replace. Exits 1 on the first failure.
---
--- USAGE: luajit run_contracts.lua <shared tree> <core library>
--- ==============================================================================

local shared, library = arg[1], arg[2]
local here = arg[0]:match("^(.*)/[^/]*$") or "."
package.path = here .. "/?.lua;" .. shared .. "/?.lua;" .. shared .. "/?/init.lua;" .. package.path

local HomeRow = require("home_row")
local TapDance = require("tap_dance")
TapDance.use(HomeRow.load(library))
local Json = require("core.text.engine.json")

local failures, passed = 0, 0
local helpers = {}

function helpers.describe(name, body)
	print("== " .. name)
	body()
end

function helpers.it(name, body)
	local ok, err = pcall(body)
	if ok then
		passed = passed + 1
	else
		failures = failures + 1
		print("FAIL " .. name .. ": " .. tostring(err))
	end
end

local function same(a, b)
	if type(a) ~= type(b) then return false end
	if type(a) ~= "table" then return a == b end
	for key, value in pairs(a) do if not same(value, b[key]) then return false end end
	for key in pairs(b) do if a[key] == nil then return false end end
	return true
end

function helpers.assert_eq(got, expected, message)
	if not same(got, expected) then
		error(string.format("%s: got %s, expected %s", tostring(message), tostring(got), tostring(expected)), 2)
	end
end
function helpers.assert_true(value, message) if not value then error(tostring(message), 2) end end
function helpers.assert_nil(value, message) if value ~= nil then error(tostring(message), 2) end end
function helpers.assert_throws(body) if pcall(body) then error("no error", 2) end end

local function read(path)
	local handle = assert(io.open(path, "r"))
	local text = handle:read("*a")
	handle:close()
	return text
end

local corpus = assert(Json.decode(read(shared .. "/tests/corpus/home_row/vectors.json")))
require("tests.lua.keyboard.home_row_contract").run(helpers, "core", corpus, HomeRow)

-- The shared maximum of taps, read as the drivers read it.
local Codec = require("core.text.engine.toml_codec")
local max_count = Codec.decode(read(shared .. "/tap_hold/data/shared_file.toml")).tap_dance.max_tap_count
local dances = assert(Json.decode(read(shared .. "/tests/corpus/tap_dance/vectors.json")))
require("tests.lua.keyboard.tap_dance_contract").run(helpers, "core", dances, TapDance, max_count)

print(string.format("%d passed, %d failed", passed, failures))
os.exit(failures == 0 and 0 or 1)
