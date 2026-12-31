--- tests/unit/platform/input/keyboard_hook/taken/test_owner_of_one_press.lua

--- ==============================================================================
--- MODULE: A Taken Press Has One Owner And One End
--- DESCRIPTION:
--- A consumer that takes a press hears of its end once, wherever the finger
--- lifts: in a dialog, during lost events, or on a key the tap-hold engine knows.
--- What it had asked for never serves a later press.
---
--- ROOT CAUSE ENCODED:
--- A key let go while a dialog had the keyboard, and a key of the tap-hold engine
--- held through lost events, ended without a word: a modifier emulated for that
--- press stayed on. The two cases named so are RED on that code.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engine = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")

local assert_eq = helpers.assert_eq
local SLOT = Dispatch.KEYBOARD_SLOT
local A, S, B, ENTER, CAPS_LOCK = 30, 31, 48, 28, 58
local DROPPED, REPORT = { Dispatch.EV_SYN, 3, 0 }, { Dispatch.EV_SYN, 0, 0 }

--- Runs a session whose consumer takes the keys of `holds` (code -> code held in
--- its place, or false), and Caps Lock as a modifier.
--- @param holds table
--- @param fields table Session fields.
--- @param body function Receives (session, told).
local function taking(holds, fields, body)
	local told = {}
	local function owned(code, hold)
		return { consume = true, hold_code = hold or nil,
			repeat_callback = function() told[#told + 1] = "repeats " .. code; return true end,
			release_callback = function() told[#told + 1] = "ends " .. code end }
	end
	fields.start = {
		onConsume = function(detail)
			local hold = holds[detail.code]
			if hold ~= nil then return owned(detail.code, hold) end
		end,
		onHeldModifierKey = function(detail) return detail.code == CAPS_LOCK and owned(CAPS_LOCK) or nil end,
	}
	Dispatch.session(fields, function(s) body(s, told) end)
end

--- Runs a dialog that closes with the keys of `down` held.
local function dialog(s, down)
	s.hook.while_released(function() s.device.down[SLOT] = down end)
end

helpers.describe("keyboard hook: the owner of a taken press", function()
	helpers.it("hears once of a key let go in a dialog", function()
		taking({ [A] = false }, {}, function(s, told)
			s.type({ A, 1 }, { CAPS_LOCK, 1 })
			dialog(s, {})
			table.sort(told)
			assert_eq(told, { "ends 30", "ends 58" })
			s.type({ B, 1 }, { B, 0 })
			assert_eq({ s.wire, #told }, { { "48:1", "48:0" }, 2 })
		end)
	end)

	helpers.it("hears nothing of the key that closed a later dialog", function()
		taking({ [ENTER] = false }, {}, function(s, told)
			s.type({ ENTER, 1 })
			dialog(s, {})
			dialog(s, { [ENTER] = true })
			s.type({ ENTER, 0 })
			assert_eq({ told, s.wire }, { { "ends 28" }, {} })
		end)
	end)

	helpers.it("hears of a key of the tap-hold engine held through lost events", function()
		local function pass(_, code, value)
			if code == A or code == CAPS_LOCK then return { { code = code, value = value, physical = true } } end
		end
		local engine = Engine.new({ process = pass,
			handles = function(_, code) return code == A or code == CAPS_LOCK end }, { has_combinations = false })
		taking({ [A] = S }, { engine = engine }, function(s, told)
			s.type({ A, 1 }, { CAPS_LOCK, 1 })
			s.keyboard(DROPPED, REPORT)
			assert_eq({ s.wire, told }, { { "31:1" }, {} }, "both fingers stay")
			s.type({ A, 0 }, { CAPS_LOCK, 0 })
			assert_eq({ s.wire, told }, { { "31:1", "31:0" }, { "ends 30", "ends 58" } })
		end)
	end)

	helpers.it("lifts the key held in its place before a key pressed since is written", function()
		taking({ [A] = S }, {}, function(s, told)
			s.type({ A, 1 })
			s.keyboard(DROPPED)
			s.device.down[SLOT] = { [B] = true }
			s.keyboard(REPORT)
			assert_eq({ s.wire, told }, { { "31:1", "31:0", "48:1" }, { "ends 30" } })
		end)
	end)
end)
