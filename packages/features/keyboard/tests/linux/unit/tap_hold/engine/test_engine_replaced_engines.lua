--- tests/unit/keyboard/tap_hold/engine/test_engine_replaced_engines.lua

--- ==============================================================================
--- MODULE: Replaced Tap-Hold Engines (Linux)
--- DESCRIPTION:
--- Every reload builds an engine: the one it replaces is let go of, whatever it
--- was in the middle of, instead of growing the daemon at each save.
--- ==============================================================================

local helpers = require("tests.helpers")
local Bench = require("tests.unit.keyboard.tap_hold.engine.engine_bench")

local UP, DOWN = Bench.UP, Bench.DOWN
local CAPS, LALT, TAB, A = 58, 56, 15, 30

local HOLD = { tap_action = "copy", hold_modifier = "ctrl", time_activation_seconds = 0.2 }
local ROLL = { tap_action = "caps_lock", hold_modifier = "ctrl", time_activation_seconds = 0.2 }
local LAYER = { tap_action = "copy", hold_layer = "nav", time_activation_seconds = 0.2 }

local SITUATIONS = {
	["with a capture port and a key not delivered yet"] = function()
		local e = Bench.engine({ caps_lock = ROLL }, { roll_keys = { "caps_lock" } })
		Bench.capture(e)
		e:process(CAPS, DOWN, 1000)
		return e
	end,
	["with a decided key and its last windows not delivered"] = function()
		local e = Bench.engine({ caps_lock = ROLL }, { roll_keys = { "caps_lock" } })
		Bench.capture(e)
		e:process(CAPS, DOWN, 1000)
		e:process(A, DOWN, 1010)
		e:process(CAPS, UP, 1100)
		return e
	end,
	["with a decision its switch made fail"] = function()
		local e = Bench.engine({ caps_lock = ROLL, tab = { tap_action = "copy" } }, { roll_keys = { "caps_lock" },
			tap_blocked = function() error("the switch is unreadable", 0) end })
		Bench.capture(e)
		e:process(CAPS, DOWN, 1000)
		e:process(TAB, DOWN, 1010)
		helpers.assert_eq({ pcall(e.process, e, CAPS, UP, 1100) }, { false, "the switch is unreadable" })
		return e
	end,
	["with its last rows read"] = function()
		local e = Bench.engine({ caps_lock = HOLD })
		helpers.assert_eq(e:output_holder(e:process(CAPS, DOWN, 1000)[1]), "hold")
		return e
	end,
	["with a key held on a named keyboard"] = function()
		local e = Bench.engine({ caps_lock = HOLD })
		e:process(CAPS, DOWN, 1000, Bench.from("a"))
		return e
	end,
	["with a layer key and a passed key of a named keyboard"] = function()
		local e = Bench.engine({ left_alt = LAYER, tab = HOLD }, { nav_layer = { [A] = { mods = {}, keys = { 105 } } } })
		e:process(LALT, DOWN, 1000, Bench.from("a"))
		e:process(A, DOWN, 1010, Bench.from("a"))
		e:process(TAB, DOWN, 1020, Bench.from("a"))
		return e
	end,
	["with an instant action held on a named keyboard"] = function()
		local e = Bench.engine({ caps_lock = { tap_action = "copy" } })
		e:process(CAPS, DOWN, 1000, Bench.from("a"))
		return e
	end,
	["with a one-shot Shift armed by an input owner"] = function()
		local e = Bench.engine()
		e:arm_one_shot(1000, function() return true end)
		e:process(TAB, UP, 1010)
		return e
	end,
}

--- Whether what `build` makes is gone once nobody holds it.
local function is_let_go(build)
	local seen = setmetatable({}, { __mode = "v" })
	local function run() seen[1] = build() end
	run()
	for _ = 1, 3 do collectgarbage("collect") end
	return seen[1] == nil
end

helpers.describe("a replaced tap-hold engine (engine-replaced)", function()
	for name, build in pairs(SITUATIONS) do
		helpers.it("is let go of " .. name, function() helpers.assert_eq(is_let_go(build), true) end)
	end
end)
